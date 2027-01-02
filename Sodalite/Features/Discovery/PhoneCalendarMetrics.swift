#if os(iOS)
import SwiftUI

/// Where the month and the day stand on each screen, and how large they are.
nonisolated struct PhoneCalendarMetrics: Equatable, Sendable {
    enum Layout: Equatable, Sendable {
        /// The month over the day, on one page that scrolls.
        case stack
        /// One week over the day; the whole month opens in its place.
        case strip
        /// The month over the fold, the day under it.
        case halves
        /// The month on the left page, the day on the right one.
        case book
        /// Side by side.
        case columns
    }

    let layout: Layout
    let top: CGFloat
    let leading: CGFloat
    let trailing: CGFloat
    /// The month's width, and the height of its days alone.
    let width: CGFloat
    let grid: CGFloat
    let gap: CGFloat
    let style: CalendarDayStyle
    let name: CGFloat
    /// The day's first title: the height of its picture, and the size of its name.
    let hero: CGFloat
    let title: CGFloat
    /// The posters of the titles after it.
    let row: CGSize
    /// Where the day begins: from the left beside a month, from the top under one that stands still.
    let day: CGFloat
    /// The month's name stands still and the days go away under it, before they reach the island.
    private(set) var keepsHead = false
    private(set) var arrows = Arrows.name

    /// Where the arrows of the month are. The system's bar takes every touch on the line of its Back button, so
    /// beside that they have to be its own, or stand a line lower.
    enum Arrows: Equatable, Sendable { case name, filters, bar }

    /// `choice` is the line of the Back button and `pushed` where a page under it may begin. `rail` is a folding
    /// phone's side bar, `island` what the camera takes on the left of a phone held sideways.
    /// `hasBackAside` is a phone with the Back button in its side bar, off the month's line.
    init(
        size: CGSize, shape: PhoneMetrics.Shape, choice: CGFloat, pushed: CGFloat, island: CGFloat, rail: CGFloat, bottom: CGFloat,
        isPad: Bool = false, hasBackAside: Bool = false
    ) {
        func days(_ corner: CGFloat, _ number: CGFloat, _ more: CGFloat, title: CGFloat?, isWide: Bool) -> CalendarDayStyle {
            CalendarDayStyle(corner: corner, number: number, more: more, title: title, isWide: isWide)
        }
        /// The month's name and the filters, or both on one line, with the weekdays under them.
        let twoLines: CGFloat = 126, oneLine: CGFloat = 78
        switch shape {
        case .openWide:
            layout = .book
            (top, leading, trailing) = (22, 30, rail + 14)
            width = (size.width / 2).rounded() - leading - 30
            grid = max(260, size.height - top - twoLines - 26)
            (gap, name, style) = (6, 34, days(10, 15, 11, title: nil, isWide: false))
            (hero, title, row) = (size.height, 42, CGSize(width: 38, height: 54))
            day = (size.width / 2).rounded()
        case .openTall:
            layout = .halves
            arrows = .filters
            (top, leading, trailing) = (26, 30, 30)
            width = size.width - 60
            day = (size.height / 2).rounded() + 18
            grid = max(220, size.height / 2 - 14 - top - twoLines)
            (gap, name, style) = (6, 32, days(10, 14, 11, title: 12, isWide: true))
            (hero, title, row) = (max(200, size.height - day - 44 - max(bottom, 16)), 28, CGSize(width: 42, height: 60))
        case .short where size.width > size.height, .padWide where size.width >= 900:
            let isPad = shape == .padWide
            layout = .columns
            // A phone's month stands beside the Back button, so that neither it nor the island is ever over a day.
            let isBeside = !isPad && island > 20
            if isBeside, !hasBackAside { arrows = .filters }
            (top, leading, trailing) = (isBeside ? choice : pushed, isPad ? 40 : isBeside ? max(island, 90) : 20, max(rail, isPad ? 40 : 20))
            let room = size.width - leading - trailing
            width = (room * (isPad ? 0.665 : 0.54)).rounded()
            grid = max(isPad ? 360 : 216, size.height - top - (isPad ? oneLine + 8 : twoLines) - max(bottom, 24))
            (gap, name) = isPad ? (8, 38) : (4, 24)
            style = isPad ? days(12, 17, 14, title: 13, isWide: true) : days(8, 12, 10, title: nil, isWide: true)
            (hero, title, row) = isPad ? (330, 30, CGSize(width: 44, height: 62)) : (170, 22, CGSize(width: 36, height: 52))
            day = leading + width + (isPad ? 36 : 22)
        case .short:
            layout = .strip
            (top, leading, trailing) = (pushed, 20, 20 + rail)
            width = size.width - leading - trailing
            grid = min(372, size.height * 0.55)
            (gap, name, style) = (5, 30, days(10, 15, 11, title: nil, isWide: false))
            (hero, title, row) = (262, 30, CGSize(width: 36, height: 50))
            day = 0
        case .tall:
            layout = .stack
            // The month's name is on the line of the Back button.
            // In a narrow window of the iPad that line has the window's own buttons too.
            (top, leading, trailing) = (isPad ? pushed : choice + 4, 20, 20)
            width = size.width - 40
            grid = min(430, max(300, size.height * 0.383))
            (gap, name, style) = (5, 32, days(9, 14, 11, title: nil, isWide: false))
            (hero, title, row) = (196, 26, CGSize(width: 36, height: 52))
            keepsHead = !isPad
            arrows = isPad ? .name : .bar
            day = 0
        case .padTall, .padWide:
            layout = .stack
            (top, leading, trailing) = (pushed, 40, 40)
            width = size.width - 80
            grid = max(420, size.height * 0.45)
            (gap, name, style) = (8, 38, days(12, 16, 13, title: 13, isWide: true))
            (hero, title, row) = (300, 32, CGSize(width: 44, height: 62))
            day = 0
        }
    }

    /// Whether the filters fit beside the month's name. Held upright, the clock has the end of that line.
    var isOneLine: Bool { width >= 560 && layout != .halves }
    /// The Back button has the beginning of it.
    var nameInset: CGFloat { layout == .halves || keepsHead ? 50 : 0 }
}

extension PhoneCalendarMetrics {
    @MainActor init(_ space: PhonePageSpace) {
        let browse = PhoneBrowseMetrics(space)
        self.init(
            size: space.size, shape: space.metrics.shape, choice: browse.choice, pushed: browse.pushed,
            island: space.insets.leading, rail: space.rail, bottom: space.insets.bottom,
            isPad: UIDevice.current.userInterfaceIdiom == .pad,
            hasBackAside: PhoneMetrics.keepsClockAside(space.insets))
    }
}
#endif
