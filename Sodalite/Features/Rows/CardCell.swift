#if os(tvOS)
import SwiftUI

/// One card, drawn by UIKit: a picture with its corners, prepared marks over it and two lines of text.
/// Nothing in it is worked out while a row moves.
final class CardCell: UICollectionViewCell {
    static let reuseID = "card"

    /// What the captions need below the picture.
    static let captionHeight: CGFloat = {
        CardRowsMetrics.captionGap + titleFont.lineHeight.rounded(.up)
            + CardRowsMetrics.captionSpacing + subtitleFont.lineHeight.rounded(.up)
    }()

    static let titleFont = font(size: 25, weight: AppType.Weight.control)
    static let subtitleFont = font(size: 22, weight: AppType.Weight.body)
    static let rowTitleFont = font(size: 35, weight: AppType.Weight.heading)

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
    private let number = UIImageView()
    private let showAll = UIStackView()
    /// Only on a card that has had the focus.
    private var ring: (shadow: UIImageView, line: UIImageView)?

    private var size = CGSize.zero
    private var loading: Task<Void, Never>?
    private var hasPicture = false
    /// What a tile shows until then.
    private var ground: UIImage?
    private var ringColor = UIColor(ArtworkLight.neutral.one.overWhite(0.35))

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

        for view in [shade, progress, pills, mark, check] {
            view.isHidden = true
            lift.addSubview(view)
        }
        titleLabel.font = Self.titleFont
        titleLabel.textColor = .label
        subtitleLabel.font = Self.subtitleFont
        subtitleLabel.textColor = .secondaryLabel
        lift.addSubview(titleLabel)
        lift.addSubview(subtitleLabel)
        isAccessibilityElement = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Content

    /// Where the picture sits in the cell: behind a Top 10's number it starts further in.
    static func pictureX(for card: RowCard, metrics: CardRowsMetrics, style: CardPictures.Style) -> CGFloat {
        guard case .ranked(let rank) = card.kind,
              let number = CardPictures.rank(rank, poster: metrics.poster, style) else { return 0 }
        return max(0, number.size.width - 2 * CardPictures.margin - metrics.poster.width * 0.06)
    }

