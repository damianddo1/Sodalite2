import SwiftUI

/// The measurements of the top of a title's page in each of the shapes.
nonisolated struct PhoneHeroMetrics: Equatable, Sendable {
    let isOpen: Bool
    let top: CGFloat
    /// From the top of the screen to the foot of the poster and what is beside it, where they end level.
    let height: CGFloat?
    let poster: CGSize
    /// Where the words beside the poster begin, from the left edge of the screen.
    let words: CGFloat
    /// Between the title, the scores, the buttons and the story.
    let gap: CGFloat
    let logo: CGFloat
    let name: CGFloat
    /// How much of the story shows before it is tapped.
    let story: Int

    init(size: CGSize, margin: CGFloat, title: String, isPad: Bool = PhoneLayout.isPad) {
        let isLong = title.count > 48, shape = PhoneMetrics.shape(of: size, isPad: isPad)
        story = shape == .padWide || shape == .padTall ? 3 : 2
        switch shape {
        case .tall:
            isOpen = false
            top = min(232, (size.height * 0.243).rounded())
            height = nil
            poster = CGSize(width: 150, height: 225)
            words = margin + 150 + 18
            (gap, logo, name) = (15, 30, isLong ? 20 : 25)
        case .short:
            isOpen = false
            top = min(196, (size.height * 0.29).rounded())
            height = nil
            poster = CGSize(width: 104, height: 156)
            words = margin + 104 + 16
            (gap, logo, name) = (12, 30, isLong ? 20 : 25)
        case .openTall:
            isOpen = true
            top = 62
            let foot = min(572, (size.height * 0.6).rounded())
            height = foot
            poster = CGSize(width: 234, height: 351)
            words = margin + 234 + 24
            (gap, logo, name) = (14, 40, isLong ? 27 : 34)
        case .openWide:
            isOpen = true
            top = 28
            let foot = min(577, size.height - 60)
            height = foot
            poster = CGSize(width: ((foot - 28) / 1.5).rounded(), height: foot - 28)
            // Just past the fold, which nothing may stand on.
            words = (size.width / 2).rounded() + 18
            (gap, logo, name) = (14, 36, isLong ? 27 : 30)
        case .padTall, .padWide:
            isOpen = true
            // Below the Back button and the tabs.
            top = 96
            let isWide = shape == .padWide, foot = (size.height * (isWide ? 0.8 : 0.56)).rounded()
            let width = min((foot - top) / 1.5, size.width * 0.36).rounded()
            height = foot
            poster = CGSize(width: width, height: (width * 1.5).rounded())
            // Right after the poster: there is no fold to stay clear of.
            words = margin + width + (isWide ? 40 : 30)
            (gap, logo, name) = (16, isWide ? 48 : 44, isLong ? 30 : 38)
        }
    }
}

/// The measurements of the top of a person's page.
nonisolated struct PhonePersonMetrics: Equatable, Sendable {
    let isOpen: Bool
    let top: CGFloat
    let height: CGFloat?
    let photo: CGSize
    let words: CGFloat
    let name: CGFloat

    init(size: CGSize, margin: CGFloat, isPad: Bool = PhoneLayout.isPad) {
        let shape = PhoneMetrics.shape(of: size, isPad: isPad)
        switch shape {
        case .tall:
            (isOpen, top, height, photo) = (false, 116, nil, CGSize(width: 166, height: 249))
            (words, name) = (margin + 166 + 18, 32)
        case .short:
            (isOpen, top, height, photo) = (false, 92, nil, CGSize(width: 132, height: 198))
            (words, name) = (margin + 132 + 18, 32)
        case .openTall:
            // Clear of the Back button, which the system puts on the left here.
            (isOpen, top, height, photo) = (true, 80, nil, CGSize(width: 252, height: 378))
            (words, name) = (margin + 252 + 28, 40)
        case .openWide:
            let foot = min(517, size.height - 60)
            (isOpen, top, height) = (true, 28, foot)
            photo = CGSize(width: ((foot - 28) / 1.5).rounded(), height: foot - 28)
            (words, name) = ((size.width / 2).rounded() + 18, 40)
        case .padTall, .padWide:
            let isWide = shape == .padWide, foot = (size.height * (isWide ? 0.72 : 0.46)).rounded()
            let width = min((foot - 96) / 1.5, size.width * 0.34).rounded()
            (isOpen, top, height) = (true, 96, isWide ? foot : nil)
            photo = CGSize(width: width, height: (width * 1.5).rounded())
            (words, name) = (margin + width + (isWide ? 40 : 30), 44)
        }
    }
}

/// How the sheet stands on each shape of screen.
nonisolated struct PhoneSheetMetrics: Equatable, Sendable {
    let edges: EdgeInsets
    let button: CGFloat

    init(size: CGSize, isPad: Bool = PhoneLayout.isPad) {
        switch PhoneMetrics.shape(of: size, isPad: isPad) {
        case .tall: (edges, button) = (EdgeInsets(top: 60, leading: 8, bottom: 8, trailing: 8), 50)
        case .short: (edges, button) = (EdgeInsets(top: 16, leading: 8, bottom: 8, trailing: 8), 41)
        case .openTall: (edges, button) = (EdgeInsets(top: 60, leading: 85, bottom: 24, trailing: 85), 50)
        // The right half, past the fold.
        case .openWide:
            (edges, button) = (
                EdgeInsets(top: 20, leading: (size.width / 2).rounded() + 16, bottom: 14, trailing: 14), 50)
        case .padTall, .padWide:
            let side = max(40, (size.width - 560) / 2).rounded()
            (edges, button) = (EdgeInsets(top: 60, leading: side, bottom: 30, trailing: side), 50)
        }
    }
}

/// Which part of a page to hold on to when the phone is opened, closed or turned.
nonisolated enum PhonePageAnchor {
    /// The last section that begins above the top of the screen, or a little below it. While the title is
    /// still in view, the first section under it.
    static func section(at offset: CGFloat, in sections: [String: CGFloat], reach: CGFloat = 60) -> (id: String, distance: CGFloat)? {
        guard offset > 40 else { return nil }
        let above = sections.filter { $0.value <= offset + reach }.max { $0.value < $1.value }
        return (above ?? sections.min { $0.value < $1.value }).map { ($0.key, offset - $0.value) }
    }

    /// Where that part is now. A part whose title was in view comes back below the bar, whose Back button
    /// is over the titles in some shapes.
    static func offset(
        of resting: (id: String, distance: CGFloat), in sections: [String: CGFloat], bar: CGFloat = 0
    ) -> CGFloat? {
        let distance = resting.distance < 30 ? min(resting.distance, -bar) : resting.distance
        return sections[resting.id].map { max(0, $0 + distance) }
    }
}
