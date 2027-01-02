import Foundation

/// A day as it stands on a calendar: a year, a month and a number, never a moment in time. A release day is
/// the same day everywhere, so nothing here goes through a time zone. Only `today` asks the device for its own.
nonisolated struct CalendarDay: Hashable, Comparable, Sendable {
    /// Days since January 1, 1970.
    let ordinal: Int
    let year: Int
    let month: Int
    let day: Int

    init(ordinal: Int) {
        self.ordinal = ordinal
        // Howard Hinnant's `civil_from_days`, which counts years from March 1, so a leap day comes last.
        let shifted = ordinal + 719_468
        let era = (shifted >= 0 ? shifted : shifted - 146_096) / 146_097
        let dayOfEra = shifted - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1_460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let fromMarch = (5 * dayOfYear + 2) / 153
        day = dayOfYear - (153 * fromMarch + 2) / 5 + 1
        month = fromMarch < 10 ? fromMarch + 3 : fromMarch - 9
        year = yearOfEra + era * 400 + (month <= 2 ? 1 : 0)
    }

    /// Nil for a day that does not exist, such as February 30.
    init?(year: Int, month: Int, day: Int) {
        guard (1...12).contains(month), (1...31).contains(day), (1...9_999).contains(year) else { return nil }
        let shifted = month <= 2 ? year - 1 : year
        let era = shifted / 400
        let yearOfEra = shifted - era * 400
        let dayOfYear = (153 * (month > 2 ? month - 3 : month + 9) + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        self.init(ordinal: era * 146_097 + dayOfEra - 719_468)
        guard self.year == year, self.month == month, self.day == day else { return nil }
    }

    /// `yyyy-MM-dd`. Whatever follows the day is left alone: it must not move it.
    init?(_ text: String) {
        let parts = text.prefix(10).split(separator: "-", omittingEmptySubsequences: false)
        guard parts.map(\.count) == [4, 2, 2], parts.allSatisfy({ $0.utf8.allSatisfy { (48...57).contains($0) } }),
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) else { return nil }
        self.init(year: year, month: month, day: day)
    }

    /// The day it is where the viewer is.
    static func today(_ now: Date = Date(), timeZone: TimeZone = .current) -> CalendarDay {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: now)
        return CalendarDay(year: parts.year ?? 1970, month: parts.month ?? 1, day: parts.day ?? 1) ?? CalendarDay(ordinal: 0)
    }

    /// As the service writes it.
    var text: String { String(format: "%04d-%02d-%02d", year, month, day) }

    /// 0 is Sunday.
    var weekday: Int { ((ordinal + 4) % 7 + 7) % 7 }

    func adding(_ days: Int) -> CalendarDay { CalendarDay(ordinal: ordinal + days) }

    static func < (lhs: CalendarDay, rhs: CalendarDay) -> Bool { lhs.ordinal < rhs.ordinal }

    // MARK: - In words

    /// Written out in the one zone it was made in, whatever the device's is.
    private func words(_ style: (Date.FormatStyle) -> Date.FormatStyle, _ locale: Locale) -> String {
        let utc = TimeZone(identifier: "UTC")!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        return Date(timeIntervalSince1970: TimeInterval(ordinal) * 86_400)
            .formatted(style(Date.FormatStyle(locale: locale, calendar: calendar, timeZone: utc)))
    }

    /// "Thursday, Jan 14"
    func title(_ locale: Locale = .current) -> String { words({ $0.weekday(.wide).month(.abbreviated).day() }, locale) }
    /// "Jan 14"
    func short(_ locale: Locale = .current) -> String { words({ $0.month(.abbreviated).day() }, locale) }
    /// "Sunday"
    func weekdayName(_ locale: Locale = .current) -> String { words({ $0.weekday(.wide) }, locale) }
    /// "Sun"
    func weekdayShort(_ locale: Locale = .current) -> String { words({ $0.weekday(.abbreviated) }, locale) }
    /// "S"
    func weekdayLetter(_ locale: Locale = .current) -> String { words({ $0.weekday(.narrow) }, locale) }
    fileprivate func monthName(_ locale: Locale) -> String { words({ $0.month(.wide) }, locale) }
    /// "Thursday, January 14", as it is read aloud.
    func spoken(_ locale: Locale = .current) -> String { words({ $0.weekday(.wide).month(.wide).day() }, locale) }
}

extension CalendarDay: Codable {
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let day = CalendarDay(try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "not a calendar day")
        }
        self = day
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
}

/// One month of the calendar, in weeks that start on Sunday.
nonisolated struct CalendarMonth: Hashable, Comparable, Sendable {
    /// Months since year 0.
    let index: Int

    init(index: Int) { self.index = index }
    init(_ day: CalendarDay) { index = day.year * 12 + day.month - 1 }

    var year: Int { index / 12 }
    var month: Int { index % 12 + 1 }
    var first: CalendarDay { CalendarDay(year: year, month: month, day: 1)! }
    var last: CalendarDay { adding(1).first.adding(-1) }
    var days: [CalendarDay] { (first.ordinal...last.ordinal).map { CalendarDay(ordinal: $0) } }
    /// How many lines of weeks it takes: four to six.
    var weeks: Int { (first.weekday + last.day + 6) / 7 }

    func adding(_ months: Int) -> CalendarMonth { CalendarMonth(index: index + months) }
    func contains(_ day: CalendarDay) -> Bool { CalendarMonth(day) == self }
    /// Which line a day of this month stands in, from 0.
    func week(of day: CalendarDay) -> Int { (first.weekday + day.day - 1) / 7 }

    /// "January"
    func name(_ locale: Locale = .current) -> String { first.monthName(locale) }

    static func < (lhs: CalendarMonth, rhs: CalendarMonth) -> Bool { lhs.index < rhs.index }
}
