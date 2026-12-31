#if os(tvOS)
import SwiftUI

/// A small list over the page (DESIGN.md, "Menus"): the hold menu of a card, the profiles, the servers.
/// Apple's own menu cannot go around, and cannot stand beside a card.
struct GlassMenu {
    struct Item {
        enum Icon {
            case symbol(String)
            case picture(AnyView)
            /// A list of plain choices, whose words start at the edge.
            case none
        }

        let title: String
        let icon: Icon
        var isChecked = false
        var isDestructive = false
        let run: () -> Void

        init(_ title: String, symbol: String, isChecked: Bool = false, isDestructive: Bool = false, run: @escaping () -> Void) {
            self.init(title, icon: .symbol(symbol), isChecked: isChecked, isDestructive: isDestructive, run: run)
        }

        init(_ title: String, icon: Icon, isChecked: Bool = false, isDestructive: Bool = false, run: @escaping () -> Void) {
            self.title = title
            self.icon = icon
            self.isChecked = isChecked
            self.isDestructive = isDestructive
            self.run = run
        }
    }

    /// Where the menu stands, seen from what opened it (in the window's coordinates).
    enum Place: Equatable {
        /// To its right, or to its left where there is no room.
        case beside(CGRect)
        /// Hanging from it, right edges in line.
        case below(CGRect)
        /// Standing on it, centred.
        case above(CGRect)
        /// Hanging from it, left edges in line, and never over it: a long list scrolls.
        case under(CGRect)
    }

    var title: String
    /// A thin line stands between two groups.
    var groups: [[Item]]
    /// The line it opens on: what is checked, else the first.
    var start: Int { items.firstIndex(where: \.isChecked) ?? 0 }
    var items: [Item] { groups.flatMap(\.self) }

    init(title: String, groups: [[Item]]) {
        self.title = title
        self.groups = groups.filter { !$0.isEmpty }
    }

    /// Opens at once. `closed` runs when the menu has gone, before a chosen line does its work.
    @MainActor @discardableResult
    func open(at place: Place, closed: @escaping () -> Void = {}) -> Bool {
        guard !items.isEmpty, let host = GlassMenuController.host() else { return false }
        host.present(GlassMenuController(menu: self, place: place, closed: closed), animated: false)
        return true
    }
}

/// Where a menu of a given size goes. Never past the screen's own margin.
nonisolated enum GlassMenuLayout {
    static let gap: CGFloat = 34
    static let margin = CGSize(width: 50, height: 46)

    static func frame(_ size: CGSize, at place: GlassMenu.Place, on screen: CGRect) -> CGRect {
        let room = screen.insetBy(dx: margin.width, dy: margin.height)
        var size = CGSize(width: min(size.width, room.width), height: min(size.height, room.height))
        var origin: CGPoint
        switch place {
        case .beside(let card):
            let right = card.maxX + gap, left = card.minX - gap - size.width
            // A card that fills the row has room on neither side, and the menu lies over its end.
            let x = right + size.width <= room.maxX ? right : left >= room.minX ? left : room.maxX - size.width
            origin = CGPoint(x: x, y: card.minY - 20)
        case .below(let anchor):
            origin = CGPoint(x: anchor.maxX - size.width, y: anchor.maxY + 24)
        case .above(let anchor):
            origin = CGPoint(x: anchor.midX - size.width / 2, y: anchor.minY - 18 - size.height)
        case .under(let anchor):
            size.height = min(size.height, max(room.maxY - anchor.maxY - 18, 200))
            origin = CGPoint(x: anchor.minX, y: anchor.maxY + 18)
        }
        origin.x = min(max(origin.x, room.minX), room.maxX - size.width)
        origin.y = min(max(origin.y, room.minY), room.maxY - size.height)
        return CGRect(origin: origin, size: size)
    }
}

final class GlassMenuController: UIViewController {
    private static let padding: CGFloat = 12, widths: ClosedRange<CGFloat> = 430...640
    private static let rowHeight: CGFloat = 66, groupGap: CGFloat = 14, headerHeight: CGFloat = 54

    private let menu: GlassMenu
    private let place: GlassMenu.Place
    private let closed: () -> Void
    private let panel = GlassMenuPanel()
    private let header = UILabel()
    private let list = UIScrollView()
    private var rows: [GlassMenuRow] = []
    private var lines: [UIView] = []
    private var wanted: Int
    private let pressKey = UUID()
    private var isLeaving = false

