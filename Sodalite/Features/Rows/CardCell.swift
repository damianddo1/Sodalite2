#if os(tvOS)
import SwiftUI

/// One card, drawn by UIKit: a picture with its corners, prepared marks over it and two lines of text.
/// Nothing in it is worked out while a row moves.
final class CardCell: UICollectionViewCell {
    static let reuseID = "card"

    /// What the words need below the picture.
    static func captionHeight(of card: RowCard) -> CGFloat {
        guard card.kind.hasCaption else { return 0 }
        guard card.kind.isPerson else { return twoLines }
        let name = CardRowsMetrics.captionGap + nameHeight
        return card.subtitle.isEmpty ? name : name + CardRowsMetrics.captionSpacing + roleHeight(card.subtitle)
    }

    private static let twoLines = CardRowsMetrics.captionGap + titleFont.lineHeight.rounded(.up)
        + CardRowsMetrics.captionSpacing + subtitleFont.lineHeight.rounded(.up)

    private static func roleHeight(_ role: String) -> CGFloat {
        let width = (role as NSString).size(withAttributes: [.font: roleFont]).width
        return width > CardRowsMetrics.person.width ? twoRoleLines : oneRoleLine
    }

    /// The system's text styles stand on taller lines on some Apple TVs than their fonts say, so
    /// SwiftUI is asked for theirs.
    private static func height(of text: Text) -> CGFloat {
        UIHostingController(rootView: text.fixedSize()).sizeThatFits(in: UIView.layoutFittingExpandedSize)
            .height.rounded(.up)
    }

    static let largeRowTitleHeight = height(of: Text(verbatim: "A").font(.title3).fontWeight(.semibold))
    private static let nameHeight = height(of: Text(verbatim: "A").font(.caption))
    private static let oneRoleLine = height(of: Text(verbatim: "A").font(.caption2))
    private static let twoRoleLines = height(of: Text(verbatim: "A\nA").font(.caption2))

    static let titleFont = font(size: 25, weight: AppType.Weight.control)
    static let subtitleFont = font(size: 22, weight: AppType.Weight.body)
    static let rowTitleFont = font(size: 35, weight: AppType.Weight.heading)
    static let largeRowTitleFont = UIFont.systemFont(
        ofSize: UIFont.preferredFont(forTextStyle: .title3).pointSize, weight: .semibold)
    /// Under a portrait (`MediaCastRow`).
    private static let nameFont = UIFont.preferredFont(forTextStyle: .caption1)
    private static let roleFont = UIFont.preferredFont(forTextStyle: .caption2)

    private static func font(size: CGFloat, weight: CGFloat) -> UIFont {
        AppType.interFont(size: size, weight: weight).map { $0 as UIFont }
            ?? .systemFont(ofSize: size, weight: weight < 550 ? .medium : .semibold)
    }

    private(set) var card: RowCard?
    /// What lifts: all but a Top 10's number.
    private let lift = UIView()
    private let picture = UIImageView()
    private let icon = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let shade = UIImageView()
    private let mark = UIImageView()
    private let pills = UIImageView()
    private let check = UIImageView()
    private let progress = UIImageView()
    private let airs = UIImageView()
    private let server = UIImageView()
    private let status = UIImageView()
    private let number = UIImageView()
    /// Only on a card that has had them.
    private lazy var caption = add(WideCaption())
    private lazy var logo = add(ProviderLogo())
    private let showAll = UIStackView()
    /// Only on a card that has had the focus.
    private var ring: (shadow: UIImageView, line: UIImageView)?
    private var ringIsRound = false

    private var size = CGSize.zero
    private var loading: Task<Void, Never>?
    private var hasPicture = false
    /// What a tile shows until then.
    private var ground: UIImage?
    /// The artwork's own colours, once they have been read.
    private var light = ArtworkLight.neutral
    private var ringColor: UIColor { UIColor(light.one.overWhite(0.35)) }

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.clipsToBounds = false
        contentView.addSubview(number)
        contentView.addSubview(lift)