    func show(_ card: RowCard, metrics: CardRowsMetrics, style: CardPictures.Style) {
        let isNew = self.card?.id != card.id
        if isNew || self.card?.pictures != card.pictures { dropPicture() }
        self.card = card
        size = metrics.size(of: card.kind)
        ground = card.kind == .tile ? CardPictures.ground(size: size, style) : nil
        let isTile = card.kind == .tile, isShowAll = card.kind == .showAll

        let x = Self.pictureX(for: card, metrics: metrics, style: style)
        lift.transform = .identity
        lift.frame = CGRect(x: x, y: 0, width: size.width, height: bounds.height)
        picture.frame = CGRect(origin: .zero, size: size)
        icon.frame = picture.frame
        icon.image = UIImage(systemName: card.symbol)
        titleLabel.isHidden = isTile || isShowAll
        subtitleLabel.isHidden = titleLabel.isHidden
        if !titleLabel.isHidden {
            let top = size.height + CardRowsMetrics.captionGap, line = Self.titleFont.lineHeight.rounded(.up)
            titleLabel.frame = CGRect(x: 0, y: top, width: size.width, height: line)
            subtitleLabel.frame = CGRect(
                x: 0, y: top + line + CardRowsMetrics.captionSpacing, width: size.width,
                height: Self.subtitleFont.lineHeight.rounded(.up))
            titleLabel.text = card.title
            subtitleLabel.text = card.subtitle
        }

        if case .ranked(let rank) = card.kind {
            put(CardPictures.rank(rank, poster: metrics.poster, style), in: number, at: .topLeft)
        } else {
            number.isHidden = true
        }
        put(isTile ? CardPictures.tile(card.title, size: size, style) : nil, in: shade, at: .topLeft)
        put(card.mark.flatMap { CardPictures.mark($0, style) }, in: mark, at: .topRight, inset: 10)
        put(CardPictures.pills(card.pills, rating: card.rating, style), in: pills, at: .topLeft)
        put(card.isPlayed ? CardPictures.check(style) : nil, in: check, at: .topRight)
        put(card.progress.flatMap { CardPictures.progress($0, width: size.width, style) }, in: progress, at: .bottomLeft)

        showsAll(isShowAll)
        if !hasPicture { showGround() }
        setLifted(isFocused, animated: false)

        accessibilityLabel = isShowAll
            ? String(localized: "home.showAll")
            : [card.title, card.subtitle, card.mark ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
        accessibilityTraits = isShowAll || isTile ? .button : []
        accessibilityValue = card.progress.map { progress in
            [progress.fraction.formatted(.percent.precision(.fractionLength(0))), progress.remaining]
                .compactMap { $0 }.joined(separator: ", ")
        }
    }

    /// The pictures carry `CardPictures.margin` around them for their shadows.
    private func put(_ image: UIImage?, in view: UIImageView, at corner: UIRectCorner, inset: CGFloat = 0) {
        view.isHidden = image == nil
        view.image = image
        guard let image else { return }
        let margin = CardPictures.margin - inset
        view.frame = CGRect(
            x: corner == .topRight ? size.width - image.size.width + margin : -margin,
            y: corner == .bottomLeft ? size.height - image.size.height + margin : -margin,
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
        let isShowAll = card?.kind == .showAll
        icon.isHidden = isShowAll || card?.kind == .tile
        picture.backgroundColor = isShowAll
            ? UIColor(isFocused ? Color.Theme.focusFill : Color.Theme.restFill)
            : UIColor(Color.Theme.surface)
        picture.image = ground
        // The faint edge every picture has. The See All card has none, and a tile's lies over its shade.
        picture.layer.borderColor = UIColor(white: 1, alpha: isShowAll || ground != nil ? 0 : 0.12).cgColor
    }

    /// From the cache at once, and otherwise when it has been loaded off the main thread.
    func loadPicture(auth: @autoclosure () -> ImageAuth) {
        guard let card, !hasPicture, loading == nil, !card.pictures.isEmpty else { return }
        if let known = CardArtwork.known(card.pictures) { return set(known, fades: false) }
        let auth = auth(), urls = card.pictures
        loading = Task { [weak self] in
            let image = await CardArtwork.load(urls, auth: auth)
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
        icon.isHidden = true
        guard fades, window != nil else { return picture.image = image }
        UIView.transition(with: picture, duration: 0.25, options: [.transitionCrossDissolve, .allowUserInteraction]) {
            self.picture.image = image
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        dropPicture()
        ringColor = UIColor(ArtworkLight.neutral.one.overWhite(0.35))
        ring?.line.tintColor = ringColor
    }

    // MARK: - Focus

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        let isMine = context.nextFocusedItem === self
        guard isMine || context.previouslyFocusedItem === self else { return }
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
        if ring == nil {
            let radius = ArtworkCorner.radius + outset
            let shadow = UIImageView(image: FocusRingPicture.picture(.shadow, radius: radius))
            let line = UIImageView(image: FocusRingPicture.picture(.ring, radius: radius))
            shadow.tintColor = .black
            line.tintColor = ringColor
            shadow.alpha = 0
            line.alpha = 0
            lift.insertSubview(shadow, aboveSubview: check)
            lift.insertSubview(line, aboveSubview: shadow)
            ring = (shadow, line)
        }
        let away = -(outset + FocusRingPicture.margin)
        let frame = CGRect(origin: .zero, size: size).insetBy(dx: away, dy: away)
        ring?.shadow.frame = frame
        ring?.line.frame = frame
    }

    /// The artwork's own colour on the ring, once it has been read.
    func wear(_ light: ArtworkLight) {
        ringColor = UIColor(light.one.overWhite(0.35))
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
#endif
