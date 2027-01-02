import Foundation
import Testing
@testable import Sodalite

/// The discovery service's rows: what is read, where the sign-in may go, and whose rows are shown.
struct DiscoveryModelTests {
    private func decode<T: Decodable>(_ json: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    nonisolated static func item(_ key: String, extra: String = "") -> String {
        #"{"key":"\#(key)","type":"movie","title":"T \#(key)","owned":true,"jellyfinId":"abc123","status":"owned","genres":[],"images":{"source":"jellyfin","poster":true,"logo":false,"backdrop":true}\#(extra)}"#
    }

    @Test("a bad title is skipped and its row stays")
    func badItem() throws {
        let row: DiscoveryRow = try decode(
            #"{"id":"r","title":"R","style":"poster","total":9,"items":[\#(Self.item("a")),{"title":7},null,5,\#(Self.item("b"))]}"#)
        #expect(row.items.map(\.key) == ["a", "b"])
        #expect(row.hasMore)
    }

    @Test("missing and null facts are fine")
    func sparseItem() throws {
        let item: DiscoveryItem = try decode(
            #"{"key":"k","type":"series","title":"S","owned":false,"status":"upcoming","genres":[],"images":{"source":"tmdb","poster":null,"backdrop":"/b.jpg"},"year":null,"imdb":null}"#)
        #expect(item.year == nil && item.overview == nil && item.imdb == nil)
        #expect(item.images.poster.path == nil && item.images.backdrop.path == "/b.jpg")
        #expect(!item.isInLibrary)
    }

    @Test("rows keep their order; unknown styles and empty rows are left out")
    func page() throws {
        let page: DiscoveryPage = try decode("""
        {"rows":[{"id":"z","title":"Z","style":"ranked","total":1,"items":[\(Self.item("a"))]},
                 {"id":"x","title":"X","style":"wheel","total":1,"items":[\(Self.item("a"))]},
                 {"id":"e","title":"E","style":"poster","total":0,"items":[]},
                 {"id":"m","title":"M","style":"tiles","tiles":[{"rowId":"cozy","title":"Cozy","total":4,"art":null}]}]}
        """)
        #expect(page.rows.map(\.id) == ["z", "m"])
        #expect(page.hero.isEmpty)
    }

    @Test("a genre tile has a page instead of a row, and a tile with neither is skipped")
    func genreTiles() throws {
        let row: DiscoveryRow = try decode(
            #"{"id":"genres","title":"Genres","style":"tiles","tiles":[{"genre":"Drama","title":"Drama","total":4},{"title":"Lost"},{"rowId":"cozy","title":"Cozy"}]}"#)
        #expect(row.tiles.map(\.id) == ["genre:Drama", "cozy"])
        #expect(row.tiles.first?.genre == "Drama" && row.tiles.first?.rowId == nil)
    }

    @Test("a search answer reads group by group, whatever is missing or broken")
    func search() throws {
        let found: DiscoverySearch = try decode(
            #"{"titles":[\#(Self.item("a")),{"title":7},\#(Self.item("a"))],"outside":null}"#)
        #expect(found.titles.map(\.key) == ["a"] && found.outside.isEmpty && found.about.isEmpty)
    }

    @Test("picks say whether they fit both moods; an answer without picks is no answer")
    func suggestions() throws {
        let some: DiscoverySuggestions = try decode(#"{"total":9,"match":"any","items":[\#(Self.item("a"))]}"#)
        #expect(some.match == .any && some.total == 9 && some.items.count == 1)
        let odd: DiscoverySuggestions = try decode(#"{"match":"most","items":[]}"#)
        #expect(odd.match == .all && odd.total == 0)
        #expect(throws: DecodingError.self) { let _: DiscoverySuggestions = try decode("{}") }
    }

    @Test("only the steps that were answered are sent, with two moods at most")
    func pickAnswers() {
        var answers = PickAnswers()
        #expect(answers.queryItems(page: 0) == [URLQueryItem(name: "page", value: "0")])
        for mood in ["cozy", "tense", "funny"] { answers.toggle(mood: mood) }
        answers.kind = .any
        answers.era = .eightiesNineties
        #expect(answers.queryItems(page: 2).map { "\($0.name)=\($0.value ?? "")" }
                == ["type=any", "moods=cozy,tense", "era=80s90s", "page=2"])
        answers.toggle(mood: "cozy")
        #expect(answers.moods == ["tense"])
    }

    @Test("the daily pick has no full list, nor has a row that is already complete")
    func fullLists() throws {
        let today: DiscoveryRow = try decode(
            #"{"id":"today","title":"T","style":"poster","total":50,"items":[\#(Self.item("a"))]}"#)
        let whole: DiscoveryRow = try decode(
            #"{"id":"w","title":"W","style":"poster","total":1,"items":[\#(Self.item("a"))]}"#)
        #expect(!today.hasMore && !whole.hasMore)
    }

    @Test("a saved page reads back the same")
    func roundTrip() throws {
        let page: DiscoveryPage = try decode(
            #"{"hero":[\#(Self.item("h"))],"rows":[{"id":"r","title":"R","style":"poster","total":2,"items":[\#(Self.item("a"))]}]}"#)
        let again = try JSONDecoder().decode(DiscoveryPage.self, from: JSONEncoder().encode(page))
        #expect(again.hero == page.hero && again.rows.first?.items == page.rows.first?.items)
    }

    @Test("release days do not slip with the time zone, and only another year is named")
    func releaseDays() throws {
        let now = try #require(DiscoveryMark.day(from: "2026-12-28"))
        let day = try #require(DiscoveryMark.day(from: "2027-03-14T00:00:00Z"))
        let us = Locale(identifier: "en_US")
        #expect(DiscoveryMark.label(for: day, now: now, locale: us) == "Mar 14, 2027")
        #expect(DiscoveryMark.label(for: day, now: day, locale: us) == "Mar 14")
        #expect(DiscoveryMark.day(from: "soon") == nil)
    }
}

struct DiscoveryAddressTests {
    @Test("beside a Jellyfin on a private address, under one reached over https, nowhere else", arguments: [
        ("http://192.168.1.20:8096", "http://192.168.1.20:8770"),
        ("https://10.0.0.5/jellyfin", "http://10.0.0.5:8770"),
        ("https://jellyfin.example.com", "https://jellyfin.example.com/nexus-discovery"),
        ("https://jellyfin.example.com:8920/", "https://jellyfin.example.com:8920/nexus-discovery"),
        ("https://8.8.8.8", "https://8.8.8.8/nexus-discovery"),
        ("https://me:pw@jellyfin.example.com?a=1#b", "https://jellyfin.example.com/nexus-discovery"),
        ("http://jellyfin.example.com", nil),
        ("http://8.8.8.8:8096", nil),
        ("http://10.example.com", nil),
    ] as [(String, String?)])
    func automatic(jellyfin: String, expected: String?) {
        #expect(DiscoveryAddress.candidate(entered: "", jellyfin: URL(string: jellyfin))?.absoluteString == expected)
    }

    @Test("a Jellyfin with a path of its own keeps it", arguments: [
        ("https://example.com/jellyfin", "https://example.com/jellyfin/nexus-discovery"),
        ("https://example.com/media/jellyfin/", "https://example.com/media/jellyfin/nexus-discovery"),
        ("https://example.com/my%20films", "https://example.com/my%20films/nexus-discovery"),
    ])
    func ownPath(jellyfin: String, expected: String) {
        #expect(DiscoveryAddress.candidate(entered: nil, jellyfin: URL(string: jellyfin))?.absoluteString == expected)
    }

    @Test("what was entered also wins away from home")
    func enteredAway() {
        let found = DiscoveryAddress.candidate(
            entered: "https://d.example.com", jellyfin: URL(string: "https://example.com/jellyfin"))
        #expect(found?.absoluteString == "https://d.example.com")
    }

    @Test("what was entered wins, and nonsense is no address", arguments: [
        ("192.168.1.20", "http://192.168.1.20:8770"),
        ("homeserver:9000/", "http://homeserver:9000"),
        ("https://d.example.com", "https://d.example.com"),
        ("ftp://homeserver", nil), ("not an address", nil), ("http://me:pw@homeserver", nil),
    ] as [(String, String?)])
    func entered(text: String, expected: String?) {
        let found = DiscoveryAddress.candidate(entered: text, jellyfin: URL(string: "http://192.168.1.2:8096"))
        #expect(found?.absoluteString == expected)
    }
}

/// Answers for the service and keeps what it was sent.
nonisolated private final class DiscoveryStub: URLProtocol, @unchecked Sendable {
    struct Seen: Sendable { let path: String; let query: String?; let authorization: String? }
    nonisolated(unsafe) static var seen: [Seen] = []
    nonisolated(unsafe) static var answer: (String, String?) -> (Int, String) = { _, _ in (404, "{}") }
    static let lock = NSLock()

    static func reset(_ answer: @escaping (String, String?) -> (Int, String)) {
        lock.withLock { seen = []; asked = []; self.answer = answer }
    }
    nonisolated(unsafe) private static var asked: [String] = []
    /// As they went out, still encoded.
    static var addresses: [String] { lock.withLock { asked } }
    static var requests: [Seen] { lock.withLock { seen } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let path = request.url?.path ?? ""
        let authorization = request.value(forHTTPHeaderField: "Authorization")
        let (status, body) = Self.lock.withLock {
            Self.asked.append(request.url?.absoluteString ?? "")
            Self.seen.append(Seen(path: path, query: request.url?.query, authorization: authorization))
            return Self.answer(path, authorization)
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

#if os(tvOS)
@MainActor
@Suite(.serialized)
struct DiscoveryStoreTests {
    private let anna = CacheIdentity(serverID: "s1", userID: "anna")
    private let ben = CacheIdentity(serverID: "s1", userID: "ben")
    private let cache: FilterCache
    private let defaults = UserDefaults(suiteName: "discovery-\(UUID().uuidString)")!
    private final class Clock { var now = Date(timeIntervalSince1970: 1_000_000) }
    private let clock = Clock()
    private final class Route { var jellyfin = URL(string: "http://192.168.1.2:8096")! }
    private let route = Route()
    private let away = URL(string: "https://example.com/jellyfin")!

    init() {
        cache = FilterCache(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("discovery-\(UUID().uuidString)"))
    }

    private func makeStore(
        library: @escaping (CacheIdentity, [String]) async -> [JellyfinItem]? = { _, _ in nil }
    ) -> DiscoveryStore {
        let clock = clock, route = route
        return DiscoveryStore(
            client: DiscoveryClient(http: DiscoveryClient.makeHTTPClient(protocolClasses: [DiscoveryStub.self])),
            cache: cache, defaults: defaults, now: { clock.now },
            connect: { .init(jellyfin: route.jellyfin, authorization: "Token=\($0.userID)") },
            library: library
        )
    }

    private static func copy() throws -> JellyfinItem {
        try JSONDecoder().decode(
            JellyfinItem.self, from: Data(#"{"Id":"abc123","Name":"T","Type":"Movie","Overview":"From the library"}"#.utf8))
    }

    @Test("the library's short copy brings the watched mark and leaves the story, genres and score")
    func shortCopy() throws {
        let item: DiscoveryItem = try JSONDecoder().decode(DiscoveryItem.self, from: Data(
            #"{"key":"a","type":"movie","title":"T","owned":true,"jellyfinId":"abc123","status":"owned","genres":["Comedy"],"overview":"Story","imdb":{"score":6.3,"votes":9}}"#.utf8))
        var entry = DiscoveryEntry(item, serverID: "s1")
        entry.take(try JSONDecoder().decode(JellyfinItem.self, from: Data(
            #"{"Id":"abc123","Name":"T","Type":"Movie","CommunityRating":6.9,"UserData":{"Played":true,"PlaybackPositionTicks":0}}"#.utf8)))
        #expect(entry.card.overview == "Story")
        #expect(entry.card.genres == ["Comedy"])
        #expect(entry.card.communityRating == 6.3)
        #expect(entry.card.userData?.played == true)
    }

    @Test("asks the library again when it could not answer")
    func libraryOutOfReach() async throws {
        DiscoveryStub.reset(Self.works)
        let copy = try Self.copy()
        var asked = 0
        let store = makeStore { _, _ in
            asked += 1
            return asked < 3 ? nil : [copy]
        }
        store.libraryRetries = [.zero, .zero, .zero]
        store.pageAppears(.home, for: anna)
        await store.refresh(.home)?.value
        let shelf = try #require(store.screenPage(.home, for: anna)?.rows.first)
        await store.fillIn(shelf)
        #expect(asked == 3)
        #expect(shelf.entries.first?.card.overview == "From the library")
    }

    @Test("keeps the library's answer when the view that asked is gone")
    func viewGone() async throws {
        DiscoveryStub.reset(Self.works)
        let copy = try Self.copy()
        var asked = 0
        let store = makeStore { _, _ in
            asked += 1
            try? await Task.sleep(for: .milliseconds(100))
            return [copy]
        }
        store.pageAppears(.home, for: anna)
        await store.refresh(.home)?.value
        let shelf = try #require(store.screenPage(.home, for: anna)?.rows.first)
        let first = Task { await store.fillIn(shelf) }
        while asked == 0 { await Task.yield() }
        first.cancel()
        await store.fillIn(shelf)
        await first.value
        #expect(asked == 1)
        #expect(shelf.entries.first?.card.overview == "From the library")
    }

    nonisolated private static func page(_ title: String) -> String {
        #"{"hero":[],"rows":[{"id":"r","title":"\#(title)","style":"poster","total":1,"items":[\#(DiscoveryModelTests.item("a"))]}]}"#
    }

    nonisolated private static func works(_ path: String, _ authorization: String?) -> (Int, String) {
        path == "/health" ? (200, #"{"ok":true}"#) : (200, page(authorization ?? "nobody"))
    }

    private func title(_ store: DiscoveryStore, _ identity: CacheIdentity) -> String? {
        store.screenPage(.home, for: identity)?.page.rows.first?.title
    }

    @Test("asks who is there without the sign-in, then sends it in the header and nowhere else")
    func signIn() async {
        DiscoveryStub.reset(Self.works)
        let store = makeStore()
        #expect(!store.hasDiscoverTab(serverID: "s1"))
        store.pageAppears(.home, for: anna)
        await store.refresh(.home)?.value
        let seen = DiscoveryStub.requests
        #expect(seen.map(\.path) == ["/health", "/v1/pages/home"])
        #expect(seen.first?.authorization == nil)
        #expect(seen.last?.authorization == "Token=anna" && seen.last?.query == nil)
        #expect(title(store, anna) == "Token=anna")
        #expect(store.hasDiscoverTab(serverID: "s1") && !store.hasDiscoverTab(serverID: "s2"))
    }

    @Test("the calendar is asked for by plain days, with the sign-in in the header; without one it is a 404")
    func calendar() async throws {
        DiscoveryStub.reset { path, _ in
            path == "/health" ? (200, #"{"ok":true}"#) : path == "/v1/calendar" ? (200, #"{"next":null,"days":[]}"#) : (404, "{}")
        }
        let store = makeStore()
        let from = try #require(CalendarDay("2027-01-01")), to = try #require(CalendarDay("2027-02-28"))
        _ = try await store.calendar(from: from, to: to, for: anna, isAsked: false)
        let seen = try #require(DiscoveryStub.requests.last)
        #expect(seen.path == "/v1/calendar" && seen.query == "from=2027-01-01&to=2027-02-28")
        #expect(seen.authorization == "Token=anna")
        DiscoveryStub.reset { path, _ in path == "/health" ? (200, #"{"ok":true}"#) : (404, "{}") }
        await #expect(throws: APIError.self) {
            _ = try await store.calendar(from: from, to: to, for: anna, isAsked: true)
        }
    }

    @Test("something else at the address never gets the sign-in")
    func stranger() async {
        DiscoveryStub.reset { _, _ in (200, #"{"hello":1}"#) }
        let store = makeStore()
        store.pageAppears(.home, for: anna)
        await store.refresh(.home)?.value
        #expect(DiscoveryStub.requests.allSatisfy { $0.path == "/health" && $0.authorization == nil })
        #expect(store.screenPage(.home, for: anna) == nil && store.hasFailed(.home))
        #expect(!store.hasDiscoverTab(serverID: "s1"))
    }

    @Test("away from home it is asked who it is under Jellyfin's own path, then sent the sign-in")
    func awayFromHome() async {
        DiscoveryStub.reset { path, authorization in
            path == "/jellyfin/nexus-discovery/health" ? (200, #"{"ok":true}"#) : (200, Self.page(authorization ?? "nobody"))
        }
        route.jellyfin = away
        let store = makeStore()
        store.pageAppears(.home, for: anna)
        await store.refresh(.home)?.value
        #expect(DiscoveryStub.addresses == ["https://example.com/jellyfin/nexus-discovery/health",
                                            "https://example.com/jellyfin/nexus-discovery/v1/pages/home"])
        #expect(DiscoveryStub.requests.map(\.authorization) == [nil, "Token=anna"])
        #expect(title(store, anna) == "Token=anna")
    }

    @Test("a switch between home and away is followed at once, and the rows stay until new ones arrive")
    func movingAddress() async {
        DiscoveryStub.reset(Self.works)
        let store = makeStore()
        store.pageAppears(.home, for: anna)
        await store.refresh(.home)?.value
        store.jellyfinMoved(to: route.jellyfin, serverID: "s1")
        store.jellyfinMoved(to: away, serverID: "s2")
        #expect(!store.isLoading(.home))

        DiscoveryStub.reset { path, _ in (200, path.hasSuffix("/health") ? #"{"ok":true}"# : Self.page("Away")) }
        route.jellyfin = away
        store.jellyfinMoved(to: away, serverID: "s1")
        #expect(store.isLoading(.home) && title(store, anna) == "Token=anna")
        await store.refresh(.home)?.value
        #expect(DiscoveryStub.addresses.first == "https://example.com/jellyfin/nexus-discovery/health")
        #expect(DiscoveryStub.requests.first?.authorization == nil)
        store.pageAppears(.home, for: anna)
        #expect(title(store, anna) == "Away")

        // Nothing there: what is on screen stays, and coming home is noticed again.
        let plain = URL(string: "http://example.com")!
        route.jellyfin = plain
        store.jellyfinMoved(to: plain, serverID: "s1")
        await store.refresh(.home)?.value
        #expect(store.hasFailed(.home) && title(store, anna) == "Away")
        DiscoveryStub.reset(Self.works)
        route.jellyfin = URL(string: "http://192.168.1.2:8096")!
        store.jellyfinMoved(to: route.jellyfin, serverID: "s1")
        await store.refresh(.home)?.value
        #expect(DiscoveryStub.addresses.first == "http://192.168.1.2:8770/health" && !store.hasFailed(.home))
    }

    @Test("where the service is not, it is asked for once and then left alone")
    func notThere() async {
        DiscoveryStub.reset { _, _ in (404, "{}") }
        route.jellyfin = away
        let store = makeStore()
        store.pageAppears(.home, for: anna)
        while store.isLoading(.home) { await Task.yield() }
        for _ in 0..<3 {
            store.pageAppears(.home, for: anna)
            while store.isLoading(.home) { await Task.yield() }
            _ = await store.title("movie:7", for: anna)
        }
        #expect(DiscoveryStub.requests.count == 1 && DiscoveryStub.requests.first?.authorization == nil)
        #expect(store.screenPage(.home, for: anna) == nil && !store.hasDiscoverTab(serverID: "s1"))

        clock.now += DiscoveryStore.strangerRest + 1
        store.pageAppears(.home, for: anna)
        while store.isLoading(.home) { await Task.yield() }
        #expect(DiscoveryStub.requests.count == 2)
        // Retry on the page asks at once.
        await store.refresh(.home)?.value
        #expect(DiscoveryStub.requests.count == 3)
    }

    @Test("a refused sign-in keeps the saved page")
    func refused() async {
        DiscoveryStub.reset(Self.works)
        let first = makeStore()
        first.pageAppears(.home, for: anna)
        await first.refresh(.home)?.value
        DiscoveryStub.reset { path, _ in path == "/health" ? (200, #"{"ok":true}"#) : (401, "{}") }
        let second = makeStore()
        second.pageAppears(.home, for: anna)
        #expect(title(second, anna) == "Token=anna")
        await second.refresh(.home)?.value
        #expect(second.hasFailed(.home) && title(second, anna) == "Token=anna")
    }

    @Test("a page without rows leaves Home to its own")
    func emptyPage() async {
        DiscoveryStub.reset { path, _ in (200, path == "/health" ? #"{"ok":true}"# : #"{"hero":[],"rows":[]}"#) }
        let store = makeStore()
        store.pageAppears(.home, for: anna)
        await store.refresh(.home)?.value
        #expect(store.screenPage(.home, for: anna) == nil)
    }

    @Test("one person's rows never answer for another's")
    func people() async {
        DiscoveryStub.reset(Self.works)
        let store = makeStore()
        store.pageAppears(.home, for: anna)
        await store.refresh(.home)?.value
        #expect(store.screenPage(.home, for: ben) == nil)
        DiscoveryStub.reset { _, _ in (503, "{}") }
        store.pageAppears(.home, for: ben)
        await store.refresh(.home)?.value
        #expect(store.screenPage(.home, for: ben) == nil && store.screenPage(.home, for: anna) == nil)
        store.pageAppears(.home, for: anna)
        #expect(title(store, anna) == "Token=anna")
    }

    @Test("an answer that arrives after a switch is dropped")
    func lateAnswer() async {
        DiscoveryStub.reset(Self.works)
        let store = makeStore()
        store.pageAppears(.home, for: anna)
        let late = store.refresh(.home)
        store.pageAppears(.home, for: ben)
        await late?.value
        await store.refresh(.home)?.value
        #expect(title(store, ben) == "Token=ben")
        #expect(cache.discoveryPage("home", identity: anna) == nil)
    }

    @Test("new rows wait for the next showing, and are asked for after 15 minutes")
    func refreshing() async {
        DiscoveryStub.reset(Self.works)
        let store = makeStore()
        store.pageAppears(.home, for: anna)
        await store.refresh(.home)?.value
        let count = DiscoveryStub.requests.count
        clock.now += 14 * 60
        store.refreshIfStale(.home)
        #expect(!store.isLoading(.home) && DiscoveryStub.requests.count == count)

        DiscoveryStub.reset { path, _ in (200, path == "/health" ? #"{"ok":true}"# : Self.page("Newer")) }
        clock.now += 2 * 60
        store.refreshIfStale(.home)
        #expect(store.isLoading(.home))
        await store.refresh(.home)?.value
        #expect(title(store, anna) == "Token=anna")
        store.pageAppears(.home, for: anna)
        #expect(title(store, anna) == "Newer")
    }

    @Test("new rows are in place before anyone arrives, not as they land on the page")
    func gettingReady() async {
        DiscoveryStub.reset(Self.works)
        let store = makeStore()
        store.pageAppears(.home, for: anna, isShown: false)
        await store.refresh(.home)?.value
        DiscoveryStub.reset { path, _ in (200, path == "/health" ? #"{"ok":true}"# : Self.page("Newer")) }
        await store.refresh(.home)?.value
        #expect(title(store, anna) == "Newer")

        store.pageAppears(.home, for: anna)
        DiscoveryStub.reset { path, _ in (200, path == "/health" ? #"{"ok":true}"# : Self.page("Newest")) }
        await store.refresh(.home)?.value
        #expect(title(store, anna) == "Newer")
        store.pageLeaves(.home)
        #expect(title(store, anna) == "Newer")
        store.pageIsAway(.home)
        #expect(title(store, anna) == "Newest")
    }

    @Test("the same rows again leave the page as it is")
    func sameAgain() async {
        DiscoveryStub.reset(Self.works)
        let store = makeStore()
        store.pageAppears(.home, for: anna)
        await store.refresh(.home)?.value
        let page = store.screenPage(.home, for: anna)
        await store.refresh(.home)?.value
        store.pageAppears(.home, for: anna)
        #expect(page != nil && store.screenPage(.home, for: anna) === page)
    }

    @Test("something new on one page does not wake another")
    func pagesStayApart() async {
        DiscoveryStub.reset(Self.works)
        let store = makeStore()
        store.pageAppears(.home, for: anna)
        await store.refresh(.home)?.value
        nonisolated final class Flag: @unchecked Sendable { var isSet = false }
        let woken = Flag()
        withObservationTracking { _ = store.screenPage(.home, for: anna) } onChange: { woken.isSet = true }
        store.pageAppears(.discover, for: anna)
        await store.refresh(.discover)?.value
        #expect(store.screenPage(.discover, for: anna) != nil && !woken.isSet)
        let before = store.screenPage(.home, for: anna)?.id
        DiscoveryStub.reset { path, _ in (200, path == "/health" ? #"{"ok":true}"# : Self.page("Newer")) }
        await store.refresh(.home)?.value
        store.pageAppears(.home, for: anna)
        #expect(woken.isSet)
        // What the library knows is asked for by this.
        #expect(store.screenPage(.home, for: anna)?.id != before)
    }

    @Test("the first rows do not push in while Home is being browsed")
    func browsing() async {
        DiscoveryStub.reset(Self.works)
        let store = makeStore()
        store.pageAppears(.home, for: anna)
        store.isBrowsingHome = true
        await store.refresh(.home)?.value
        #expect(store.screenPage(.home, for: anna) == nil)
        store.pageIsAway(.home)
        #expect(title(store, anna) == "Token=anna")
    }

    @Test("signing out or changing the address removes what was saved")
    func cleaning() async {
        DiscoveryStub.reset(Self.works)
        let store = makeStore()
        for person in [anna, ben] {
            store.pageAppears(.home, for: person)
            await store.refresh(.home)?.value
        }
        store.forget(anna)
        #expect(cache.discoveryPage("home", identity: anna) == nil)
        #expect(cache.discoveryPage("home", identity: ben) != nil)
        DiscoveryStub.reset { _, _ in (503, "{}") }
        store.setAddress("homeserver", serverID: "s1")
        await store.refresh(.home)?.value
        #expect(cache.discoveryPage("home", identity: ben) == nil && store.screenPage(.home, for: ben) == nil)
        #expect(store.hasDiscoverTab(serverID: "s1"))
        store.forgetServer("s1")
        #expect(!store.hasDiscoverTab(serverID: "s1"))
    }

    @Test("title, similar and person are asked with the sign-in, by key and by id")
    func titlePages() async {
        DiscoveryStub.reset { path, _ in
            switch path {
            case "/health": (200, #"{"ok":true}"#)
            case "/v1/titles/movie:7": (200, DiscoveryModelTests.item("movie:7"))
            case "/v1/similar/movie:7": (200, #"{"key":"movie:7","items":[\#(DiscoveryModelTests.item("movie:8"))]}"#)
            default: (200, #"{"id":5,"name":"Ann"}"#)
            }
        }
        let store = makeStore()
        #expect(await store.title("movie:7", for: anna)?.item.key == "movie:7")
        #expect(await store.similar("movie:7", for: anna)?.map(\.key) == ["movie:8"])
        #expect(await store.person(5, for: anna)?.name == "Ann")
        let seen = DiscoveryStub.requests
        #expect(seen.map(\.path) == ["/health", "/v1/titles/movie:7", "/v1/similar/movie:7", "/v1/people/5"])
        #expect(seen.dropFirst().allSatisfy { $0.authorization == "Token=anna" && $0.query == nil })
        #expect(await store.title("movie:7", for: nil) == nil)
    }

    @Test("extras wait for a moment in which nothing on screen moves")
    func extrasWait() async {
        DiscoveryStub.reset { path, _ in
            switch path {
            case "/health": (200, #"{"ok":true}"#)
            case "/v1/similar/movie:7": (200, #"{"items":[\#(DiscoveryModelTests.item("movie:8"))]}"#)
            default: (200, DiscoveryModelTests.item("movie:7"))
            }
        }
        let extras = TitleExtras()
        await extras.load("movie:7", from: makeStore(), for: anna)
        extras.takeOver(isAtTop: false, isInPeople: false)
        #expect(extras.shownTitle == nil && extras.shownSimilar == nil)
        extras.takeOver(isAtTop: false, isInPeople: true)
        #expect(extras.shownTitle == nil && extras.shownSimilar?.entries.count == 1)
        extras.takeOver(isAtTop: true, isInPeople: false)
        #expect(extras.shownTitle?.item.key == "movie:7")
    }

    @Test("off, unknown or unreadable: the page gets nothing, and settles", arguments: [404, 503, 200])
    func titleWithoutService(status: Int) async {
        DiscoveryStub.reset { path, _ in path == "/health" ? (200, #"{"ok":true}"#) : (status, "[]") }
        let extras = TitleExtras()
        await extras.load("movie:7", from: makeStore(), for: anna)
        #expect(extras.arrived == 0 && extras.hasSettled)
        await extras.load(nil, from: makeStore(), for: anna)
        #expect(extras.hasSettled)
    }

    @Test("a genre with odd characters stays one part of the address, and its rows name it")
    func genreAddresses() async throws {
        DiscoveryStub.reset(Self.works)
        let store = makeStore()
        let genre = "Sci-Fi & Fantasy/Été"
        store.pageAppears(.genre(.series, genre), for: anna)
        await store.refresh(.genre(.series, genre))?.value
        #expect(store.screenPage(.genre(.series, genre), for: anna) != nil)
        #expect(store.screenPage(.genre(.movie, genre), for: anna) == nil)
        _ = try? await store.rowPage(
            DiscoveryListRef(id: "gems", title: "Gems", type: .series, genre: genre), offset: 0, limit: 5, for: anna)
        _ = await store.search("a&b=c é", for: anna)
        let asked = DiscoveryStub.addresses
        #expect(asked.contains { $0.contains("/v1/genres/series/Sci-Fi%20%26%20Fantasy%2F%C3%89t%C3%A9") })
        #expect(asked.contains { $0.contains("genre=Sci-Fi%20%26%20Fantasy") && $0.contains("type=series") })
        #expect(asked.contains { $0.contains("/v1/search?q=a%26b") })
    }

    @Test("a full list loads on, counting titles it could not read")
    func paging() async throws {
        var offsets: [Int] = []
        let model = DiscoveryGridModel(id: "r", serverID: "s1") { offset, _ in
            offsets.append(offset)
            let items = offset == 0
                ? "\(DiscoveryModelTests.item("a")),{\"bad\":1}" : DiscoveryModelTests.item("b")
            return try JSONDecoder().decode(DiscoveryRowPage.self, from: Data(#"{"total":3,"items":[\#(items)]}"#.utf8))
        }
        for _ in 0..<4 { await model.loadMore() }
        #expect(offsets == [0, 2] && model.isAtEnd)
        #expect(model.shelf.entries.map(\.id) == ["a", "b"])
    }
}
#endif

extension TopBarOrderTests {
    @Test("the discovery page goes in front of the catalog")
    func discoverTab() {
        #expect(TopBarOrder.arrange(apps: AppTab.baseTabs, browse: BrowseTab.allCases, hasDiscover: true)
                == [.home, .search, .browse(.library), .browse(.movies), .browse(.shows), .discover, .catalog, .settings])
    }
}