        picture.contentMode = .scaleAspectFill
        picture.clipsToBounds = true
        picture.layer.cornerRadius = ArtworkCorner.radius
        picture.layer.cornerCurve = .continuous
        picture.layer.borderWidth = 1
        lift.addSubview(picture)

        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 40)
        icon.tintColor = .tertiaryLabel
        icon.contentMode = .center
        lift.addSubview(icon)

        for view in [shade, progress, pills, mark, check, airs, server, status] {
            view.isHidden = true
            lift.addSubview(view)
        }
        titleLabel.textColor = .label
        titleLabel.minimumScaleFactor = 0.85
        writes(asPerson: false)
        lift.addSubview(titleLabel)
        lift.addSubview(subtitleLabel)
        isAccessibilityElement = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Over the picture and its shade, under the ring.
    private func add<View: UIView>(_ view: View) -> View {
        view.isHidden = true
        lift.insertSubview(view, aboveSubview: shade)
        return view
    }

    private func writes(asPerson isPerson: Bool) {
        titleLabel.font = isPerson ? Self.nameFont : Self.titleFont
        titleLabel.textAlignment = isPerson ? .center : .natural
        titleLabel.adjustsFontSizeToFitWidth = isPerson
        subtitleLabel.font = isPerson ? Self.roleFont : Self.subtitleFont
        subtitleLabel.textColor = isPerson ? .tertiaryLabel : .secondaryLabel
        subtitleLabel.textAlignment = titleLabel.textAlignment
        subtitleLabel.numberOfLines = isPerson ? 2 : 1
    }

    // MARK: - Content

    /// Where the picture sits in the cell: behind a Top 10's number it starts further in.
    static func pictureX(for card: RowCard, metrics: CardRowsMetrics, style: CardPictures.Style) -> CGFloat {
        guard case .ranked(let rank) = card.kind,
              let number = CardPictures.rank(rank, poster: metrics.poster, style) else { return 0 }
        return max(0, number.size.width - 2 * CardPictures.margin - metrics.poster.width * 0.06)
    }

    func show(_ card: RowCard, metrics: CardRowsMetrics, style: CardPictures.Style) {
        let style = style.fitting(card)
        let isNew = self.card?.id != card.id, isPerson = card.kind.isPerson
        if isPerson != (self.card?.kind.isPerson ?? false) { writes(asPerson: isPerson) }
        let isOther = isNew || self.card?.pictures != card.pictures || self.card?.isVeiled != card.isVeiled
        self.card = card
        size = metrics.size(of: card)
        ground = switch card.kind {
        case .tile: CardPictures.ground(size: size, isTinted: card.isTinted, style)
        case .library(let showsName):
            CardPictures.library(symbol: card.symbol, name: showsName ? nil : card.title, size: size, style)
        case .person(let initials): CardPictures.initials(initials, diameter: size.height, style)
        default: nil
        }
        if isOther { dropPicture() }
        let isShowAll = card.kind == .showAll

        let x = Self.pictureX(for: card, metrics: metrics, style: style)
        lift.transform = .identity
        lift.frame = CGRect(x: x, y: 0, width: size.width, height: bounds.height)
        picture.frame = isPerson
            ? CGRect(x: (size.width - size.height) / 2, y: 0, width: size.height, height: size.height)
            : CGRect(origin: .zero, size: size)
        picture.layer.cornerRadius = isPerson ? size.height / 2 : ArtworkCorner.radius
        picture.layer.cornerCurve = isPerson ? .circular : .continuous
        icon.frame = picture.frame
        icon.preferredSymbolConfiguration = card.isVeiled
            ? UIImage.SymbolConfiguration(textStyle: .title2) : UIImage.SymbolConfiguration(pointSize: 40)
        icon.tintColor = card.isVeiled ? UIColor(white: 1, alpha: 0.85) : .tertiaryLabel
        icon.image = UIImage(systemName: card.isVeiled ? "eye.slash" : card.symbol)
        titleLabel.isHidden = !card.kind.hasCaption
        subtitleLabel.isHidden = titleLabel.isHidden
        if !titleLabel.isHidden {
            let top = size.height + CardRowsMetrics.captionGap, line = isPerson ? Self.nameHeight : Self.titleFont.lineHeight.rounded(.up)
            titleLabel.frame = CGRect(x: 0, y: top, width: size.width, height: line)
            subtitleLabel.frame = CGRect(
                x: 0, y: top + line + CardRowsMetrics.captionSpacing, width: size.width,
                height: isPerson ? Self.roleHeight(card.subtitle) : Self.subtitleFont.lineHeight.rounded(.up))
            titleLabel.text = card.title
            subtitleLabel.text = card.subtitle
        }

        if case .ranked(let rank) = card.kind {
            put(CardPictures.rank(rank, poster: metrics.poster, style), in: number, at: .topLeft)
        } else {
            number.isHidden = true
        }
        put(shadePicture(for: card, style), in: shade, at: .topLeft)
        put(card.mark.flatMap { CardPictures.mark($0, style) }, in: mark, at: .topRight, inset: 10)
        put(card.status.flatMap { CardPictures.status($0, style) }, in: status, at: .topRight, inset: 8)
        put(CardPictures.pills(card.pills, rating: card.rating, style), in: pills, at: .topLeft)
        put(card.isPlayed ? CardPictures.check(style) : nil, in: check, at: .topRight)
        put(card.airs.flatMap { CardPictures.pills([$0], rating: nil, style) }, in: airs, at: .bottomRight)
        put(card.server.flatMap { CardPictures.server($0, style) }, in: server, at: .topRight)
        let below = card.kind == .wide ? nil : card.progress
        put(below.flatMap { CardPictures.progress($0, width: size.width, style) }, in: progress, at: .bottomLeft)
        if card.kind == .wide {
            caption.frame = picture.frame
            caption.show(card, light: light)
            caption.isHidden = false
        } else if caption.superview != nil {
            caption.isHidden = true
        }
        if case .provider(let url) = card.kind {
            logo.frame = picture.frame
            logo.show(url, name: CardPictures.providerName(card.title, size: size, style))
            logo.isHidden = false
        } else if logo.superview != nil {
            logo.isHidden = true
        }

        showsAll(isShowAll)
        if !hasPicture { showGround() }
        setLifted(isFocused || isHeld, animated: false)

        accessibilityLabel = isShowAll
            ? String(localized: "home.showAll")
            : [card.isVeiled ? String(localized: "spoiler.hidden") : "", card.title, card.subtitle,
               card.mark ?? "",
               card.status.map { String(localized: String.LocalizationValue($0.localizationKey)) } ?? "", card.server ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
        accessibilityTraits = isShowAll || isPerson || card.kind.isTile ? .button : []
        accessibilityValue = card.airs ?? card.progress.map { progress in
            [progress.fraction.formatted(.percent.precision(.fractionLength(0))), progress.remaining]
                .compactMap { $0 }.joined(separator: ", ")
        }
    }

    /// What lies over the picture. It carries the faint edge, which would otherwise be under it.
    private func shadePicture(for card: RowCard, _ style: CardPictures.Style) -> UIImage? {
        switch card.kind {
        case .tile, .library(showsName: true): CardPictures.tile(card.title, size: size, style)
        case .provider where !card.pictures.isEmpty: CardPictures.providerShade(size: size, style)
        case .wide: CardPictures.wideShade(size: size, style)
        default: nil
        }
    }

    /// The pictures carry `CardPictures.margin` around them for their shadows.
    private func put(_ image: UIImage?, in view: UIImageView, at corner: UIRectCorner, inset: CGFloat = 0) {
        view.isHidden = image == nil
        view.image = image
        guard let image else { return }
        let margin = CardPictures.margin - inset
        view.frame = CGRect(
            x: corner == .topRight || corner == .bottomRight ? size.width - image.size.width + margin : -margin,
            y: corner == .bottomLeft || corner == .bottomRight ? size.height - image.size.height + margin : -margin,
            width: image.size.width, height: image.size.height)
    }

    private func showsAll(_ shows: Bool) {
        if shows, showAll.superview == nil {
            let symbol = UIImageView(image: UIImage(
                systemName: "square.grid.2x2", withConfiguration: UIImage.SymbolConfiguration(textStyle: .title2)))
            symbol.contentMode = .center
            let label = UILabel()
            label.text = String(localized: "home.showAll")
            label.font = .systemFont(ofSize: UIFont.preferredFont(forTextStyle: .callout).pointSize, weight: .semibold)
            label.textAlignment = .center
            label.numberOfLines = 0
            showAll.axis = .vertical
            showAll.alignment = .center
            // A line of UIKit's stands three points lower than SwiftUI's 12.
            showAll.spacing = 9
            showAll.addArrangedSubview(symbol)
            showAll.addArrangedSubview(label)
            lift.addSubview(showAll)
        }
        showAll.isHidden = !shows
        guard shows else { return }
        let fitting = showAll.systemLayoutSizeFitting(
            CGSize(width: size.width - 24, height: size.height),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        showAll.frame = CGRect(
            x: 12, y: (size.height - fitting.height - 3) / 2, width: size.width - 24, height: fitting.height)
    }

    // MARK: - Picture

    private func showGround() {
        let isShowAll = card?.kind == .showAll, isPerson = card?.kind.isPerson == true
        var fill = UIColor(Color.Theme.surface), hasShade = false
        switch card?.kind {
        case .showAll: fill = UIColor(isFocused ? Color.Theme.focusFill : Color.Theme.restFill)
        case .person: fill = .clear
        case .provider:
            fill = UIColor(white: 0.08, alpha: 1)
            hasShade = card?.pictures.isEmpty == false
        case .tile, .library(showsName: true), .wide: hasShade = true
        default: break
        }
        icon.isHidden = isShowAll || isPerson || card?.kind.isTile == true
        picture.backgroundColor = fill
        picture.image = ground
        // The faint edge every picture has. The See All card has none, and a shade brings its own.
        picture.layer.borderColor = UIColor(white: 1, alpha: isShowAll || isPerson || hasShade ? 0 : 0.12).cgColor
    }

    /// From the cache at once, and otherwise when it has been loaded off the main thread.
    func loadPicture(auth: @autoclosure () -> ImageAuth) {
        guard let card else { return }
        if case .provider = card.kind { logo.load(auth: auth()) }
        guard !hasPicture, loading == nil, !card.pictures.isEmpty else { return }
        let urls = card.pictures, size = size, isVeiled = card.isVeiled
        let known = isVeiled ? VeiledArtwork.known(urls, size: size) : CardArtwork.known(urls)
        if let known { return set(known, fades: false) }
        let signIn = auth()
        loading = Task { [weak self] in
            let image = isVeiled
                ? await VeiledArtwork.make(urls, size: size, auth: signIn) : await CardArtwork.load(urls, auth: signIn)
            guard !Task.isCancelled, let self else { return }
            loading = nil
            if let image { set(image, fades: true) }
        }
    }

    func dropPicture() {
        loading?.cancel()
        loading = nil
        hasPicture = false
        showGround()
    }

    private func set(_ image: UIImage, fades: Bool) {
        hasPicture = true
        icon.isHidden = card?.isVeiled != true
        if card?.isVeiled == true { picture.backgroundColor = .clear }
        guard fades, window != nil else { return picture.image = image }
        UIView.transition(with: picture, duration: 0.25, options: [.transitionCrossDissolve, .allowUserInteraction]) {
            self.picture.image = image
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        dropPicture()
        isHeld = false
        light = .neutral
        ring?.line.tintColor = ringColor
    }

    // MARK: - Focus

    /// In a grid the card's place has the focus, and the card shows it.
    var isHeld = false

    func hold(_ held: Bool) {
        guard held != isHeld else { return }
        isHeld = held
        setLifted(held, animated: true)
    }

    /// While its menu is open the card looks selected, though the menu has the focus.
    func keep(_ kept: Bool) {
        isHeld = kept
        if !kept, !isFocused { setLifted(false, animated: true) }
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        let isMine = context.nextFocusedItem === self
        guard isMine || context.previouslyFocusedItem === self, !isHeld else { return }
        setLifted(isMine, animated: true)
    }

    private func setLifted(_ lifted: Bool, animated: Bool) {
        if lifted { addRing() }
        let scale = FocusResponse.card.lifted(width: size.width).scale
        let changes = { [self] in
            lift.transform = lifted ? CGAffineTransform(scaleX: scale, y: scale) : .identity
            ring?.line.alpha = lifted ? 1 : 0
            ring?.shadow.alpha = lifted ? 1 : 0
            if card?.kind == .showAll {
                picture.backgroundColor = UIColor(lifted ? Color.Theme.focusFill : Color.Theme.restFill)
                for view in showAll.arrangedSubviews {
                    let color: UIColor = lifted ? .label : .secondaryLabel
                    view.tintColor = color
                    (view as? UILabel)?.textColor = color
                }
            }
        }
        guard animated else { return changes() }
        // From wherever the card is: a new press never waits for the last one.
        if UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.15, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut], animations: changes)
        } else {
            // `FocusResponse.card`'s spring.
            UIView.animate(springDuration: 0.34, bounce: 0.28, options: [.beginFromCurrentState, .allowUserInteraction], animations: changes)
        }
    }

    /// The two finished pictures every other card wears (`MediaFocusRing`).
    private func addRing() {
        let outset = MediaFocusRing<RoundedRectangle>.outset
        let isRound = card?.kind.isPerson == true
        if ring != nil, ringIsRound != isRound {
            ring?.shadow.removeFromSuperview()
            ring?.line.removeFromSuperview()
            ring = nil
        }
        if ring == nil {
            ringIsRound = isRound
            let radius = (isRound ? size.height / 2 : ArtworkCorner.radius) + outset
            let shadow = UIImageView(image: isRound
                ? FocusRingPicture.circle(.shadow, radius: radius) : FocusRingPicture.picture(.shadow, radius: radius))
            let line = UIImageView(image: isRound
                ? FocusRingPicture.circle(.ring, radius: radius) : FocusRingPicture.picture(.ring, radius: radius))
            shadow.tintColor = .black
            line.tintColor = ringColor
            shadow.alpha = 0
            line.alpha = 0
            lift.insertSubview(shadow, belowSubview: titleLabel)
            lift.insertSubview(line, aboveSubview: shadow)
            ring = (shadow, line)
        }
        let away = -(outset + FocusRingPicture.margin)
        let frame = picture.frame.insetBy(dx: away, dy: away)
        ring?.shadow.frame = frame
        ring?.line.frame = frame
    }

    /// The artwork's own colour on the ring, once it has been read.
    func wear(_ light: ArtworkLight) {
        self.light = light
        if card?.kind == .wide { caption.wear(light) }
        guard let line = ring?.line else { return }
        UIView.transition(with: line, duration: 0.3, options: [.transitionCrossDissolve, .allowUserInteraction, .beginFromCurrentState]) {
            line.tintColor = self.ringColor
        }
    }

    /// The picture's place, for the glow behind it.
    var pictureFrame: CGRect {
        CGRect(x: frame.minX + lift.center.x - size.width / 2, y: frame.minY, width: size.width, height: size.height)
    }
}

