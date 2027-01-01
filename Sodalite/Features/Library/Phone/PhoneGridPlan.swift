import SwiftUI

/// Where every card of a grid stands, worked out rather than asked for, so that any one of thousands can be
/// brought up at once.
nonisolated struct PhoneGridPlan: Equatable, Sendable {
    let columns: Int
    /// From the top of the page to the first card.
    var top: CGFloat = 0
    /// One card with its words, and the room under it.
    var card: CGFloat = 0
    var spacing: CGFloat = 0
    /// What the bar at the top covers.
    var covered: CGFloat = 0

    private var pitch: CGFloat { card + spacing }

    /// The first card of the line that is highest on the screen, counting a line that is less than half gone.
    func first(at offset: CGFloat, of count: Int) -> Int {
        guard pitch > 0, count > 0 else { return 0 }
        let line = max(0, ((offset + covered - top) / pitch).rounded())
        return min(Int(line) * columns, max(0, count - 1))
    }

    /// How far to scroll for the line with this card to stand right under the bar.
    func offset(of index: Int) -> CGFloat {
        max(0, top + CGFloat(index / max(1, columns)) * pitch - covered - 12)
    }

    /// Three side by side on a phone, four on a folding one held upright and six across it. More where a
    /// phone lies on its side, and five to eight on an iPad.
    static func columns(width: CGFloat, poster: CGFloat, spacing: CGFloat, shape: PhoneMetrics.Shape) -> Int {
        if shape == .padTall || shape == .padWide {
            return min(8, max(5, Int(((width + spacing) / (poster * 0.84 + spacing)).rounded())))
        }
        let fits = Int(((width + spacing) / (poster + spacing)).rounded())
        return max(shape == .openWide ? 6 : shape == .openTall ? 4 : 3, fits)
    }
}

/// The room of a grid page on each shape of screen.
nonisolated struct PhoneGridMetrics: Equatable, Sendable {
    let bar: CGRect
    /// Where the page's name begins, with a bar over it and without.
    let title: CGFloat
    let plainTitle: CGFloat
    let strip: EdgeInsets
    /// Beside the Back button the bar has to be part of the system's own, which takes every touch there.
    let isInSystemBar: Bool

    /// `insets` count the bar with the Back button, `window` is the top of the screen without it. `buttons` is how
    /// far an iPad window's own buttons move Back to the right.
    init(size: CGSize, insets: EdgeInsets, window: CGFloat, margin: CGFloat, buttons: CGFloat = 0) {
        let rail = insets.trailing, isAside = PhoneMetrics.keepsClockAside(insets)
        let shape = PhoneMetrics.shape(of: size)
        // On an iPad the tabs are there, so the bar stands under them.
        isInSystemBar = !isAside && shape != .padTall && shape != .padWide
        func bar(_ x: CGFloat, _ y: CGFloat, to end: CGFloat, _ height: CGFloat) -> CGRect {
            CGRect(x: x, y: y, width: max(120, end - x), height: height)
        }
        switch shape {
        case .tall:
            // Beside the Back button.
            let top = max(window - 2, 18)
            self.bar = bar(70 + buttons, top, to: size.width - 14, 48)
            (title, plainTitle) = (top + 66, top + 60)
            strip = EdgeInsets(top: top + 94, leading: 0, bottom: insets.bottom + 44, trailing: 2)
        case .openTall:
            // Between the Back button and the clock.
            self.bar = bar(84, 24, to: size.width - 132, 48)
            (title, plainTitle) = (96, 90)
            strip = EdgeInsets(top: 150, leading: 0, bottom: insets.bottom + 44, trailing: 2)
        case .short where !isAside:
            // A phone on its side, with the Back button on the left.
            let top = max((window + insets.top) / 2 - 20, 8)
            self.bar = bar(margin + 58 + buttons, top, to: size.width - margin - rail, 40)
            (title, plainTitle) = (top + 58, top + 52)
            strip = EdgeInsets(top: top + 50, leading: 0, bottom: 22, trailing: rail)
        case .short:
            self.bar = bar(margin, 20, to: size.width - rail - 10, 40)
            (title, plainTitle) = (84, 24)
            strip = EdgeInsets(top: 88, leading: 0, bottom: 22, trailing: rail)
        case .padTall, .padWide:
            // Under the tabs and the Back button, which share the top of the screen.
            let top = PhoneMetrics.padTop(insets, window: window)
            self.bar = bar(margin, top + 8, to: min(size.width - margin, margin + 700), 48)
            (title, plainTitle) = (top + 72, top + 12)
            strip = EdgeInsets(top: top + 72, leading: 0, bottom: insets.bottom + 22, trailing: 2)
        case .openWide:
            self.bar = bar(margin, 22, to: min(size.width - rail - 20, margin + 700), 48)
            (title, plainTitle) = (88, 28)
            strip = EdgeInsets(top: 88, leading: 0, bottom: 22, trailing: rail)
        }
    }
}
