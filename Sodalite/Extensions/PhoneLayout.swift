import SwiftUI

/// The one switch for the layout iPhone and iPad share. Mac and Apple TV keep theirs.
enum PhoneLayout {
    /// What only a phone does, such as turning the player sideways, asks for a phone instead.
    @MainActor static let isOn: Bool = {
        #if os(iOS)
        true
        #else
        false
        #endif
    }()

    /// An iPad has no fold and no clock at the side, so its large shapes are its own.
    nonisolated static let isPad: Bool = {
        #if os(iOS)
        if Thread.isMainThread { return MainActor.assumeIsolated { UIDevice.current.userInterfaceIdiom == .pad } }
        return DispatchQueue.main.sync { UIDevice.current.userInterfaceIdiom == .pad }
        #else
        return false
        #endif
    }()

    #if os(iOS)
    /// The app's whole window, for what is drawn before any page knows its size.
    @MainActor static var screen: CGSize {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.effectiveGeometry.coordinateSpace.bounds.size }
            .first ?? CGSize(width: 440, height: 956)
    }

    /// How far a window's own buttons reach into it from the left, on an iPad. Nothing on a phone or a full screen.
    @MainActor static var windowButtons: CGFloat {
        guard isPad, let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first
        else { return 0 }
        return max(0, window.edgeInsets(for: .safeArea(cornerAdaptation: .horizontal)).left - window.safeAreaInsets.left)
    }

    /// Where the bar at the top of a page may begin.
    @MainActor static func leading(_ space: PhonePageSpace) -> CGFloat {
        PhoneMetrics.leading(space.metrics, insets: space.insets, window: windowInsets.top, buttons: windowButtons)
    }

    /// What the clock and the bars at the edges of the screen take, without the bar of a pushed page.
    @MainActor static var windowInsets: UIEdgeInsets {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow?.safeAreaInsets }.first ?? .zero
    }
    #endif
}

extension View {
    /// Apple's own answer to a pointer, on an iPad alone.
    @ViewBuilder
    func padPointer(_ shape: some Shape = Capsule(), lifts: Bool = false) -> some View {
        #if os(iOS)
        if PhoneLayout.isPad {
            contentShape(.hoverEffect, shape).hoverEffect(lifts ? .lift : .highlight)
        } else {
            self
        }
        #else
        self
        #endif
    }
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

/// The sizes of the iPhone's and the iPad's pages, chosen by the space there is and never by the name of a device.
nonisolated struct PhoneMetrics: Equatable, Sendable {
    enum Shape: Equatable, Sendable {
        /// An ordinary phone held upright.
        case tall
        /// Short and narrow: a folding phone that is closed, or any phone on its side.
        case short
        /// A folding phone that is open.
        case openTall, openWide
        /// An iPad, or a window on it that is about as large. A smaller window is one of the phones above.
        case padTall, padWide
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

    /// Room for a large poster with everything else beside it.
    var isOpen: Bool { shape == .openTall || shape == .openWide || isPad }
    var isWide: Bool { shape == .openWide || shape == .padWide }
    var isPad: Bool { shape == .padTall || shape == .padWide }
    /// Settings with its list at the left and the page beside it.
    var splitsSettings: Bool { isWide || isPad }

    static func shape(of size: CGSize, isPad: Bool = PhoneLayout.isPad) -> Shape {
        if min(size.width, size.height) >= 600 {
            if isPad { return size.width > size.height ? .padWide : .padTall }
            return size.width > size.height ? .openWide : .openTall
        }
        return size.height < size.width * 1.6 ? .short : .tall
    }

    /// `size` is the whole screen, bars included.
    init(size: CGSize, isPad: Bool = PhoneLayout.isPad) {
        shape = Self.shape(of: size, isPad: isPad)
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
        case .padTall, .padWide:
            // By the area, so that turning an iPad changes how many cards there are and not how large they are.
            let card = min(178, max(146, ((size.width * size.height).squareRoot() * 0.16).rounded()))
            (margin, spacing, wide, poster) = (40, 18, wideCard(card * 2), posterCard(card))
            // The first row stays in view under the banner.
            hero = (size.height * (shape == .padWide ? 0.64 : 0.58)).rounded()
            art = shape == .padWide ? size.height : hero + 70
            heroTrailing = max(40, size.width - 40 - Self.padWords)
            (titleSize, button, bottom) = (54, 50, 36)
        }
    }

    /// The same measurements for a grid: as many cards side by side as come closest to their drawn size, just
    /// large or small enough to fill the width.
    func filling(_ width: CGFloat, isWide: Bool) -> (metrics: PhoneMetrics, columns: Int) {
        let drawn = isWide ? wide : poster
        // A grid on an iPad holds a few more than its rows show side by side.
        let asked = drawn.width * (isPad && !isWide ? 0.84 : 1)
        let columns = max(1, Int(((width + spacing) / (asked + spacing)).rounded()))
        let side = max(1, ((width - spacing * CGFloat(columns - 1)) / CGFloat(columns)).rounded(.down))
        let card = CGSize(width: side, height: (side * drawn.height / drawn.width).rounded())
        var metrics = self
        if isWide { metrics.wide = card } else { metrics.poster = card }
        return (metrics, columns)
    }

    /// Whether the clock and the bars stand in a column on the right, as on a folding phone.
    static func keepsClockAside(_ insets: EdgeInsets) -> Bool { insets.trailing > 60 && insets.leading < 20 }

    /// Where an iPad's tabs end. The system counts a second bar for a moment where a page comes up first.
    static func padTop(_ insets: EdgeInsets, window: CGFloat) -> CGFloat { min(insets.top, window + 62) }

    /// Whether a page's own bar is the first thing in an iPad's window: in a narrow one the tabs are at the bottom.
    static func padTabsAreBelow(_ insets: EdgeInsets, window: CGFloat) -> Bool { insets.top < window + 30 }

    /// Where a page's own bar begins: after the window's own buttons, `buttons` wide, when it stands beside them.
    static func leading(_ metrics: PhoneMetrics, insets: EdgeInsets, window: CGFloat, buttons: CGFloat) -> CGFloat {
        let isPadShape = metrics.shape == .padTall || metrics.shape == .padWide
        guard buttons > 0, !isPadShape || padTabsAreBelow(insets, window: window) else { return metrics.margin }
        return max(metrics.margin, buttons + 8)
    }

    /// No line of words on an iPad is longer.
    static let padWords: CGFloat = 620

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
