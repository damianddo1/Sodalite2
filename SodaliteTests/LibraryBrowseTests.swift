import Foundation
import Testing
@testable import Sodalite

/// The library grid's filter bar: type, decade and length on top of the older filters, what is
/// remembered, and which letters of the strip lead somewhere.
@MainActor
struct LibraryBrowseTests {
    private func value(_ name: String, in query: ItemQuery) -> String? {
        query.toQueryItems().first { $0.name == name }?.value
    }

    private let library = ItemQuery(includeItemTypes: [.movie, .series], fields: "")

    private static func film(_ name: String, minutes: Int64?) throws -> JellyfinItem {
        let ticks = minutes.map { ",\"RunTimeTicks\":\($0 * 600_000_000)" } ?? ""
        return try JSONDecoder().decode(
            JellyfinItem.self, from: Data(#"{"Id":"\#(name)","Name":"\#(name)","Type":"Movie"\#(ticks)}"#.utf8))
    }

    @Test("type, decade and genre go out together")
    func combination() throws {
        var selection = LibraryFilterSelection()
        selection.choose(.movies)
        selection.years = LibraryFilterSelection.years(ofDecade: 1990)
        selection.genres = ["Horror"]
        let query = try #require(selection.applied(to: library, facets: nil))
        #expect(value("IncludeItemTypes", in: query) == "Movie")
        #expect(value("Years", in: query)?.split(separator: ",").count == 10)
        #expect(value("Genres", in: query) == "Horror")
    }

    @Test("a length narrows a mixed grid to films, and goes when shows are picked")
    func lengthIsForFilms() throws {
        var selection = LibraryFilterSelection()
        selection.length = .under90
        let query = try #require(selection.applied(to: library, facets: nil))
        #expect(value("IncludeItemTypes", in: query) == "Movie")
        #expect(!selection.isEmpty)
        selection.choose(.shows)
        #expect(selection.length == nil)
        #expect(selection.typed(library).includeItemTypes == [.series])
    }

    @Test("only one whole decade is named as one")
    func decades() {
        var selection = LibraryFilterSelection()
        #expect(selection.decade == nil)
        selection.years = LibraryFilterSelection.years(ofDecade: 1980)
        #expect(selection.decade == 1980)
        selection.years.remove(1984)
        #expect(selection.decade == nil)
        #expect(LibraryFilterSelection.decades(in: [2024, 1999, 2020, 0, 1990]) == [2020, 1990])
    }

    @Test("every length has one place, and an unknown one has none", arguments: [
        (89, LibraryLength.under90), (90, .from90To120), (120, .from90To120), (121, .over120),
    ] as [(Int64, LibraryLength)])
    func lengths(minutes: Int64, expected: LibraryLength) {
        #expect(LibraryLength.allCases.filter { $0.contains(minutes * 600_000_000) } == [expected])
        #expect(LibraryLength.allCases.allSatisfy { !$0.contains(nil) && !$0.contains(0) })
    }

    @Test("films of one length are read once, paged, and counted for the letters")
    func lengthList() async throws {
        let films = [
            try Self.film("Amber", minutes: 80), try Self.film("Birch", minutes: 100),
            try Self.film("Éclair", minutes: 85), try Self.film("Moss", minutes: nil), try Self.film("Pine", minutes: 70),
        ]
        var reads = 0
        let list = LengthFilteredList(length: .under90) { reads += 1; return films }
        let first = try await list.page(start: 0, limit: 2)
        let second = try await list.page(start: 2, limit: 2)
        #expect(first.items.map(\.name) == ["Amber", "Éclair"] && first.totalRecordCount == 3)
        #expect(second.items.map(\.name) == ["Pine"])
        #expect(try await list.page(start: 9, limit: 2).items.isEmpty)
        #expect(reads == 1)

        let resolver = AlphabetJumpResolver(count: { try await list.count(for: $0) })
        let slots = try #require(await resolver.slots(base: library, descending: false))
        #expect(slots["E"] == 1 && slots["P"] == 2)
        #expect(AlphabetIndex.lettersInUse(slots: slots, total: 3, descending: false) == ["A", "E", "P"])
        #expect(reads == 1)
    }

    @Test("a failed read is not kept")
    func lengthListFails() async throws {
        var fails = true
        let film = try Self.film("Amber", minutes: 80)
        let list = LengthFilteredList(length: .under90) {
            if fails { throw URLError(.timedOut) }
            return [film]
        }
        await #expect(throws: URLError.self) { try await list.page(start: 0, limit: 5) }
        fails = false
        #expect(try await list.page(start: 0, limit: 5).items.count == 1)
    }

    @Test("letters behind the last loaded title count as used")
    func lettersOfAPartialList() {
        let known = AlphabetIndex.lettersInUse(sortNames: ["amber", "cedar"], hasMore: false, descending: false)
        #expect(known == ["A", "C"])
        let partial = AlphabetIndex.lettersInUse(sortNames: ["amber", "cedar"], hasMore: true, descending: false)
        #expect(!partial.contains("B") && partial.contains("C") && partial.contains("Z"))
    }

    @Test("Best and Newest open the grid, every other row its own list")
    func genreRows() {
        #expect(GenrePageRows.gridSort(for: "best") == LibrarySort(key: .rating, descending: true))
        #expect(GenrePageRows.gridSort(for: "newest") == LibrarySort(key: .releaseDate, descending: true))
        #expect(GenrePageRows.gridSort(for: "gems") == nil)
    }

    @Test("Jellyfin's own rows ask for one type and one genre")
    func localRows() {
        let query = LocalBrowseRows.query(for: .notWatched, type: .series, genre: "Drama")
        #expect(value("IncludeItemTypes", in: query) == "Series" && value("Genres", in: query) == "Drama")
        #expect(value("Filters", in: query) == "IsUnplayed")
        #expect(value("Genres", in: LocalBrowseRows.query(for: .genre("War"), type: .movie, genre: nil)) == "War")
        #expect(value("Genres", in: LocalBrowseRows.query(for: .topRated, type: .movie, genre: nil)) == nil)
    }
}
