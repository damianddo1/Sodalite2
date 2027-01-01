import SwiftUI

/// The one switch for the iPhone's own layout. iPad, Mac and Apple TV keep theirs.
enum PhoneLayout {
    @MainActor static let isOn: Bool = {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .phone
        #else
        false
        #endif
    }()

    #if os(iOS)
    /// The app's whole window, for what is drawn before any page knows its size.
    @MainActor static var screen: CGSize {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.effectiveGeometry.coordinateSpace.bounds.size }
            .first ?? CGSize(width: 440, height: 956)
    }

    /// What the clock and the bars at the edges of the screen take, without the bar of a pushed page.
    @MainActor static var windowInsets: UIEdgeInsets {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow?.safeAreaInsets }.first ?? .zero
    }
    #endif
}

/// What the phone's bar tells the page of one tab.
@MainActor @Observable
final class PhoneTab {
    /// Bumped by a tap on the tab that is already open.
    var toTop = 0
    /// Settings, pushed in the tab it was opened from.
    var showsSettings = false
    /// Which of All, Movies and Shows an empty page's button asked for; spent by the tab.
    var wants: BrowseTab?
}

extension EnvironmentValues {
    @Entry var phoneTab: PhoneTab?
}

/// The sizes of the iPhone's pages, chosen by the space there is and never by the name of a phone.
nonisolated struct PhoneMetrics: Equatable, Sendable {
    enum Shape: Equatable, Sendable {
        /// An ordinary phone held upright.
        case tall
        /// Short and narrow: a folding phone that is closed, or any phone on its side.
        case short
        /// A folding phone that is open.
        case openTall, openWide
    }

    let shape: Shape
    /// Before the first card, and after the last thing on a line.
    var margin: CGFloat
    var spacing: CGFloat
    var wide: CGSize
    var poster: CGSize
    /// The banner, and the picture behind it, from the top of the screen.
    var hero: CGFloat
    var art: CGFloat
    /// The banner's words stay clear of this much on the right.
    var heroTrailing: CGFloat
    var titleSize: CGFloat
    var button: CGFloat
    /// Under the last row, besides what the system keeps clear.
    var bottom: CGFloat

    var isOpen: Bool { shape == .openTall || shape == .openWide }

    static func shape(of size: CGSize) -> Shape {
        if min(size.width, size.height) >= 600 { return size.width > size.height ? .openWide : .openTall }
        return size.height < size.width * 1.6 ? .short : .tall
    }

    /// `size` is the whole screen, bars included.
    init(size: CGSize) {
        shape = Self.shape(of: size)
        func wideCard(_ width: CGFloat) -> CGSize { CGSize(width: width, height: (width * 9 / 16).rounded()) }
        func posterCard(_ width: CGFloat) -> CGSize { CGSize(width: width, height: width * 1.5) }
        switch shape {
        case .tall:
            // Two thirds of the screen on a phone smaller than the one this was drawn for.
            let height = min(640, (size.height * 0.67).rounded())
            (margin, spacing, wide, poster) = (20, 12, wideCard(280), posterCard(126))
            (hero, art, heroTrailing, titleSize, button, bottom) = (height, height, 20, 36, 48, 24)
        case .short:
            let height = min(500, (size.height * 0.88).rounded())
            (margin, spacing, wide, poster) = (20, 12, wideCard(252), posterCard(116))
            (hero, art, heroTrailing, titleSize, button, bottom) = (height, height + 20, 20, 36, 39, 28)
        case .openTall:
            (margin, spacing, wide, poster) = (30, 16, wideCard(292), posterCard(140))
            (hero, art, heroTrailing, titleSize, button, bottom) = (640, 700, 220, 46, 48, 24)
        case .openWide:
            (margin, spacing, wide, poster) = (30, 16, wideCard(292), posterCard(142))
            (hero, art, heroTrailing, titleSize, button, bottom) = (
                480, size.height, (size.width / 2 + 20).rounded(), 46, 48, 36)
        }
    }

    /// The same measurements for a grid: as many cards side by side as come closest to their drawn size, just
    /// large or small enough to fill the width.
    func filling(_ width: CGFloat, isWide: Bool) -> (metrics: PhoneMetrics, columns: Int) {
        let drawn = isWide ? wide : poster
        let columns = max(1, Int(((width + spacing) / (drawn.width + spacing)).rounded()))
        let side = max(1, ((width - spacing * CGFloat(columns - 1)) / CGFloat(columns)).rounded(.down))
        let card = CGSize(width: side, height: (side * drawn.height / drawn.width).rounded())
        var metrics = self
        if isWide { metrics.wide = card } else { metrics.poster = card }
        return (metrics, columns)
    }

    /// Whether the clock and the bars stand in a column on the right, as on a folding phone.
    static func keepsClockAside(_ insets: EdgeInsets) -> Bool { insets.trailing > 60 && insets.leading < 20 }

    static let wideCorner: CGFloat = 13
    static let posterCorner: CGFloat = 12
    /// Nothing that can be touched is smaller.
    static let touch: CGFloat = 44
}

/// Which card lights Home. There is no focus on a phone, so the row nearest the middle of the screen has
/// it, and in that row the first card that can be seen.
nonisolated enum PhoneLightRule {
    struct Row: Equatable, Sendable {
        let id: String
        let middle: CGFloat
    }

    /// How far the page is scrolled before the banner lets go of the light.
    static let bannerReach: CGFloat = 150
    /// Where on the screen a row is looked for.
    static let height: CGFloat = 0.46
    /// How much nearer another row has to be to take the light, so it never flickers between two.
    static let lead: CGFloat = 36
    /// How long scrolling rests before the light moves.
    static let settles: Duration = .milliseconds(90)

    static func row(nearest target: CGFloat, in rows: [Row], holding: String?) -> String? {
        guard let best = rows.min(by: { abs($0.middle - target) < abs($1.middle - target) }) else { return nil }
        if let held = rows.first(where: { $0.id == holding }),
           abs(held.middle - target) - abs(best.middle - target) < lead { return held.id }
        return best.id
    }

    /// The first card with no more than two fifths of it past the row's left edge.
    static func firstVisible(offset: CGFloat, card: CGFloat, pitch: CGFloat, inset: CGFloat = 0, count: Int) -> Int {
        guard count > 0, pitch > 0 else { return 0 }
        let index = ((offset - inset - card * 0.4) / pitch).rounded(.up)
        return min(max(Int(index), 0), count - 1)
    }
}
