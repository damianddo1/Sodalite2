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

    /// `pushed` is where a page under the Back button may begin, `rail` a folding phone's side bar.
    init(size: CGSize, shape: PhoneMetrics.Shape, pushed: CGFloat, rail: CGFloat, bottom: CGFloat) {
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
            (top, leading, trailing) = (26, 30, 30)
            width = size.width - 60
            day = (size.height / 2).rounded() + 18
            grid = max(220, size.height / 2 - 14 - top - twoLines)
            (gap, name, style) = (6, 32, days(10, 14, 11, title: 12, isWide: true))
            (hero, title, row) = (max(200, size.height - day - 44 - max(bottom, 16)), 28, CGSize(width: 42, height: 60))
        case .short where size.width > size.height, .padWide where size.width >= 900:
            let isPad = shape == .padWide
            layout = .columns
            (top, leading, trailing) = (pushed, isPad ? 40 : 20 + 0, max(rail, isPad ? 40 : 20))
            let room = size.width - leading - trailing
            width = (room * (isPad ? 0.665 : 0.54)).rounded()
            grid = max(isPad ? 360 : 190, size.height - top - (isPad ? oneLine + 8 : twoLines) - max(bottom, 24))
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
            (top, leading, trailing) = (pushed, 20, 20)
            width = size.width - 40
            grid = min(430, max(300, size.height * 0.383))
            (gap, name, style) = (5, 32, days(9, 14, 11, title: nil, isWide: false))
            (hero, title, row) = (196, 26, CGSize(width: 36, height: 52))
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
    var nameInset: CGFloat { layout == .halves ? 50 : 0 }
}

extension PhoneCalendarMetrics {
    @MainActor init(_ space: PhonePageSpace) {
        self.init(
            size: space.size, shape: space.metrics.shape, pushed: PhoneBrowseMetrics(space).pushed, rail: space.rail,
            bottom: space.insets.bottom)
    }
}
#endif
