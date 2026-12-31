import Foundation
import Testing
@testable import Sodalite

/// The cards for episodes that are not out yet, at the end of a season.
@Suite("Upcoming episodes")
struct UpcomingEpisodesTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        return calendar
    }()
    private let us = Locale(identifier: "en_US")
    /// New Year's Eve, late in the evening, when it is already tomorrow in UTC.
    private var now: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 22))! }

    private func here(_ number: Int, _ day: String = "2026-12-01", virtual: Bool = false) throws -> JellyfinItem {
        try JSONDecoder().decode(JellyfinItem.self, from: Data("""
        {"Id":"e\(number)","Name":"E","Type":"Episode","IndexNumber":\(number),"PremiereDate":"\(day)T00:00:00Z",
         "LocationType":"\(virtual ? "Virtual" : "FileSystem")"}
        """.utf8))
    }

    private func scheduled(_ number: Int, _ day: String?) throws -> SeerrEpisode {
        try JSONDecoder().decode(SeerrEpisode.self, from: Data(
            #"{"id":\#(number),"episodeNumber":\#(number),"airDate":\#(day.map { "\"\($0)\"" } ?? "null")}"#.utf8))
    }

    private func list(_ library: [JellyfinItem], _ schedule: [SeerrEpisode] = []) -> [UpcomingEpisode] {
        UpcomingEpisode.list(library: library, schedule: schedule, now: now, calendar: calendar)
    }

    @Test("Seerr's schedule fills in what comes after the library's episodes")
    func fromSeerr() throws {
        let found = list([try here(1), try here(2)], [
            try scheduled(1, "2026-12-17"), try scheduled(2, "2026-12-24"), try scheduled(4, "2027-01-10"),
            try scheduled(3, "2027-01-03"), try scheduled(5, nil),
        ])
        #expect(found.map(\.number) == [3, 4] && found.map(\.days) == [3, 10])
    }

    @Test("Jellyfin's own announcement comes first, and each episode once")
    func fromJellyfin() throws {
        let found = list([try here(1), try here(2, "2027-01-02", virtual: true)],
                         [try scheduled(2, "2027-01-05"), try scheduled(3, "2027-01-09")])
        #expect(found.map(\.number) == [2, 3] && found.first?.days == 2)
    }

    @Test("what is already here, already out or older than the newest file gets no card")
    func leftOut() throws {
        #expect(list([try here(3, "2027-01-03")], [try scheduled(2, "2027-01-01"), try scheduled(3, "2027-01-03")]).isEmpty)
        #expect(list([try here(1)], [try scheduled(2, "2026-12-30")]).isEmpty)
        #expect(list([try here(1), try here(2, "2026-12-30", virtual: true)]).isEmpty)
    }

    @Test("the words: the day, the days left, and neither on the day itself")
    func words() throws {
        let found = list([], [try scheduled(1, "2026-12-31"), try scheduled(2, "2027-01-01"), try scheduled(3, "2027-01-03")])
        #expect(found.map { $0.coming(calendar: calendar, locale: us) } == ["Coming Today", "Coming Jan 1", "Coming Jan 3"])
        #expect(found.map { $0.remaining(calendar: calendar, locale: us) } == [nil, "1 day", "3 days"])
        #expect(found.last?.date(calendar: calendar, locale: us) == "Jan 3, 2027")
    }
}
