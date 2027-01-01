#if os(iOS)
import SwiftUI

/// How far one row is moved sideways. Only the glow of the card it lights reads it.
@MainActor @Observable
final class PhoneRowSlide {
    var offset: CGFloat = 0
}

/// Where a page of rows was left, for the same page in another tab.
struct PhonePagePlace: Equatable {
    let row: String
    let top: CGFloat
}

/// What lights a page of rows on the iPhone, and where the page stands. Scrolling writes here on every frame, so
/// what a view can see changes only when there is something new to draw.
@MainActor @Observable
final class PhoneHomeLight {
    /// The card that lights the page.
    struct Lit: Equatable {
        let row: String
        let card: String
        /// The card's place in the page before its row is moved sideways.
        let frame: CGRect
        let glow: CGImage?
        /// A second glow of the same card, once its row has moved on the page, is a new one.
        let turn: Int
    }

    /// Nil while the banner has the light.
    private(set) var lit: Lit?
    /// The page's two colors.
    private(set) var light = ArtworkLight.neutral
    /// Behind everything: the banner's picture, or the lit title's.
    private(set) var art: Art?
    struct Art: Equatable { let url: URL, image: UIImage }
    /// The banner's picture steps back as soon as the page leaves it, not when a long scroll ends.
    private(set) var isAtBanner = true
    /// Scrolled far enough for the top edge to need shade.
    private(set) var hasLeftTop = false
    /// The banner turns its pages only while it is really on screen.
    private(set) var showsBanner = true

    var metrics = PhoneMetrics(size: CGSize(width: 440, height: 956)) {
        didSet { if metrics != oldValue { moved() } }
    }
    @ObservationIgnored var screen = CGSize(width: 440, height: 956)
    /// Nil while there is no banner.
    @ObservationIgnored private var banner: (art: Art?, light: ArtworkLight)?
    /// A title's own page picture, by the page's rules about spoilers.
    @ObservationIgnored var backdrop: (RowCard) -> URL? = { _ in nil }
    @ObservationIgnored var auth: () -> ImageAuth? = { nil }

    @ObservationIgnored private var scrolled: CGFloat = 0
    @ObservationIgnored private var strips: [String: CGRect] = [:]
    @ObservationIgnored private var rows: [String: CardRow] = [:]
    /// The page's rows. One on its way out still tells where it stands, after it has left.
    @ObservationIgnored private var kept: Set<String>?
    @ObservationIgnored private var slides: [String: PhoneRowSlide] = [:]
    /// The row nearest the middle when scrolling last rested, for keeping it in view when the phone opens.
    @ObservationIgnored private(set) var resting: String?
    @ObservationIgnored private var movedAt = ContinuousClock.now
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var reading: (row: String, card: String, task: Task<Void, Never>)?
    @ObservationIgnored private var turn = 0

    // MARK: - Told by the page

    func scroll(to offset: CGFloat) {
        scrolled = offset
        let left = offset > 40, top = offset < 80, banner = offset <= PhoneLightRule.bannerReach
        if isAtBanner != banner { isAtBanner = banner }
        if hasLeftTop != left { hasLeftTop = left }
        if showsBanner != top { showsBanner = top }
        moved()
    }

    func slide(of row: String) -> PhoneRowSlide {
        if let slide = slides[row] { return slide }
        let slide = PhoneRowSlide()
        slides[row] = slide
        return slide
    }

    func slid(_ row: String, to offset: CGFloat) {
        slide(of: row).offset = offset
        moved()
    }

    func place(_ row: CardRow, at strip: CGRect) {
        rows[row.id] = row
        guard strips[row.id] != strip else { return }
        strips[row.id] = strip
        moved()
    }

    func show(_ row: CardRow) {
        rows[row.id] = row
        moved()
    }

    /// Rows that left the page give no light, and take their picture along.
    func keep(only ids: Set<String>) {
        kept = ids
        strips = strips.filter { ids.contains($0.key) }
        rows = rows.filter { ids.contains($0.key) }
        if let lit, !ids.contains(lit.row), banner == nil { withAnimation(.easeInOut(duration: 0.8)) { art = nil } }
        moved()
    }

    func banner(_ art: Art?, light: ArtworkLight) {
        banner = (art, light)
        if lit == nil { showBanner() }
    }

    func removeBanner() {
        banner = nil
        moved()
    }

    // MARK: - Where the page stands

    /// The row in the middle of the screen, and how far from the top of the screen it begins.
    /// Nil while the page is at its top.
    var place: PhonePagePlace? {
        guard hasLeftTop, let row = middle, let strip = strips[row] else { return nil }
        return PhonePagePlace(row: row, top: strip.minY - scrolled)
    }

