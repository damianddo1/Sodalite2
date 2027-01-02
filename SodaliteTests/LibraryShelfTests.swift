import Foundation
import Testing
@testable import Sodalite

/// The Library page's rows: what is in them, their order, and that nothing moves while someone is there.
@MainActor
struct LibraryShelfTests {
    final class Server: JellyfinLibraryServiceProtocol, @unchecked Sendable {
        var titles: [JellyfinItem] = []
        var collections: [JellyfinItem] = []
        var fails: Set<LibraryShelf.Kind> = []
        /// Held back until told otherwise.
        var slow: Set<LibraryShelf.Kind> = []
        var isDown = false
        var resuming: [JellyfinItem] = []
        var asked: [LibraryShelf.Kind?] = []

        private func kind(of query: ItemQuery) -> LibraryShelf.Kind? {
            if query.ids != nil { return nil }
            if query.includeItemTypes == [.boxSet] { return .collections }
            if query.filters == ["IsFavorite"] { return .favorites }
            if query.filters == ["IsUnplayed"] { return .notWatched }
            return query.fields.contains("Studios") ? .genres : .recentlyAdded
        }

        func getItems(userID: String, query: ItemQuery) async throws -> JellyfinItemsResponse {
            let kind = kind(of: query)
            asked.append(kind)
            if isDown { throw URLError(.cannotConnectToHost) }
            if let kind {
                if fails.contains(kind) { throw URLError(.timedOut) }
                while slow.contains(kind) { try await Task.sleep(for: .milliseconds(10)) }
            }
            var all = kind == .collections ? collections : titles
            if let ids = query.ids { all = titles.filter { ids.contains($0.id) } }
            if kind == .favorites { all = all.filter { $0.userData?.isFavorite == true } }
            if kind == .notWatched { all = all.filter { $0.userData?.played != true } }
            if query.sortBy?.hasPrefix("CommunityRating") == true {
                all.sort { ($0.communityRating ?? 0) > ($1.communityRating ?? 0) }
            }
            let page = Array(all.dropFirst(query.startIndex ?? 0).prefix(query.limit ?? all.count))
            return JellyfinItemsResponse(items: page, totalRecordCount: all.count)
        }
        func getResumeItems(userID: String, mediaType: String, limit: Int) async throws -> JellyfinItemsResponse {
            .init(items: resuming, totalRecordCount: resuming.count)
        }
        func getLibraries(userID: String) async throws -> [JellyfinLibrary] { [] }
        func getNextUp(userID: String, seriesID: String?, limit: Int, rewatching: Bool) async throws -> JellyfinItemsResponse { .init(items: [], totalRecordCount: 0) }
        func getLatestMedia(userID: String, parentID: String?, includeItemTypes: [ItemType]?, limit: Int) async throws -> [JellyfinItem] { [] }
        func getGenres(userID: String) async throws -> [NamedItem] { [] }
    }

    private static func item(_ json: String) throws -> JellyfinItem {
        try JSONDecoder().decode(JellyfinItem.self, from: Data(json.utf8))
    }