    init(menu: GlassMenu, place: GlassMenu.Place, closed: @escaping () -> Void) {
        self.menu = menu
        self.place = place
        self.closed = closed
        wanted = menu.start
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    static var isOpen: Bool { host() == nil }

    /// Whatever is on top: a page, a cover, the player.
    static func host() -> UIViewController? {
        var top = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?
            .rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top is GlassMenuController ? nil : top
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.addSubview(panel)
        header.text = menu.title
        header.font = GlassMenuRow.font(23, AppType.Weight.body)
        header.textColor = UIColor(white: 1, alpha: 0.61)
        header.accessibilityTraits = .header
        panel.addSubview(header)
        list.showsVerticalScrollIndicator = false
        list.contentInsetAdjustmentBehavior = .never
        list.clipsToBounds = true
        panel.addSubview(list)
        for (number, group) in menu.groups.enumerated() {
            if number > 0 {
                let line = UIView()
                line.backgroundColor = UIColor(white: 1, alpha: 0.13)
                lines.append(line)
                list.addSubview(line)
            }
            for item in group {
                let row = GlassMenuRow(item: item) { [weak self] in self?.leave(running: item.run) }
                rows.append(row)
                list.addSubview(row)
            }
        }
        panel.accessibilityViewIsModal = true
        panel.accessibilityContainerType = .semanticGroup
        panel.accessibilityLabel = String(localized: "menu.accessibility \(menu.title)")

        let back = UITapGestureRecognizer(target: self, action: #selector(backPressed))
        back.allowedPressTypes = [NSNumber(value: UIPress.PressType.menu.rawValue)]
        view.addGestureRecognizer(back)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let inner = max(rows.map(\.fittingWidth).max() ?? 0, 0)
        let width = min(max(inner + 2 * Self.padding, Self.widths.lowerBound), Self.widths.upperBound)
        let listHeight = CGFloat(rows.count) * Self.rowHeight + CGFloat(lines.count) * Self.groupGap
        let frame = GlassMenuLayout.frame(
            CGSize(width: width, height: Self.headerHeight + listHeight + 2 * Self.padding), at: place, on: view.bounds)
        panel.bounds.size = frame.size
        panel.center = CGPoint(x: frame.midX, y: frame.midY)
        header.frame = CGRect(x: Self.padding + 18, y: Self.padding, width: frame.width - 2 * (Self.padding + 18), height: 46)
        list.frame = CGRect(
            x: Self.padding, y: Self.padding + Self.headerHeight, width: frame.width - 2 * Self.padding,
            height: frame.height - Self.headerHeight - 2 * Self.padding)
        var y: CGFloat = 0, row = 0
        for (number, group) in menu.groups.enumerated() {
            if number > 0 {
                lines[number - 1].frame = CGRect(x: 18, y: y + Self.groupGap / 2, width: list.bounds.width - 36, height: 1)
                y += Self.groupGap
            }
            for _ in group {
                rows[row].frame = CGRect(x: 0, y: y, width: list.bounds.width, height: Self.rowHeight)
                row += 1
                y += Self.rowHeight
            }
        }
        list.contentSize = CGSize(width: list.bounds.width, height: y)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Every press is this menu's: whatever goes around on the page behind stands still.
        RemotePresses.shared.add(pressKey, .init(down: { [weak self] type in
            self?.pressed(type)
            return true
        }))
        view.layoutIfNeeded()
        panel.alpha = 0
        if !UIAccessibility.isReduceMotionEnabled {
            panel.transform = CGAffineTransform(translationX: 0, y: -10).scaledBy(x: 0.94, y: 0.94)
        }
        UIView.animate(withDuration: 0.16, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
            self.panel.alpha = 1
        }
        UIView.animate(springDuration: 0.24, bounce: 0.15, options: .allowUserInteraction) {
            self.panel.transform = .identity
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        RemotePresses.shared.remove(pressKey)
    }

    // MARK: - Focus

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        rows.indices.contains(wanted) ? [rows[wanted]] : rows
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        if let row = context.nextFocusedView as? GlassMenuRow, let index = rows.firstIndex(of: row) { wanted = index }
    }

    private func pressed(_ type: UIPress.PressType) {
        guard let step = type.step(along: .vertical), !isLeaving,
              let next = MenuLoop.target(
                of: wanted, by: step, count: rows.count, sinceMove: RemotePresses.shared.sinceMove)
        else { return }
        RemotePresses.shared.afterEngine { [weak self] in
            guard let self, !isLeaving else { return }
            wanted = next
            setNeedsFocusUpdate()
            updateFocusIfNeeded()
        }
    }

    // MARK: - Leaving

    @objc private func backPressed() { leave(running: nil) }

    private func leave(running action: (() -> Void)?) {
        guard !isLeaving else { return }
        isLeaving = true
        UIView.animate(withDuration: 0.12, delay: 0, options: .curveEaseIn) {
            self.panel.alpha = 0
        } completion: { [self] _ in
            // The view keeps its place until the focus has gone back to what opened the menu.
            presentingViewController?.dismiss(animated: false) { [closed] in
                closed()
                action?()
            }
        }
    }
}

/// The menu's ground: dark glass, drawn. Live glass would be worked out again on every frame.
private final class GlassMenuPanel: UIView {
    private static let radius: CGFloat = 30

    override class var layerClass: AnyClass { CAGradientLayer.self }

    init() {
        super.init(frame: .zero)
        guard let ground = layer as? CAGradientLayer else { return }
        ground.colors = [
            UIColor(red: 54 / 255, green: 54 / 255, blue: 61 / 255, alpha: 0.96).cgColor,
            UIColor(red: 27 / 255, green: 27 / 255, blue: 32 / 255, alpha: 0.97).cgColor,
        ]
        ground.startPoint = CGPoint(x: 0.2, y: 0)
        ground.endPoint = CGPoint(x: 0.8, y: 1)
        ground.cornerRadius = Self.radius
        ground.cornerCurve = .continuous
        ground.borderWidth = 1
        ground.borderColor = UIColor(white: 1, alpha: 0.13).cgColor
        ground.shadowColor = UIColor.black.cgColor
        ground.shadowOpacity = 0.5
        ground.shadowRadius = 30
        ground.shadowOffset = CGSize(width: 0, height: 18)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        // A given outline, so the shadow is not worked out from the contents.
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: Self.radius).cgPath
    }
}

private final class GlassMenuRow: UIView {
    private static let ink = UIColor(red: 0.043, green: 0.043, blue: 0.059, alpha: 1)
    private static let side: CGFloat = 18, iconSide: CGFloat = 28, pictureSide: CGFloat = 44
    private static let accent = UIColor(red: 1, green: 0.416, blue: 0.075, alpha: 1)

