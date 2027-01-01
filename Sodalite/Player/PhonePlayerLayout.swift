import CoreGraphics
import Foundation

/// Where everything in the iPhone's and the iPad's player goes, chosen by the space there is and never by the name of a
/// phone. Pure geometry, in the player's screen coordinates, so it can be tested without a device.
nonisolated struct PhonePlayerLayout: Equatable, Sendable {
    enum Mode: Equatable, Sendable {
        /// Sideways: an ordinary phone, a folding phone that is closed, one that is open.
        case wide, shortWide, openWide
        /// Upright: the same three.
        case tall, short, openTall
        /// Half folded and standing, the picture above the fold and the controls below it.
        case folded
        /// An iPad, or a window on it that is about as large. Smaller windows are one of the phones above.
        case padWide, padTall
    }

    /// The space the system keeps clear, without its UIKit type so the tests can write one.
    struct Insets: Equatable, Sendable {
        var top: CGFloat = 0, left: CGFloat = 0, bottom: CGFloat = 0, right: CGFloat = 0
    }

    let mode: Mode
    let size: CGSize
    let insets: Insets
    /// The upright half and the half on the table, while folded.
    let fold: FoldLayout?

    /// What a window's own buttons take from the left at the top, on an iPad.
    let corner: CGFloat
    let isPad: Bool

    init(size: CGSize, insets: Insets = Insets(), fold: FoldLayout? = nil, corner: CGFloat = 0, isPad: Bool = false) {
        self.size = size
        self.insets = insets
        self.fold = fold
        self.corner = corner
        self.isPad = isPad
        mode = Self.mode(of: size, isFolded: fold != nil, isPad: isPad)
    }

    static func mode(of size: CGSize, isFolded: Bool, isPad: Bool = false) -> Mode {
        if isFolded { return .folded }
        let short = min(size.width, size.height), long = max(size.width, size.height)
        let isWide = size.width > size.height
        // A window that is almost square has no room for the controls under its picture.
        if isPad, short >= 600 { return isWide || size.height < size.width * 9 / 16 + 480 ? .padWide : .padTall }
        if short >= 600 { return isWide ? .openWide : .openTall }
        if long < short * 1.6 { return isWide ? .shortWide : .short }
        return isWide ? .wide : .tall
    }

    /// The controls lie over the picture; otherwise they stand under it.
    var isWide: Bool { mode == .wide || mode == .shortWide || mode == .openWide || mode == .padWide }
    /// A folding phone that is open, half folded included.
    var isOpen: Bool { mode == .openWide || mode == .openTall || mode == .folded }
    /// A folding phone that is closed: everything on it is a little smaller.
    var isSmall: Bool { mode == .short || mode == .shortWide }
    /// Filling the screen makes sense only where the picture has the screen, or a half of it, to itself.
    var allowsFill: Bool { isWide || mode == .folded }

    // MARK: - The picture

    /// The picture itself at 16:9, for what is placed or touched relative to it.
    func picture(fills: Bool) -> CGRect {
        let whole = CGRect(origin: .zero, size: size)
        if isWide { return fills ? whole : Self.fit(in: whole) }
        if let fold {
            if fills { return fold.videoArea }
            let height = min(fold.videoArea.height - 6, (size.width * 9 / 16).rounded())
            return CGRect(x: 0, y: 6, width: size.width, height: height)
        }
        let top: CGFloat = switch mode {
        case .short: max(76, insets.top + 14)
        case .openTall: 128
        // The picture and what is under it stand around the middle of a taller screen.
        case .padTall: (size.height * 0.16).rounded()
        default: max(insets.top + 60, (size.height * 0.1276).rounded())
        }
        return CGRect(x: 0, y: top, width: size.width, height: (size.width * 9 / 16).rounded())
    }

    /// What the player's own views are given: nil leaves them the whole screen, as the system lays them out.
    func videoArea(fills: Bool) -> CGRect? { isWide ? nil : picture(fills: fills) }

    static func fit(in area: CGRect, aspect: CGFloat = 16 / 9) -> CGRect {
        guard area.width > 0, area.height > 0 else { return area }
        let width = min(area.width, area.height * aspect), height = width / aspect
        return CGRect(x: area.midX - width / 2, y: area.midY - height / 2, width: width, height: height)
    }

    // MARK: - The controls

    private var hasPad: Bool { mode == .padWide || mode == .padTall }
    var topButton: CGFloat { isSmall ? 35 : hasPad ? 46 : 44 }
    var roundButton: CGFloat { isSmall ? 38 : hasPad ? 52 : 48 }
    var playButton: CGFloat {
        switch mode {
        case .wide: 86
        case .openWide: 98
        case .padWide: 108
        case .padTall: 88
        case .shortWide: 68
        case .tall, .openTall: 78
        case .short: 62
        case .folded: 88
        }
    }

    /// Close, picture in picture, Fit and Fill start here; AirPlay ends at the other side.
    var topLeading: CGFloat { max(side, corner > 0 ? corner + 10 : 0) }

    private var side: CGFloat {
        switch mode {
        // No camera and no clock at the side of a window.
        case .wide where isPad, .shortWide where isPad: 20
        case .padWide, .padTall: 28
        case .wide: max(62, insets.left)
        case .shortWide: insets.left > 20 ? insets.left + 6 : 62
        case .openWide, .openTall: 24
        case .tall: 16
        case .short, .folded: 18
        }
    }

    var topTrailing: CGFloat {
        switch mode {
        case .wide where isPad, .short where isPad: 18
        case .padWide, .padTall: 28
        case .wide: max(62, insets.right)
        case .shortWide: 18
        case .openWide, .openTall: 24
        case .tall: 16
        case .short: 66
        case .folded: 18
        }
    }

    var top: CGFloat {
        switch mode {
        case .wide, .shortWide: 18
        case .openWide: 22
        case .padWide, .padTall: 26
        case .tall: max(20, insets.top)
        case .short: 18
        case .openTall: 28
        case .folded: 16
        }
    }

    /// The volume or the brightness while it changes: between the buttons at the top, or on the picture's upper edge where
    /// there is no room between them.
    var levelBar: CGRect {
        // Sideways it stands beside three buttons, and a small phone leaves it less.
        let beside = isWide || mode == .padTall ? size.width - 2 * (topLeading + 3 * topButton + 2 * 11 + 12) : size.width - 32
        let width: CGFloat = min(isSmall ? 200 : 236, beside), height: CGFloat = 34
        let y: CGFloat = switch mode {
        case .wide, .shortWide, .openWide, .padWide, .padTall: top + (topButton - height) / 2
        case .folded: top + topButton + 12
        case .tall, .short, .openTall: picture(fills: false).minY + 14
        }
        return CGRect(x: (size.width - width) / 2, y: y, width: width, height: height)
    }

    /// Title, bar, times and buttons. Sideways only its bottom edge counts, the rest grows upwards.
    var controls: CGRect {
        let picture = picture(fills: false)
        switch mode {
        case .wide where isPad: return box(side: 24, top: 0, bottom: max(14, insets.bottom - 5))
        case .padWide: return box(side: 48, top: 0, bottom: max(22, insets.bottom))
        case .padTall: return box(side: 40, top: picture.maxY + 36, bottom: (size.height * 0.1).rounded())
        case .wide: return box(side: max(66, insets.left + 4), top: 0, bottom: max(16, insets.bottom - 5))
        case .shortWide: return box(side: 24, top: 0, bottom: 14)
        case .openWide: return box(side: 38, top: 0, bottom: 14)
        case .tall: return box(side: 22, top: picture.maxY + 16, bottom: (size.height * 0.157).rounded())
        case .short: return box(side: 22, top: picture.maxY + 16, bottom: 20)
        case .openTall: return box(side: 22, top: picture.maxY + 34, bottom: 96)
        case .folded:
            let panel = fold?.panelArea ?? CGRect(x: 0, y: size.height / 2, width: size.width, height: size.height / 2)
            return box(side: 40, top: panel.minY + 16, bottom: 26)
        }
    }

    private func box(side: CGFloat, top: CGFloat, bottom: CGFloat) -> CGRect {
        CGRect(x: side, y: top, width: max(0, size.width - side * 2), height: max(0, size.height - top - bottom))
    }

    var titleSize: CGFloat { mode == .folded ? 25 : mode == .padWide || mode == .padTall ? 27 : mode == .openWide ? 24 : 20 }

    /// The picture in the middle of the thumbnails.
    var thumbnail: CGSize {
        let width: CGFloat = switch mode {
        case .wide: 236
        case .shortWide: 216
        case .openWide: 310
        case .padWide: 340
        case .padTall: 300
        case .tall, .short: 184
        case .openTall, .folded: 252
        }
        return CGSize(width: width, height: (width * 9 / 16).rounded())
    }

    // MARK: - Subtitles

    /// Plain subtitle lines sit this far above the bottom of what they are drawn in, unless they were moved.
    static let subtitleRest: CGFloat = 80
    /// How far they stand above the bottom of the screen while the controls are over the picture.
    static let subtitleClear: CGFloat = 142

    /// What the plain subtitle lines are drawn in. `fraction` is the height someone chose for them, `beside`
    /// what a menu takes from the right.
    func subtitleArea(fills: Bool, controlsShown: Bool, fraction: CGFloat?, beside menu: CGFloat = 0) -> CGRect {
        let picture = picture(fills: fills)
        if isWide {
            let above = fraction.map { $0 * size.height } ?? Self.subtitleRest
            let lift = controlsShown ? max(0, Self.subtitleClear - above) : 0
            return CGRect(x: 0, y: -lift, width: max(0, size.width - menu), height: size.height)
        }
        // Under a small picture the usual distance would be a third of the way up, so the lines sit lower.
        let drop: CGFloat = fraction == nil ? Self.subtitleRest - 12 : 0
        if let fold, !fills {
            // Between the picture and the fold, where nothing of the film is covered.
            return CGRect(x: 0, y: picture.minY, width: size.width,
                          height: fold.videoArea.maxY - picture.minY + (fraction == nil ? Self.subtitleRest - 10 : 0))
        }
        return CGRect(x: 0, y: picture.minY, width: size.width, height: picture.height + drop)
    }

    // MARK: - Menus

    /// Where an open menu may go. It is as tall as what is in it, up to this, and stands on the bottom edge;
    /// `isTall` is a list of episodes or chapters, which takes all of it.
    func menu(isTall: Bool) -> CGRect {
        let picture = picture(fills: false)
        switch mode {
        case .wide, .shortWide:
            let right: CGFloat = mode == .wide ? max(20, insets.right - 42) : 12
            return CGRect(x: size.width - right - 336, y: 12, width: 336, height: size.height - 24)
        case .openWide:
            let top: CGFloat = isTall ? 70 : max(16, size.height - 616)
            return CGRect(x: size.width - 16 - 444, y: top, width: 444, height: size.height - 16 - top)
        case .padWide:
            let top: CGFloat = isTall ? 84 : max(84, size.height - 680)
            return CGRect(x: size.width - 20 - 444, y: top, width: 444, height: size.height - 20 - top)
        case .padTall:
            let width = min(600, size.width - 40), top = isTall ? picture.maxY + 12 : picture.minY + 18
            return CGRect(x: ((size.width - width) / 2).rounded(), y: top, width: width, height: size.height - 20 - top)
        case .folded:
            let top = (fold?.panelArea.minY ?? size.height / 2) + 10
            return CGRect(x: 14, y: top, width: size.width - 28, height: size.height - 14 - top)
        case .tall, .short, .openTall:
            let bottom: CGFloat = mode == .tall ? 12 : 8
            let top = isTall ? picture.maxY + 10 : picture.minY + 18
            return CGRect(x: 8, y: top, width: size.width - 16, height: size.height - bottom - top)
        }
    }

    /// What an open menu takes from the right of the subtitles.
    var menuClearance: CGFloat { isWide ? size.width - menu(isTall: false).minX + 14 : 0 }

    // MARK: - The next episode

    /// The running episode, small, while the next one is announced.
    var nextUpPicture: CGRect {
        let width: CGFloat = switch mode {
        case .wide: 340
        case .shortWide: 270
        case .openWide: 390
        case .padWide: min(480, (size.width * 0.42).rounded())
        case .padTall: 520
        case .tall: 260
        case .short: 250
        case .openTall: 380
        case .folded: 400
        }
        let height = (width * 9 / 16).rounded()
        if let fold {
            return CGRect(x: (size.width - width) / 2, y: max(fold.videoArea.height - height - 120, fold.videoArea.midY - height / 2),
                          width: width, height: height)
        }
        let right: CGFloat = mode == .wide && !isPad ? max(66, insets.right) : mode == .padWide || mode == .padTall ? 48 : mode == .openWide ? 40 : 24
        let top: CGFloat = switch mode {
        case .tall: max(76, insets.top + 14)
        case .short: 66
        case .openTall: 60
        case .padWide: 48
        case .padTall: 110
        default: 30
        }
        return CGRect(x: size.width - right - width, y: top, width: width, height: height)
    }

    /// The words and buttons of the next episode. They stand on its bottom edge.
    var nextUpText: CGRect {
        let picture = nextUpPicture
        switch mode {
        case .folded:
            let top = (fold?.panelArea.minY ?? size.height / 2) + 24
            return CGRect(x: 40, y: top, width: size.width - 80, height: size.height - 26 - top)
        case .tall, .short, .openTall:
            let bottom: CGFloat = mode == .short ? 14 : 44
            return CGRect(x: 22, y: picture.maxY + 12, width: size.width - 44, height: size.height - bottom - picture.maxY - 12)
        case .padTall:
            return CGRect(x: 48, y: picture.maxY + 24, width: min(620, size.width - 96), height: size.height - 90 - picture.maxY - 24)
        case .padWide: return CGRect(x: 48, y: 24, width: min(480, picture.minX - 72), height: size.height - 72)
        case .wide, .shortWide, .openWide:
            let left: CGFloat = mode == .wide && !isPad ? max(70, insets.left + 8) : 34
            return CGRect(x: left, y: 14, width: mode == .openWide ? 410 : 330, height: size.height - 28)
        }
    }
}