    private static func film(
        _ id: String, rating: Double? = 7, year: Int = 1994, genres: [String] = ["Drama"], studios: [String] = [],
        favorite: Bool = false, played: Bool = false, position: Int = 0, tmdb: String? = nil
    ) throws -> JellyfinItem {
        let list = { (names: [String]) in names.map { "\"\($0)\"" }.joined(separator: ",") }
        return try item(#"{"Id":"\#(id)","Name":"\#(id)","Type":"Movie","ProductionYear":\#(year)"#
            + (rating.map { #","CommunityRating":\#($0)"# } ?? "")
            + (tmdb.map { #","ProviderIds":{"Tmdb":"\#($0)"}"# } ?? "")
            + #","Genres":[\#(list(genres))],"Studios":[\#(studios.map { #"{"Name":"\#($0)"}"# }.joined(separator: ","))]"#
            + #","UserData":{"IsFavorite":\#(favorite),"Played":\#(played),"PlaybackPositionTicks":\#(position)}}"#)
    }

    private let server = Server()
    private let cache = FilterCache(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    private let me = CacheIdentity(serverID: "s", userID: "u")

    private func source(_ server: Server, id: String = "s", isActive: Bool = true) -> HomeSource {
        HomeSource(serverID: id, serverName: id, userID: "u", libraryService: server, isActive: isActive)
    }

    private func full() throws {
        server.titles = try [
            Self.film("a", favorite: true), Self.film("b", rating: 9, year: 2021, genres: ["Comedy"]), Self.film("c", played: true),
        ]
        server.collections = [try Self.item(#"{"Id":"set","Name":"set","Type":"BoxSet","ChildCount":2}"#)]
    }

    private func shelf(at time: @escaping () -> Date = Date.init) async -> LibraryShelf {
        let shelf = LibraryShelf(cache: cache, now: time)
        await shelf.restore(for: me)
        return shelf
    }

    @Test("always in the same order, without the empty ones")
    func order() async throws {
        try full()
        let shelf = await shelf()
        await shelf.refresh(from: [source(server)])
        // No studio has five titles.
        #expect(shelf.rows.map(\.kind) == [.recentlyAdded, .collections, .genres, .notWatched, .favorites, .decades])
        #expect(shelf.rows.last?.tiles.map(\.id) == ["2020", "1990"])
        #expect(shelf.rows[2].tiles.map(\.id) == ["Comedy", "Drama"])
        #expect(shelf.state == .loaded)
    }

    @Test("an empty collection is left out")
    func emptyCollections() async throws {
        try full()
        server.collections.append(try Self.item(#"{"Id":"none","Name":"none","Type":"BoxSet","ChildCount":0}"#))
        let shelf = await shelf()
        await shelf.refresh(from: [source(server)])
        #expect(shelf.rows.first { $0.kind == .collections }?.items.map(\.id) == ["set"])
    }

    @Test("Not Watched Yet has nothing that was begun or has no rating, best first")
    func notWatched() async throws {
        server.titles = try [
            Self.film("good", rating: 8), Self.film("best", rating: 9), Self.film("begun", position: 5),
            Self.film("unrated", rating: nil), Self.film("seen", played: true),
            Self.item(#"{"Id":"half","Name":"half","Type":"Series","CommunityRating":9.5,"RecursiveItemCount":10,"UserData":{"Played":false,"UnplayedItemCount":7}}"#),
            Self.item(#"{"Id":"new","Name":"new","Type":"Series","CommunityRating":6,"RecursiveItemCount":10,"UserData":{"Played":false,"UnplayedItemCount":10}}"#),
            Self.item(#"{"Id":"pilot","Name":"pilot","Type":"Series","CommunityRating":9.9,"RecursiveItemCount":10,"UserData":{"Played":false,"UnplayedItemCount":10}}"#),
        ]
        server.resuming = [try Self.item(#"{"Id":"e1","Name":"e1","Type":"Episode","SeriesId":"pilot"}"#)]
        let shelf = await shelf()
        await shelf.refresh(from: [source(server)])
        #expect(shelf.rows.first { $0.kind == .notWatched }?.items.map(\.id) == ["best", "good", "new"])
    }

    @Test("studios need five titles, most first, at most twenty, and two servers count a title once")
    func studios() throws {
        var index: [JellyfinItem] = []
        for k in 0..<7 { index.append(try Self.film("x\(k)", studios: k < 4 ? ["Big", "small"] : ["big"])) }
        for k in 0..<5 { index.append(try Self.film("y\(k)", studios: ["Five"])) }
        #expect(LibraryShelf.studioNames(in: index).map(\.id) == ["Big", "Five"])
        for s in 0..<30 { for k in 0..<6 { index.append(try Self.film("z\(s)-\(k)", studios: ["S\(s)"])) } }
        #expect(LibraryShelf.studioNames(in: index).count == LibraryShelf.mostStudios)
    }

    @Test("two servers make one page, and the same title is on it once")
    func combined() async throws {
        let other = Server()
        server.titles = try (0..<3).map { try Self.film("a\($0)", studios: ["Shared"], tmdb: "\($0)") }
        other.titles = try (0..<4).map { try Self.film("b\($0)", genres: ["War"], studios: ["Shared"], tmdb: "\($0)") }
        let shelf = await shelf()
        await shelf.refresh(from: [source(server), source(other, id: "t", isActive: false)])
        #expect(shelf.rows.first?.items.count == 4)
        #expect(shelf.rows.first { $0.kind == .genres }?.tiles.map(\.id) == ["Drama", "War"])
        // Four different titles, although the two servers have seven.
        #expect(!shelf.rows.contains { $0.kind == .studios })
    }

    @Test("a row that fails is missing alone, and keeps what it had the next time")
    func oneFails() async throws {
        try full()
        server.fails = [.collections]
        let first = await shelf()
        await first.refresh(from: [source(server)])
        #expect(first.rows.map(\.kind) == [.recentlyAdded, .genres, .notWatched, .favorites, .decades])
        server.fails = []
        first.release()
        await first.refresh(from: [source(server)])
        #expect(first.rows.map(\.kind).contains(.collections))
        server.fails = [.favorites]
        first.noteChange()
        await first.refresh(from: [source(server)])
        #expect(first.rows.map(\.kind).contains(.favorites))
    }

    @Test("a slow row holds nothing up, and does not push in above what is there")
    func oneIsSlow() async throws {
        try full()
        server.slow = [.collections]
        let shelf = await shelf()
        shelf.hold()
        let load = Task { await shelf.refresh(from: [source(server)]) }
        for _ in 0..<600 where shelf.rows.count < 5 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(shelf.rows.map(\.kind) == [.recentlyAdded, .genres, .notWatched, .favorites, .decades])
        server.slow = []
        await load.value
        #expect(!shelf.rows.contains { $0.kind == .collections })
        shelf.release()
        #expect(shelf.rows.map(\.kind).prefix(3) == [.recentlyAdded, .collections, .genres])
    }

    @Test("what is known shows at once, and a change waits until the page is left")
    func changesWait() async throws {
        try full()
        let before = await shelf()
        await before.refresh(from: [source(server)])
        let again = await shelf()
        #expect(again.state == .loaded && again.rows == before.rows)

        again.hold()
        server.titles.insert(try Self.film("new"), at: 0)
        await again.refresh(from: [source(server)])
        #expect(again.rows == before.rows)
        again.release()
        #expect(again.rows.first?.items.first?.id == "new")
    }

    @Test("before the viewer goes into the page the newest rows may take their place")
    func updatesFromTheBar() async throws {
        try full()
        await shelf().refresh(from: [source(server)])
        let again = await shelf()
        server.titles.insert(try Self.film("new"), at: 0)
        await again.refresh(from: [source(server)])
        #expect(again.rows.first?.items.first?.id == "new")
    }

    @Test("a watched mark shows on its card at once, and no card comes or goes")
    func marks() async throws {
        try full()
        let shelf = await shelf()
        await shelf.refresh(from: [source(server)])
        shelf.hold()
        let ids = shelf.rows.map { $0.items.map(\.id) }
        server.titles[1] = try Self.film("b", rating: 9, year: 2021, genres: ["Comedy"], played: true)
        shelf.noteChange()
        await shelf.refresh(from: [source(server)])
        #expect(shelf.rows.map { $0.items.map(\.id) } == ids)
        #expect(shelf.rows.first?.items.first { $0.id == "b" }?.userData?.played == true)
    }

    @Test("a second visit soon after asks nothing, a later one only for the titles")
    func asksSparingly() async throws {
        try full()
        var time = Date(timeIntervalSince1970: 0)
        let shelf = await shelf { time }
        await shelf.refresh(from: [source(server)])
        server.asked = []
        await shelf.refresh(from: [source(server)])
        #expect(server.asked.isEmpty)
        time += LibraryShelf.staleAfter + 1
        await shelf.refresh(from: [source(server)])
        #expect(Set(server.asked) == [.recentlyAdded, .collections, .notWatched, .favorites])
    }

    @Test("with nothing known and no answer it says so, and with something known that stays")
    func down() async throws {
        try full()
        server.isDown = true
        let first = await shelf()
        await first.refresh(from: [source(server)])
        #expect(first.state == .failed && first.rows.isEmpty)
        server.isDown = false
        await first.refresh(from: [source(server)])
        #expect(first.state == .loaded)
        let again = await shelf()
        server.isDown = true
        await again.refresh(from: [source(server)])
        #expect(again.state == .loaded && again.rows == first.rows)
    }

    @Test("an empty server says so, and looking again finds what was added")
    func nothingYet() async throws {
        let shelf = await shelf()
        #expect(!shelf.hasNothing)
        await shelf.refresh(from: [source(server)])
        #expect(shelf.hasNothing)
        try full()
        await shelf.refresh(from: [source(server)])
        #expect(shelf.hasNothing)
        await shelf.lookAgain(in: [source(server)])
        #expect(!shelf.hasNothing && !shelf.rows.isEmpty)
    }

    @Test("another person starts from nothing of this one")
    func people() async throws {
        try full()
        let shelf = await shelf()
        await shelf.refresh(from: [source(server)])
        await shelf.restore(for: CacheIdentity(serverID: "s", userID: "other"))
        #expect(shelf.rows.isEmpty && shelf.state == .idle)
    }

    #if os(tvOS)
    @Test("a row opens the grid with what it stands for set, and nothing remembered in its way")
    func grids() throws {
        func value(_ name: String, _ ref: LibraryGridRef) throws -> String? {
            let query = ItemQuery(includeItemTypes: ref.tab.itemTypes, fields: "")
            let narrowed = try #require(ref.filters?.applied(to: query, facets: nil))
            return narrowed.toQueryItems().first { $0.name == name }?.value
        }
        #expect(try value("Genres", LibraryGridRef.behind(.genres, tile: "War")) == "War")
        #expect(try value("Years", LibraryGridRef.behind(.decades, tile: "1990"))?.hasPrefix("1990,1991") == true)
        #expect(LibraryGridRef.behind(.decades, tile: "1990").filters?.decade == 1990)
        #expect(try value("Studios", LibraryGridRef.behind(.studios, tile: "Big")) == "Big")
        #expect(try value("Filters", LibraryGridRef.behind(.favorites, tile: nil)) == "IsFavorite")
        let unwatched = LibraryGridRef.behind(.notWatched, tile: nil)
        #expect(unwatched.watch == .unwatched && unwatched.sort == LibrarySort(key: .rating, descending: true))
        #expect(LibraryGridRef.behind(.recentlyAdded, tile: nil).sort == LibrarySort(key: .dateAdded, descending: true))
        #expect(!LibraryGridOpening(tab: .library, filters: unwatched.filters).isRemembered)
        #expect(LibraryGridOpening(tab: .library, genre: "War").isRemembered)
    }
    #endif

    @Test("a studio's name may hold a slash")
    func studioPath() {
        #expect(JellyfinEndpoint.studio(userID: "u", name: "A/B & C").percentEncodedPath == "/Studios/A%2FB%20%26%20C")
    }
}