    static func font(_ size: CGFloat, _ weight: CGFloat) -> UIFont {
        AppType.interFont(size: size, weight: weight).map { $0 as UIFont } ?? .systemFont(ofSize: size, weight: .medium)
    }

    private let item: GlassMenu.Item
    private let choose: () -> Void
    private let ground = UIView()
    private let icon: UIView
    private let label = UILabel()
    private let check = UIImageView()

    init(item: GlassMenu.Item, choose: @escaping () -> Void) {
        self.item = item
        self.choose = choose
        switch item.icon {
        case .symbol(let name):
            let image = UIImageView(image: UIImage(
                systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: 25, weight: .medium)))
            image.contentMode = .center
            icon = image
        case .picture(let picture):
            icon = UIHostingConfiguration { picture }.margins(.all, 0).makeContentView()
            icon.backgroundColor = .clear
        case .none: icon = UIView()
        }
        super.init(frame: .zero)
        ground.backgroundColor = UIColor(white: 1, alpha: 0.95)
        ground.layer.cornerRadius = 20
        ground.layer.cornerCurve = .continuous
        ground.alpha = 0
        label.text = item.title
        label.font = Self.font(27, 520)
        label.lineBreakMode = .byTruncatingTail
        check.image = UIImage(
            systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 24, weight: .semibold))
        check.tintColor = Self.accent
        check.contentMode = .center
        check.isHidden = !item.isChecked
        for view in [ground, icon, label, check] {
            view.isUserInteractionEnabled = false
            addSubview(view)
        }
        paint(isFocused: false)
        // Counts a press that began here. The one that opened the menu ends in the card it began on.
        let press = UITapGestureRecognizer(target: self, action: #selector(pressed))
        press.allowedPressTypes = [NSNumber(value: UIPress.PressType.select.rawValue)]
        addGestureRecognizer(press)
        isAccessibilityElement = true
        accessibilityLabel = item.title
        accessibilityTraits = item.isChecked ? [.button, .selected] : .button
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private var iconWidth: CGFloat {
        switch item.icon {
        case .picture: Self.pictureSide
        case .symbol: Self.iconSide
        case .none: 0
        }
    }
    private var iconGap: CGFloat { iconWidth == 0 ? 0 : 18 }

    var fittingWidth: CGFloat {
        2 * Self.side + iconWidth + iconGap + label.intrinsicContentSize.width.rounded(.up) + (item.isChecked ? 50 : 8)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        ground.frame = bounds
        icon.frame = CGRect(x: Self.side, y: (bounds.height - iconWidth) / 2, width: iconWidth, height: iconWidth)
        let x = icon.frame.maxX + iconGap, end = bounds.width - Self.side - (item.isChecked ? 46 : 0)
        label.frame = CGRect(x: x, y: 0, width: max(0, end - x), height: bounds.height)
        check.frame = CGRect(x: bounds.width - Self.side - 32, y: 0, width: 32, height: bounds.height)
    }

    override var canBecomeFocused: Bool { true }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        let isMine = context.nextFocusedView === self
        guard isMine || context.previouslyFocusedView === self else { return }
        // What gains the focus shows it at once, only what loses it fades.
        paint(isFocused: isMine)
        if isMine { ground.layer.removeAllAnimations() }
        UIView.animate(withDuration: isMine ? 0 : 0.12, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.ground.alpha = isMine ? 1 : 0
        }
    }

    private func paint(isFocused: Bool) {
        let color: UIColor = item.isDestructive
            ? (isFocused ? UIColor(red: 0.78, green: 0.10, blue: 0.08, alpha: 1) : UIColor(red: 1, green: 0.42, blue: 0.38, alpha: 1))
            : (isFocused ? Self.ink : .white)
        label.textColor = color
        icon.tintColor = color.withAlphaComponent(0.9)
    }

    @objc private func pressed() { choose() }

    override func accessibilityActivate() -> Bool {
        choose()
        return true
    }
}
#endif