    /// How far to scroll for that. Nil until the row has been laid out at the screen's width.
    func offset(for place: PhonePagePlace) -> CGFloat? {
        strips[place.row].flatMap { abs($0.width - screen.width) < 1 ? max(0, $0.minY - place.top) : nil }
    }

    // MARK: - The light

    private func moved() {
        movedAt = .now
        guard waiting == nil else { return }
        waiting = Task { [weak self] in
            while let self, !Task.isCancelled {
                let rest = PhoneLightRule.settles - (ContinuousClock.now - movedAt)
                if rest <= .zero { break }
                try? await Task.sleep(for: rest)
            }
            self?.waiting = nil
            self?.settle()
        }
    }

    private var middle: String? {
        // A strip as wide as the screen was before the phone was opened or closed says nothing any more.
        let known = strips.filter { abs($0.value.width - screen.width) < 1 && kept?.contains($0.key) != false }
            .map { PhoneLightRule.Row(id: $0.key, middle: $0.value.midY - scrolled) }
        return PhoneLightRule.row(nearest: screen.height * PhoneLightRule.height, in: known, holding: resting)
    }

    private func settle() {
        resting = middle
        if banner != nil, scrolled <= PhoneLightRule.bannerReach { return showBanner() }
        guard let id = resting, let row = rows[id], let strip = strips[id], !row.cards.isEmpty else { return }
        let size = metrics.size(of: row.cards[0]), pitch = metrics.pitch(of: row)
        let inset = metrics.rankInset(of: row.cards[0])
        let index = PhoneLightRule.firstVisible(
            offset: slide(of: id).offset, card: size.width, pitch: pitch, inset: inset, count: row.cards.count)
        let card = row.cards[index]
        let frame = CGRect(
            origin: CGPoint(x: metrics.margin + CGFloat(index) * pitch + inset, y: strip.minY + PhoneMetrics.above),
            size: size)
        if reading?.row == id, reading?.card == card.id { return }
        if reading == nil, let lit, lit.row == id, lit.card == card.id, lit.frame == frame { return }
        read(card, in: id, frame: frame)
    }

    private func read(_ card: RowCard, in row: String, frame: CGRect) {
        reading?.task.cancel()
        let page = backdrop(card)
        reading = (row, card.id, Task { [weak self] in
            let read = card.pictures.isEmpty ? nil : await PhoneGlow.reading(of: card.pictures, card: frame.size)
            guard let self, !Task.isCancelled else { return }
            turn += 1
            let new = Lit(row: row, card: card.id, frame: frame, glow: read?.glow, turn: turn)
            withAnimation(.easeInOut(duration: 0.7)) { self.lit = new }
            withAnimation(.easeInOut(duration: 0.8)) { self.light = read?.light ?? .neutral }
            reading = nil
            guard let page, let picture = await Self.picture(page, auth()), self.lit == new else { return }
            withAnimation(.easeInOut(duration: 0.8)) { self.art = Art(url: page, image: picture) }
        })
    }

    private func showBanner() {
        reading?.task.cancel()
        reading = nil
        guard let banner else { return }
        if lit != nil { withAnimation(.easeInOut(duration: 0.7)) { lit = nil } }
        if light != banner.light { withAnimation(.easeInOut(duration: 0.8)) { light = banner.light } }
        if art != banner.art { withAnimation(.easeInOut(duration: 0.8)) { art = banner.art } }
    }

    /// A finished picture, from the cache or the server.
    static func picture(_ url: URL, _ auth: ImageAuth?) async -> UIImage? {
        if let known = ImageCache.shared.image(for: url) { return known }
        guard let auth else { return nil }
        await ImageCache.prefetch([url], auth: auth)
        return ImageCache.shared.image(for: url)
    }
}

extension PhoneMetrics {
    /// Room over and under a row's cards.
    static let above: CGFloat = 10
    static let below: CGFloat = 6

    /// What a card measures here. Its own size says only which shape it has.
    func size(of card: RowCard) -> CGSize {
        switch card.kind {
        case .wide, .tile, .library, .provider: return wide
        case .person: return poster
        case .poster, .ranked, .showAll:
            guard let own = card.size, own.height > 0 else { return poster }
            let ratio = own.width / own.height
            return ratio > 1.2 ? wide : ratio > 0.9 ? CGSize(width: poster.width, height: poster.width) : poster
        }
    }

    /// The place in a Top 10 stands before the poster.
    func rankInset(of card: RowCard) -> CGFloat {
        if case .ranked = card.kind { return (poster.width / 2).rounded() }
        return 0
    }

    func pitch(of row: CardRow) -> CGFloat {
        guard let card = row.cards.first else { return poster.width + spacing }
        return size(of: card).width + rankInset(of: card) + spacing
    }
}
#endif