// MARK: - Words on a picture

/// The title, the second line and how far through it the viewer is, on a wide card (`MediaCard`).
private final class WideCaption: UIView {
    private static let titleFont = AppType.interFont(size: 28, weight: AppType.Weight.heading).map { $0 as UIFont }
        ?? .systemFont(ofSize: 28, weight: .semibold)
    /// Digits of one width, so that the time does not jump.
    private static let timeFont = UIFont(descriptor: CardCell.subtitleFont.fontDescriptor.addingAttributes([
        .featureSettings: [[
            UIFontDescriptor.FeatureKey.type: kNumberSpacingType,
            UIFontDescriptor.FeatureKey.selector: kMonospacedNumbersSelector,
        ]],
    ]), size: 0)
    private static let side: CGFloat = 18, bottom: CGFloat = 16, bar: CGFloat = 6

    private let title = UILabel(), subtitle = UILabel(), time = UILabel()
    private let track = UIView(), fill = CAGradientLayer()
    private var fraction: CGFloat?

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        title.font = Self.titleFont
        title.textColor = .white
        subtitle.font = CardCell.subtitleFont
        time.font = Self.timeFont
        for label in [subtitle, time] { label.textColor = UIColor(white: 1, alpha: 0.85) }
        track.backgroundColor = UIColor(white: 1, alpha: 0.30)
        track.layer.cornerRadius = Self.bar / 2
        fill.cornerRadius = Self.bar / 2
        fill.startPoint = CGPoint(x: 0, y: 0.5)
        fill.endPoint = CGPoint(x: 1, y: 0.5)
        track.layer.addSublayer(fill)
        for view in [title, subtitle, time, track] { addSubview(view) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ card: RowCard, light: ArtworkLight) {
        title.text = card.title
        subtitle.text = card.subtitle
        time.text = card.progress?.remaining
        fraction = card.progress.map { CGFloat(min(max($0.fraction, 0), 1)) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        wear(light)
        place()
        CATransaction.commit()
    }

    func wear(_ light: ArtworkLight) {
        fill.colors = [UIColor.white.cgColor, UIColor(light.one.color).cgColor]
    }

    private func place() {
        let width = bounds.width - 2 * Self.side
        var y = bounds.height - Self.bottom
        track.isHidden = fraction == nil
        if let fraction {
            y -= Self.bar
            track.frame = CGRect(x: Self.side, y: y, width: width, height: Self.bar)
            fill.frame = CGRect(x: 0, y: 0, width: max(Self.bar, width * fraction), height: Self.bar)
            y -= 12
        }
        let line = CardCell.subtitleFont.lineHeight.rounded(.up)
        y -= line
        let timeWidth = time.text == nil ? 0 : min(width, time.intrinsicContentSize.width.rounded(.up))
        time.frame = CGRect(x: Self.side + width - timeWidth, y: y, width: timeWidth, height: line)
        subtitle.frame = CGRect(
            x: Self.side, y: y, width: max(0, width - (timeWidth > 0 ? timeWidth + 12 : 0)), height: line)
        let titleLine = Self.titleFont.lineHeight.rounded(.up)
        title.frame = CGRect(x: Self.side, y: y - 3 - titleLine, width: width, height: titleLine)
    }
}

/// A network's logo, and its name until that is there or where it has none.
private final class ProviderLogo: UIView {
    private let logo = UIImageView(), name = UIImageView()
    private var url: URL?
    private var loading: Task<Void, Never>?

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        logo.contentMode = .scaleAspectFit
        addSubview(name)
        addSubview(logo)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ url: URL?, name picture: UIImage?) {
        name.image = picture
        name.frame = bounds.insetBy(dx: -CardPictures.margin, dy: -CardPictures.margin)
        logo.frame = bounds.insetBy(dx: 28, dy: 28)
        guard self.url != url else { return }
        self.url = url
        loading?.cancel()
        loading = nil
        logo.image = nil
        name.isHidden = false
    }

    func load(auth: ImageAuth) {
        guard let url, logo.image == nil, loading == nil else { return }
        if let known = CardArtwork.known([url]) { return set(known) }
        loading = Task { [weak self] in
            let image = await CardArtwork.load([url], auth: auth)
            guard !Task.isCancelled, let self else { return }
            loading = nil
            if let image { set(image) }
        }
    }

    private func set(_ image: UIImage) {
        logo.image = image
        name.isHidden = true
    }
}
#endif
