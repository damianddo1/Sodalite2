import Foundation
import Testing
@testable import Sodalite

/// Everything here is invented. None of it is in the app.
nonisolated private enum Made {
    static func entry(
        _ id: String, _ title: String = "Title", type: String = "series", kind: String = "episode",
        event: String = "episode", size: String = "medium", state: String = "available", season: String = "null",
        episode: String = "null", name: String = "null", count: String = "null", tmdb: Int = 7
    ) -> String {
        """
        {"id":"\(id)","kind":"\(kind)","event":"\(event)","size":"\(size)","state":"\(state)","season":\(season),
         "episode":\(episode),"episodeTitle":\(name),"episodeCount":\(count),
         "item":{"key":"\(id)","type":"\(type)","title":"\(title)","owned":false,"tmdbId":\(tmdb),"status":"available",
                 "genres":[],"images":{"source":"tmdb","poster":"/p.jpg","backdrop":"/b.jpg"}}}
        """
    }

    static func day(_ date: String, _ entries: String...) -> String {
        #"{"date":"\#(date)","entries":[\#(entries.joined(separator: ","))]}"#
    }

    static func calendar(next: String = "null", _ days: String...) throws -> ReleaseCalendar {
        try JSONDecoder().decode(
            ReleaseCalendar.self, from: Data(#"{"next":\#(next),"days":[\#(days.joined(separator: ","))]}"#.utf8))
    }

    static func release(_ text: String) throws -> Release {
        try JSONDecoder().decode(Release.self, from: Data(text.utf8))
    }

    static func day(_ text: String) -> CalendarDay { CalendarDay(text)! }
}

@Suite(.serialized)
struct CalendarDayTests {
    @Test("a release day is the same day in Chicago, London and Tokyo",
          arguments: ["America/Chicago", "Europe/London", "Asia/Tokyo"])
    func zones(_ name: String) throws {
        let own = NSTimeZone.default
        NSTimeZone.default = try #require(TimeZone(identifier: name))
        defer { NSTimeZone.default = own }
        let english = Locale(identifier: "en_US")
        // New Year, both changes of the clock and a leap day.
        let days = [
            ("2027-01-01", "Friday, Jan 1"), ("2027-01-31", "Sunday, Jan 31"), ("2027-03-14", "Sunday, Mar 14"),
            ("2027-03-28", "Sunday, Mar 28"), ("2027-11-07", "Sunday, Nov 7"), ("2028-02-29", "Tuesday, Feb 29"),
        ]
        for (text, title) in days {
            let calendar = try Made.calendar(
                next: #"{"date":"\#(text)","title":"T"}"#, Made.day(text, Made.entry("a")))
            let day = try #require(calendar.days.keys.first)
            #expect(day.text == text)
            #expect(day.title(english) == title)
            #expect(calendar.next?.date == day)
            #expect(CalendarMonth(day).days.contains(day))
        }
    }

    @Test("today is the day it is where the viewer is")
    func today() throws {
        // January 15, 2027, 03:30 in London.
        let now = Date(timeIntervalSince1970: 1_799_983_800)
        let expected = ["America/Chicago": "2027-01-14", "Europe/London": "2027-01-15", "Asia/Tokyo": "2027-01-15"]
        for (name, day) in expected {
            #expect(CalendarDay.today(now, timeZone: try #require(TimeZone(identifier: name))).text == day)
        }
    }

    @Test("days that do not exist are refused, and every one that does comes back as it was")
    func days() {
        for text in ["2027-02-29", "2027-13-01", "2027-00-10", "2027-1-01", "soon", "", "-027-01-01"] {
            #expect(CalendarDay(text) == nil)
        }
        #expect(CalendarDay("2027-01-14T23:30:00-06:00")?.text == "2027-01-14")
        var day = Made.day("2023-12-25")
        for _ in 0..<1_600 {
            #expect(CalendarDay(day.text) == day)
            #expect(day.adding(1).weekday == (day.weekday + 1) % 7)
            day = day.adding(1)
        }
    }

    @Test("weeks start on Sunday, and a month takes four to six of them")
    func weeks() {
        #expect(Made.day("2027-01-03").weekday == 0)
        let weeks = ["2027-01-01": 6, "2027-02-01": 5, "2026-02-01": 4, "2027-05-01": 6, "2027-08-01": 5]
        for (day, count) in weeks { #expect(CalendarMonth(Made.day(day)).weeks == count) }
        let january = CalendarMonth(Made.day("2027-01-20"))
        #expect(january.week(of: Made.day("2027-01-02")) == 0 && january.week(of: Made.day("2027-01-03")) == 1)
        #expect(january.week(of: Made.day("2027-01-31")) == 5)
        #expect(january.adding(-1).first.text == "2026-12-01" && january.adding(12).last.text == "2028-01-31")
        // The most the service is ever asked for at once.
        for index in 0..<48 {
            let month = january.adding(index)
            #expect(month.adding(1).last.ordinal - month.first.ordinal + 1 <= 62)
        }
    }
}

@MainActor
struct ReleaseCalendarModelTests {
    @Test("a bad entry or day is skipped, unknown words are fine, and the order stays")
    func lenient() throws {
        let calendar = try Made.calendar(
            next: #"{"date":"soon","title":"T"}"#,
            Made.day("2027-01-14", Made.entry("z"), "7", #"{"id":"x"}"#, Made.entry("a"),
                     Made.entry("n", kind: "special", event: "reunion", size: "huge", state: "lost", season: #""two""#)),
            Made.day("2027-02-30", Made.entry("b")), "null", #"{"date":"2027-01-15","entries":[]}"#)
        #expect(calendar.next == nil)
        #expect(calendar.days.count == 1)
        let entries = try #require(calendar.days[Made.day("2027-01-14")])
        #expect(entries.map(\.id) == ["z", "a", "n"])
        let odd = entries[2]
        #expect(odd.kind == nil && odd.event == nil && odd.state == nil && odd.size == .small && odd.season == nil)
    }

    @Test("an answer without days is not a calendar")
    func stranger() {
        #expect(throws: (any Error).self) {
            try JSONDecoder().decode(ReleaseCalendar.self, from: Data(#"{"hello":1}"#.utf8))
        }
    }

    @Test("the line under a title")
    func lines() throws {
        let lines: [(String, String?)] = [
            (Made.entry("1", type: "movie", kind: "movie", event: "digital"), "Digital"),
            (Made.entry("2", season: "1", episode: "3", name: #""The Midnight Duel""#), "S1, E3 · The Midnight Duel"),
            (Made.entry("3", season: "1", episode: "3", name: #""Episode 3""#), "S1, E3"),
            (Made.entry("4", kind: "episodes", event: "seasonPremiere", season: "1", count: "2"), "Season Premiere · 2 Episodes"),
            (Made.entry("5", kind: "season", event: "newSeason", season: "2", count: "6"), "New Season · 6 Episodes"),
            (Made.entry("6", event: "seasonFinale", season: "2", episode: "8"), "S2, E8 · Season Finale"),
            (Made.entry("7", kind: "episodes", season: "2", count: "3"), "3 Episodes"),
            (Made.entry("8", event: "seriesPremiere", season: "1", episode: "1", name: #""Pilot""#), "Series Premiere · Pilot"),
            (Made.entry("9"), "New Episode"),
            (Made.entry("10", type: "movie", kind: "movie", event: "party"), nil),
        ]
        for (text, line) in lines { #expect(try Made.release(text).line == line) }
    }

    @Test("the label follows the entry's own state, and a request at once")
    func standing() throws {
        let asked = RequestStore()
        let open = try Made.release(Made.entry("a", state: "available"))
        let waiting = try Made.release(Made.entry("b", state: "requested", tmdb: 8))
        let ready = try Made.release(Made.entry("c", state: "ready"))
        #expect(open.standing(asked) == .available && waiting.standing(asked) == .requested)
        #expect(!open.fits(.requested, asked) && waiting.fits(.requested, asked))
        let key = try #require(open.request?.key)
        asked.requested(key, status: .pending)
        #expect(open.standing(asked) == .requested && open.fits(.requested, asked))
        // The show is partly there, which is not the episode that was asked for.
        asked.confirmed(key, status: .partiallyAvailable)
        #expect(open.standing(asked) == .requested)
        asked.removed(try #require(waiting.request?.key))
        #expect(waiting.standing(asked) == .available)
        #expect(ready.standing(asked) == .ready)
    }

    @Test("a show in the library does not make its new episode one")
    func newEpisode() throws {
        let owned = #""owned":true,"jellyfinId":"abc","status":"owned","#
        for (state, standing) in [("requested", Release.State.requested), ("available", .available)] {
            let text = Made.entry("e", state: state, season: "3", episode: "2").replacing(#""owned":false,"#, with: owned)
            let release = try Made.release(text.replacing(#","status":"available""#, with: ""))
            #expect(release.item.isInLibrary)
            #expect(release.standing(RequestStore()) == standing)
        }
    }
}

@MainActor
struct ReleaseCalendarStoreTests {
    private let anna = CacheIdentity(serverID: "s", userID: "anna")
    private final class Service {
        var days: [String] = []
        var next = "null"
        var error: (any Error)?
        var asked: [String] = []
        var beforeAnswer: (@MainActor () -> Void)?
    }
    private let service = Service()
    private final class Clock { var now = Date(timeIntervalSince1970: 1_799_928_000) }
    private let clock = Clock()

    /// It is noon on January 14, 2027.
    private func make() -> ReleaseCalendarStore {
        let store = ReleaseCalendarStore(
            asked: RequestStore(), now: { [clock] in clock.now }, zone: { TimeZone(identifier: "UTC")! }
        ) { [service] from, to, _, _ in
            service.asked.append("\(from.text) \(to.text)")
            await Task.yield()
            service.beforeAnswer?()
            if let error = service.error { throw error }
            return try JSONDecoder().decode(ReleaseCalendar.self, from: Data(
                #"{"next":\#(service.next),"days":[\#(service.days.joined(separator: ","))]}"#.utf8))
        }
        store.activate(anna)
        return store
    }

    private func settled(_ store: ReleaseCalendarStore, _ isDone: () -> Bool) async {
        for _ in 0..<500 where !isDone() { try? await Task.sleep(for: .milliseconds(2)) }
    }

    @Test("the tile asks for two months, and is there only while the calendar is")
    func tile() async {
        let store = make()
        #expect(!store.isOffered)
        service.error = APIError.httpError(statusCode: 404, data: nil)
        await store.prepare()
        #expect(!store.isOffered)
        service.error = nil
        service.next = #"{"date":"2027-01-17","title":"Harbor"}"#
        service.days = [
            Made.day("2027-01-10", Made.entry("old")), Made.day("2027-01-15", Made.entry("a"), Made.entry("b")),
            Made.day("2027-01-17", Made.entry("c", "Harbor")), Made.day("2027-01-18", Made.entry("d")),
        ]
        await store.prepare()
        #expect(store.isOffered)
        #expect(service.asked.last == "2027-01-01 2027-02-28")
        #expect(store.coming(2).map(\.day.day) == [15, 17] && store.coming(9).count == 3)
        #expect(store.tileLine(Locale(identifier: "en_US")) == "Harbor on Sunday")
        let asked = service.asked.count
        await store.prepare()
        #expect(service.asked.count == asked)
        clock.now += 3600
        service.error = URLError(.timedOut)
        await store.prepare()
        #expect(!store.isOffered)
    }

    @Test("opens on today, or on the next day with a release")
    func opening() async {
        service.days = [Made.day("2027-01-10", Made.entry("a")), Made.day("2027-01-19", Made.entry("b"))]
        let store = make()
        await store.prepare()
        store.open()
        #expect(store.selected.text == "2027-01-19")
        service.days = [Made.day("2027-01-14", Made.entry("a")), Made.day("2027-01-19", Made.entry("b"))]
        await store.prepare(isAsked: true)
        store.open()
        #expect(store.selected == store.today && store.today.text == "2027-01-14")
        // Nothing left this month.
        service.days = [Made.day("2027-02-03", Made.entry("b"))]
        await store.prepare(isAsked: true)
        store.open()
        #expect(store.selected.text == "2027-02-03" && store.month.month == 2)
    }

    @Test("the filter changes what each day holds, and keeps the month and the day")
    func filters() async {
        let day = Made.day("2027-01-14")
        service.days = [Made.day(
            "2027-01-14", Made.entry("m", type: "movie", kind: "movie", event: "digital", tmdb: 1),
            Made.entry("s", state: "requested", tmdb: 2), Made.entry("t", state: "ready", tmdb: 3))]
        let store = make()
        await store.prepare()
        store.open()
        let expected: [ReleaseFilter: [String]] = [
            .all: ["m", "s", "t"], .movies: ["m"], .shows: ["s", "t"], .requested: ["s"],
        ]
        for filter in ReleaseFilter.allCases {
            store.show(filter)
            #expect(store.releases(on: day).map(\.id) == expected[filter])
            #expect(store.selected == day && store.month == CalendarMonth(day))
        }
    }

    @Test("the service's order is the order: a small movie stays before a big premiere, in every filter")
    func order() async {
        let day = Made.day("2027-01-14")
        service.days = [Made.day(
            "2027-01-14", Made.entry("z", type: "movie", kind: "movie", event: "digital", size: "small", tmdb: 1),
            Made.entry("y", type: "movie", kind: "movie", event: "digital", size: "big", state: "requested", tmdb: 2),
            Made.entry("x", event: "seasonPremiere", size: "small", state: "requested", season: "2", episode: "1", tmdb: 3),
            Made.entry("a", kind: "season", event: "newSeason", size: "big", state: "ready", season: "4", count: "10", tmdb: 4))]
        let store = make()
        await store.prepare()
        store.open()
        let expected: [ReleaseFilter: [String]] = [
            .all: ["z", "y", "x", "a"], .movies: ["z", "y"], .shows: ["x", "a"], .requested: ["y", "x"],
        ]
        for filter in ReleaseFilter.allCases {
            store.show(filter)
            // The first of these is the day's artwork on every page.
            #expect(store.releases(on: day).map(\.id) == expected[filter])
        }
        // The card on Discover takes no notice of a filter.
        #expect(store.coming(4).first?.releases.map(\.id) == ["z", "y", "x", "a"])
    }

    @Test("a month with almost nothing in it is a month like any other")
    func quiet() async {
        service.days = [Made.day("2027-02-27", Made.entry("only", size: "small"))]
        let store = make()
        await store.prepare()
        store.open()
        await settled(store) { store.selected == Made.day("2027-02-27") }
        #expect(store.isOffered && store.isLoaded && !store.isInTrouble)
        #expect(store.releases(on: store.selected).map(\.id) == ["only"])
        #expect(await store.turnDay(1) == false)
        #expect(store.selected == Made.day("2027-02-27"))
    }

    @Test("a failure after opening keeps the months that are there, and Try Again helps")
    func failing() async {
        service.days = [Made.day("2027-01-14", Made.entry("a")), Made.day("2027-03-05", Made.entry("m"))]
        let store = make()
        await store.prepare()
        store.open()
        await settled(store) { service.asked.count == 2 }
        service.error = APIError.httpError(statusCode: 503, data: nil)
        store.turnMonth(1)
        store.turnMonth(1)
        await settled(store) { store.isInTrouble }
        #expect(store.isInTrouble && !store.isLoaded)
        store.select(store.today)
        #expect(!store.isInTrouble && store.releases(on: store.today).map(\.id) == ["a"])
        store.turnMonth(2)
        await settled(store) { store.isInTrouble }
        service.error = nil
        await store.retry()
        #expect(!store.isInTrouble && store.isLoaded && store.selected.text == "2027-03-05")
    }

    @Test("turning goes to the next day with releases, across months and by the filter")
    func turning() async {
        service.days = [
            Made.day("2027-01-14", Made.entry("a")), Made.day("2027-01-20", Made.entry("b")),
            Made.day("2027-04-02", Made.entry("c", type: "movie", kind: "movie")),
        ]
        let store = make()
        await store.prepare()
        store.open()
        #expect(await store.turnDay(1))
        #expect(store.selected.text == "2027-01-20")
        #expect(await store.turnDay(-1))
        store.show(.movies)
        #expect(await store.turnDay(1))
        #expect(store.selected.text == "2027-04-02" && store.month.month == 4)
        #expect(await store.turnDay(1) == false)
        #expect(store.selected.text == "2027-04-02")
    }

    @Test("an empty day names the next release")
    func empty() async {
        service.next = #"{"date":"2027-04-09","title":"Far"}"#
        service.days = [Made.day("2027-01-20", Made.entry("b", "Near"))]
        let store = make()
        await store.prepare()
        #expect(store.nextUp(after: Made.day("2027-01-16"))?.title == "Near")
        #expect(store.nextUp(after: Made.day("2027-01-20"))?.title == "Far")
        store.show(.movies)
        #expect(store.nextUp(after: Made.day("2027-01-16")) == nil)
    }

    @Test("an answer for somebody who has left is dropped")
    func leaving() async {
        service.days = [Made.day("2027-01-14", Made.entry("a"))]
        let store = make()
        service.beforeAnswer = { store.activate(CacheIdentity(serverID: "s", userID: "ben")) }
        await store.prepare()
        #expect(!store.isOffered && !store.isLoaded && store.releases(on: store.today).isEmpty)
    }
}
