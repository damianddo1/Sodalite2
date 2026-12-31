import SwiftUI

extension EnvironmentValues {
    /// This card's own menu is open, and it goes on looking selected (Apple TV).
    @Entry var holdsMenu = false
}

#if os(tvOS)
/// A native view with a menu for the card in it that has the focus.
@MainActor
protocol HoldMenuSource: UIView {
    func holdMenu(for focused: UIView) -> HoldMenuOffer?
}

struct HoldMenuOffer {
    let menu: GlassMenu
    /// What the menu stands beside, in the window. Nil is whatever has the focus.
    var frame: CGRect?
    /// Told when the menu opens and when it has gone.
    var isOpen: (Bool) -> Void = { _ in }
}

/// Opens the menu of whatever has the focus when Select is held. One recognizer for the whole app: it
/// begins only where there is a menu, and then takes the press away from the card it began on.
@MainActor
final class HoldMenus: NSObject, UIGestureRecognizerDelegate {
    static let shared = HoldMenus()

    /// As long as the system's own menu takes. Longer than any click (`StableTapModifier.clickHoldLimit`).
    private static let hold: TimeInterval = 0.5

    private weak var window: UIWindow?
    /// The focused card where SwiftUI draws it. UIKit's are found from the focus itself.
    private var focused: (id: UUID, offer: () -> HoldMenuOffer?)?
    private var offer: HoldMenuOffer?

    func attach() {
       
        guard window == nil else { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        // The first card of a launch has the focus before its window is the key one.
        guard let found = scenes.compactMap({ $0.keyWindow ?? $0.windows.first }).first else {
            return DispatchQueue.main.async { [self] in if focused != nil { attach() } }
        }
        window = found
        let press = UILongPressGestureRecognizer(target: self, action: #selector(held))
        press.allowedPressTypes = [NSNumber(value: UIPress.PressType.select.rawValue)]
        press.minimumPressDuration = Self.hold
        press.delegate = self
        found.addGestureRecognizer(press)
    }

    func enter(_ id: UUID, _ offer: @escaping () -> HoldMenuOffer?) {
        focused = (id, offer)
        attach()
    }

    func leave(_ id: UUID) { if focused?.id == id { focused = nil } }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        offer = current()
        return offer != nil
    }

    /// A SwiftUI button takes the press as it goes down. Where there is a menu it waits for the hold to
    /// fail, which a click does as it is let go, when the button acts anyway.
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
    ) -> Bool {
        current() != nil
    }

    @objc private func held(_ press: UILongPressGestureRecognizer) {
        guard press.state == .began, let offer else { return }
        self.offer = nil
        open(offer)
    }

    private var focusedItem: (any UIFocusItem)? {
        window.flatMap { UIFocusSystem.focusSystem(for: $0)?.focusedItem }
    }

    private func current() -> HoldMenuOffer? {
        guard !GlassMenuController.isOpen else { return nil }
        if let view = focusedItem as? UIView {
            var next: UIView? = view
            while let here = next {
                if let source = here as? any HoldMenuSource { return source.holdMenu(for: view) }
                next = here.superview
            }
        }
        return focused?.offer()
    }

    /// In the window.
    var focusedFrame: CGRect? {
        attach()
        guard let window, let item = focusedItem else { return nil }
        if let view = item as? UIView { return view.convert(view.bounds, to: nil) }
        guard let space = item.parentFocusEnvironment?.focusItemContainer?.coordinateSpace else { return nil }
        return space.convert(item.frame, to: window)
    }
}

private struct HoldMenuModifier: ViewModifier {
    let menu: () -> GlassMenu?

    /// The entries as they are now, not as they were when the focus came.
    private final class Latest { var menu: () -> GlassMenu? = { nil } }

    @FocusState private var isFocused: Bool
    @State private var isOpen = false
    @State private var id = UUID()
    @State private var latest = Latest()

    func body(content: Content) -> some View {
        latest.menu = menu
        return content
            .environment(\.holdsMenu, isOpen)
            .focused($isFocused)
            .onChange(of: isFocused, initial: true) { _, isFocused in
                guard isFocused else { return HoldMenus.shared.leave(id) }
                HoldMenus.shared.enter(id) { [latest] in
                    latest.menu().map { HoldMenuOffer(menu: $0, isOpen: { isOpen = $0 }) }
                }
            }
            .onDisappear { HoldMenus.shared.leave(id) }
            .accessibilityAction(named: Text("menu.open")) {
                guard let menu = latest.menu() else { return }
                HoldMenus.shared.open(HoldMenuOffer(menu: menu, isOpen: { isOpen = $0 }))
            }
    }
}

extension HoldMenus {
    fileprivate func open(_ offer: HoldMenuOffer) {
        guard let frame = offer.frame ?? focusedFrame else { return }
        // Before it opens, because the card hears of the focus leaving while it does.
        offer.isOpen(true)
        if !offer.menu.open(at: .beside(frame), closed: { offer.isOpen(false) }) { offer.isOpen(false) }
    }

    /// For VoiceOver, whose list of actions has no hold.
    static func action(_ offer: @escaping () -> HoldMenuOffer?) -> UIAccessibilityCustomAction {
        UIAccessibilityCustomAction(name: String(localized: "menu.open")) { _ in
            guard let offer = offer() else { return false }
            shared.open(offer)
            return true
        }
    }
}

extension View {
    /// What holding Select on this offers. Nil is no menu. Goes outside of everything that takes the focus.
    func holdMenu(_ menu: @escaping () -> GlassMenu?) -> some View { modifier(HoldMenuModifier(menu: menu)) }
}

extension GlassMenu.Item {
    init(
        _ key: String.LocalizationValue, _ symbol: String, isChecked: Bool = false, isDestructive: Bool = false,
        run: @escaping () -> Void
    ) {
        self.init(String(localized: key), symbol: symbol, isChecked: isChecked, isDestructive: isDestructive, run: run)
    }
}
#endif
