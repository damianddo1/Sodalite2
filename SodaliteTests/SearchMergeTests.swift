import Foundation
import Testing
@testable import Sodalite

/// One search over Jellyfin, the discovery service and Seerr: what is merged, in which order, and
/// what an answer that comes late may still change.
@MainActor
struct SearchMergeTests {
    private func film(_ id: String, _ name: String, year: Int? = nil, tmdb: Int? = nil) throws -> JellyfinItem {
        var facts = #""Id":"\#(id)","Name":"\#(name)","Type":"Movie""#
        if let year { facts += ",\"ProductionYear\":\(year)" }
        if let tmdb { facts += #","ProviderIds":{"Tmdb":"\#(tmdb)"}"# }
        return try JSONDecoder().decode(JellyfinItem.self, from: Data("{\(facts)}".utf8))
    }

    private func entry(_ key: String, tmdb: Int? = nil) throws -> DiscoveryEntry {
        let number = tmdb.map { ",\"tmdbId\":\($0)" } ?? ""
        let item = try JSONDecoder().decode(DiscoveryItem.self, from: Data(
            #"{"key":"\#(key)","type":"movie","title":"\#(key)","owned":false,"status":"available"\#(number)}"#.utf8))
        return DiscoveryEntry(item, serverID: "s1")
    }

    private func media(_ id: Int, type: String = "movie") throws -> SeerrMedia {
        try JSONDecoder().decode(SeerrMedia.self, from: Data(
            #"{"id":\#(id),"mediaType":"\#(type)","title":"Seerr \#(id)"}"#.utf8))
    }

    @Test("a title is listed once, whichever way both sources know it")
    func doubles() throws {
        let merged = SearchMerge.library(
            jellyfin: [try film("a", "Heat", year: 1995, tmdb: 949), try film("b", "Heist", year: 2001)],
            service: [try film("a", "Heat"), try film("x", "Heat (Cut)", tmdb: 949),
                      try film("y", "HEIST", year: 2001), try film("c", "Heath")],
            query: "hea")
        #expect(merged.map(\.id) == ["a", "c", "b"])
    }

    @Test("the title that was typed comes first, with accents, case and signs left aside", arguments: [
        ("amelie", "Amélie"), ("wall e", "WALL·E"), ("SPIDER-MAN", "Spider-Man"),
        ("spiderman", "Spider-Man"), ("walle", "WALL·E"),
    ])
    func exactFirst(query: String, title: String) throws {
        let merged = SearchMerge.library(
            jellyfin: [try film("1", "A Film With \(title)"), try film("2", "\(title) Returns")],
            service: [try film("3", title)], query: query)
        #expect(merged.map(\.id) == ["3", "2", "1"])
    }

    @Test("a person known to Jellyfin and Seerr is one card with both numbers")
    func people() throws {
        let known = try JSONDecoder().decode(
            JellyfinItem.self, from: Data(#"{"Id":"p1","Name":"Zoë Example","Type":"Person"}"#.utf8))
        let people = SearchMerge.people(library: [known], catalog: [
            SeerrPersonSearchResult(id: 7, name: "Zoe Example", profilePath: "/z.jpg"),
            SeerrPersonSearchResult(id: 8, name: "Zoe Other"),
        ])
        #expect(people.map(\.id) == ["p1", "tmdb-8"])
        #expect(people.first?.tmdbID == 7 && people.first?.profilePath == "/z.jpg")
    }

    @Test("what the library has is not outside it, and Seerr's copy stands in for the service's")
    func outside() throws {
        let titles = SearchMerge.outside(
            service: [try entry("owned", tmdb: 1), try entry("both", tmdb: 2), try entry("alone")],
            catalog: [try media(1), try media(3), try media(2)],
            library: [try film("a", "Owned", tmdb: 1)])
        #expect(titles.map(\.id) == ["catalog-\(try media(2).stableKey)", "alone", "catalog-\(try media(3).stableKey)"])
    }

    @Test("a late answer only adds behind what is being looked at")
    func late() throws {
        let shown = SearchResults(library: [try film("a", "A"), try film("b", "B")], about: [try entry("x")])
        let newer = SearchResults(
            library: [try film("c", "C"), try film("b", "B"), try film("a", "A")],
            people: [SearchPerson(name: "P")], about: [try entry("y"), try entry("x")],
            outside: [.discovery(try entry("z"))])

        #expect(shown.settled(with: newer, focused: nil) == newer)
        let inAbout = shown.settled(with: newer, focused: .about)
        #expect(inAbout.library.map(\.id) == ["a", "b", "c"])
        #expect(inAbout.people.isEmpty)
        #expect(inAbout.about.map(\.id) == ["x", "y"])
        #expect(inAbout.outside.count == 1)
        // Below the group with focus everything may come and go.
        #expect(shown.settled(with: newer, focused: .library).people.count == 1)
    }

    @Test("an older search that answers last changes nothing")
    func outdated() async throws {
        let items = CombinedSearchTests.FakeItems()
        let vm = SearchViewModel(itemService: items, seerrSearchService: nil, userID: "u")
        var asked: [String] = []
        let old = try film("old", "Old"), new = try film("new", "New")
        vm.discovery = .init(serverID: "s1", search: { text in
            asked.append(text)
            // The first one ignores being called off and answers long after the second.
            if text == "first" { await Task { try? await Task.sleep(for: .milliseconds(900)) }.value }
            let id = text == "first" ? "old" : "new"
            return try? JSONDecoder().decode(DiscoverySearch.self, from: Data(
                #"{"titles":[{"key":"\#(id)","type":"movie","title":"\#(id)","owned":true,"jellyfinId":"\#(id)"}]}"#.utf8))
        }, copies: { ids in ids == ["old"] ? [old] : [new] })
        vm.query = "first"
        vm.scheduleSearch()
        try await Task.sleep(for: .milliseconds(500))
        vm.query = "second"
        vm.scheduleSearch()
        try await Task.sleep(for: .milliseconds(1500))
        #expect(asked == ["first", "second"])
        #expect(vm.results.library.map(\.name) == ["New"])
        #expect(!vm.isSearching)
    }

    @Test("typing on sends only the last word")
    func pause() async throws {
        let vm = SearchViewModel(
            itemService: CombinedSearchTests.FakeItems(), seerrSearchService: nil, userID: "u")
        var asked: [String] = []
        vm.discovery = .init(serverID: "s1", search: { asked.append($0); return nil }, copies: { _ in nil })
        for text in ["he", "hea", "heat"] {
            vm.query = text
            vm.scheduleSearch()
            try await Task.sleep(for: .milliseconds(60))
        }
        try await Task.sleep(for: .milliseconds(700))
        #expect(asked == ["heat"])
    }

    @Test("the service still answers when Jellyfin does not")
    func withoutJellyfin() async throws {
        let items = CombinedSearchTests.FakeItems()
        items.fail = true
        let vm = SearchViewModel(itemService: items, seerrSearchService: nil, userID: "u")
        vm.discovery = .init(serverID: "s1", search: { _ in
            try? JSONDecoder().decode(DiscoverySearch.self, from: Data(
                #"{"about":[{"key":"k","type":"movie","title":"T","owned":true,"jellyfinId":"abc"}]}"#.utf8))
        }, copies: { _ in nil })
        vm.query = "space"
        vm.scheduleSearch()
        try await Task.sleep(for: .milliseconds(900))
        #expect(vm.results.about.map(\.id) == ["k"] && vm.errorMessage == nil)
    }

    @Test("recent searches belong to one person, newest first, without doubles")
    func recent() throws {
        let defaults = try #require(UserDefaults(suiteName: "recent-\(UUID().uuidString)"))
        let anna = ProfileKey(serverID: "s1", userID: "anna"), ben = ProfileKey(serverID: "s1", userID: "ben")
        let recent = RecentSearches(profile: anna, defaults: defaults)
        for text in ["Heat", " ", "Amélie", "heat "] { recent.add(text) }
        #expect(recent.terms == ["heat", "Amélie"])
        #expect(RecentSearches(profile: anna, defaults: defaults).terms == ["heat", "Amélie"])
        #expect(RecentSearches(profile: ben, defaults: defaults).terms.isEmpty)
        (0..<20).forEach { recent.add("film \($0)") }
        #expect(recent.terms.count == RecentSearches.most)
        RecentSearches.forget(anna, defaults: defaults)
        #expect(RecentSearches(profile: anna, defaults: defaults).terms.isEmpty)
        recent.add("x")
        RecentSearches.forgetServer("s1", defaults: defaults)
        #expect(RecentSearches(profile: anna, defaults: defaults).terms.isEmpty)
    }

    @Test("what was searched for is in no log line", arguments: [
        "http://h/Items?SearchTerm=secret%20film&Limit=5", "http://h/v1/search?q=secret%20film",
        "http://h/api/v1/search?query=secret%20film&page=1",
    ])
    func logs(address: String) throws {
        let url = try #require(URL(string: address))
        let lines = [
            HTTPDiagnostics.status(method: "GET", url: url, statusCode: 500, body: nil),
            HTTPDiagnostics.transport(method: "GET", url: url, error: URLError(.timedOut)),
            HTTPDiagnostics.decode(method: "GET", url: url, type: Int.self, error: URLError(.badURL)),
        ]
        #expect(lines.allSatisfy { !$0.contains("secret") && $0.contains("http://h/") })
        #expect(!address.contains("Limit") || lines[0].contains("Limit=5"))
    }
}
