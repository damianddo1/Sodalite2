#if os(tvOS)
import Foundation
import Testing
@testable import Sodalite

/// A made-up service that keeps a list per person. Nothing here reaches a real one.
nonisolated private final class WatchlistStub: URLProtocol, @unchecked Sendable {
    struct Seen: Sendable, Equatable { let method: String; let path: String; let authorization: String? }
    nonisolated(unsafe) private static var lists: [String: [String]] = [:]
    nonisolated(unsafe) private static var log: [Seen] = []
    /// Answers in place of the service where it is not nil.
    nonisolated(unsafe) private static var refusal: @Sendable (String, String) -> Int? = { _, _ in nil }
    private static let lock = NSLock()

    static func reset(_ new: [String: [String]], refusal: @escaping @Sendable (String, String) -> Int? = { _, _ in nil }) {
        lock.withLock { lists = new; log = []; self.refusal = refusal }
    }
    static func refuse(_ new: @escaping @Sendable (String, String) -> Int?) { lock.withLock { refusal = new } }
    static func list(_ user: String) -> [String] { lock.withLock { lists["Token=\(user)"] ?? [] } }
    static var requests: [Seen] { lock.withLock { log } }
    static var writes: [Seen] { requests.filter { $0.method != "GET" } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let method = request.httpMethod ?? "GET", path = request.url?.path ?? ""
        let person = request.value(forHTTPHeaderField: "Authorization")
        let (status, body) = Self.lock.withLock { () -> (Int, String) in
            Self.log.append(Seen(method: method, path: path, authorization: person))
            if path.hasSuffix("/health") { return (200, #"{"ok":true}"#) }
            if let code = Self.refusal(method, path) { return (code, "{}") }
            guard let person else { return (401, "{}") }
            var list = Self.lists[person] ?? []
            if path.hasSuffix("/v1/watchlist"), method == "GET" {
                return (200, #"{"total":\#(list.count),"items":[\#(list.map(Self.item).joined(separator: ","))]}"#)
            }
            guard path.contains("/v1/watchlist/"), let key = path.split(separator: "/").last.map(String.init) else { return (404, "{}") }
            if method == "DELETE" { list.removeAll { $0 == key } } else if !list.contains(key) { list.insert(key, at: 0) }
            Self.lists[person] = list
            return (200, #"{"key":"\#(key)","saved":\#(method == "PUT")}"#)
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    private static func item(_ key: String) -> String {
        #"{"key":"\#(key)","type":"\#(key.hasPrefix("tv") ? "series" : "movie")","title":"T","owned":false,"status":"available","genres":[],"images":{"source":"tmdb"},"addedAt":"2026-12-30T10:00:00Z"}"#
    }
}

struct WatchlistKeyTests {
    private func item(_ json: String) throws -> JellyfinItem {
        try JSONDecoder().decode(JellyfinItem.self, from: Data(json.utf8))
    }

    @Test("a library title is named by its type and TMDB id, or by its Jellyfin id where it has none")
    func keys() throws {
        let film = try item(#"{"Id":"a1","Name":"F","Type":"Movie","ProviderIds":{"Tmdb":"438631"}}"#)
        let show = try item(#"{"Id":"a2","Name":"S","Type":"Series","ProviderIds":{"Tmdb":"1399"}}"#)
        let bare = try item(#"{"Id":"a3","Name":"B","Type":"Movie","ProviderIds":{}}"#)
        #expect(DiscoveryKey.watchlist(for: film, serverID: "s1") == "movie:438631")
        #expect(DiscoveryKey.watchlist(for: show, serverID: "s1") == "tv:1399")
        #expect(DiscoveryKey.watchlist(for: bare, serverID: "s1") == "jf:a3")
    }

    @Test("episodes, collections and people have none, nor a title whose ids were not asked for", arguments: [
        #"{"Id":"e","Name":"E","Type":"Episode","ProviderIds":{"Tmdb":"5"}}"#,
        #"{"Id":"c","Name":"C","Type":"BoxSet","ProviderIds":{"Tmdb":"5"}}"#,
        #"{"Id":"p","Name":"P","Type":"Person","ProviderIds":{"Tmdb":"5"}}"#,
        #"{"Id":"m","Name":"M","Type":"Movie"}"#,
    ])
    func none(json: String) throws {
        #expect(DiscoveryKey.watchlist(for: try item(json), serverID: "s1") == nil)
    }
}

@MainActor
@Suite(.serialized)
struct WatchlistStoreTests {
    private let anna = CacheIdentity(serverID: "s1", userID: "anna")
    private let ben = CacheIdentity(serverID: "s1", userID: "ben")
    private let cache = FilterCache(directory: FileManager.default.temporaryDirectory
        .appendingPathComponent("watchlist-\(UUID().uuidString)"))
    private final class Said { var lines: [String] = [] }
    private let said = Said()

    private func makeStore() -> WatchlistStore {
        let said = said
        let service = DiscoveryStore(
            client: DiscoveryClient(http: DiscoveryClient.makeHTTPClient(protocolClasses: [WatchlistStub.self])),
            cache: cache, defaults: UserDefaults(suiteName: "watchlist-\(UUID().uuidString)")!,
            connect: { .init(jellyfin: URL(string: "http://192.168.1.2:8096")!, authorization: "Token=\($0.userID)") },
            library: { _, _ in nil })
        return WatchlistStore(service: service, cache: cache, say: { said.lines.append($0) })
    }

    private func title(_ key: String) -> WatchlistTitle {
        WatchlistTitle(DiscoveryItem(
            key: key, type: key.hasPrefix("tv") ? .series : .movie, title: "T", year: nil, jellyfinID: nil,
            tmdbID: nil, status: .available, images: DiscoveryImages()))
    }

    private func keys(_ store: WatchlistStore, _ identity: CacheIdentity) -> [String] {
        store.shelf(for: identity)?.entries.map(\.id) ?? []
    }

    private func wait(_ what: String = "", until isTrue: () -> Bool) async {
        for _ in 0..<400 where !isTrue() { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(isTrue(), "\(what)")
    }

    private func opened(_ identity: CacheIdentity) async -> WatchlistStore {
        let store = makeStore()
        store.activate(identity)
        await store.refresh()?.value
        return store
    }

    @Test("adds at the front, removes, and tells the confirmed service only, with the sign-in")
    func addAndRemove() async {
        WatchlistStub.reset(["Token=anna": ["movie:1"]])
        let store = await opened(anna)
        #expect(keys(store, anna) == ["movie:1"])
        store.set(true, title("tv:2"), for: anna)
        #expect(keys(store, anna) == ["tv:2", "movie:1"])
        await wait("added") { WatchlistStub.list("anna") == ["tv:2", "movie:1"] }
        store.set(false, title("movie:1"), for: anna)
        #expect(!store.contains(title("movie:1"), for: anna))
        await wait("removed") { WatchlistStub.list("anna") == ["tv:2"] }
        #expect(WatchlistStub.writes == [
            .init(method: "PUT", path: "/v1/watchlist/tv:2", authorization: "Token=anna"),
            .init(method: "DELETE", path: "/v1/watchlist/movie:1", authorization: "Token=anna"),
        ])
        #expect(WatchlistStub.requests.first?.path == "/health" && WatchlistStub.requests.first?.authorization == nil)
    }

    @Test("one profile never sees another's list, saved or not")
    func profiles() async {
        WatchlistStub.reset(["Token=anna": ["movie:1"], "Token=ben": ["movie:2"]])
        let store = await opened(anna)
        #expect(store.shelf(for: ben) == nil && !store.contains(title("movie:1"), for: ben))
        store.activate(ben)
        #expect(store.shelf(for: anna) == nil && store.shelf(for: ben) == nil)
        await store.refresh()?.value
        #expect(keys(store, ben) == ["movie:2"])
        // Anna's saved list is there at once, before any answer.
        store.activate(anna)
        #expect(keys(store, anna) == ["movie:1"])
        store.activate(nil)
        #expect(store.shelf(for: anna) == nil && !store.isOffered(for: anna))
    }

    @Test("an answer that comes after the profile changed is dropped")
    func lateAnswer() async {
        WatchlistStub.reset(["Token=anna": ["movie:1"]])
        let store = makeStore()
        store.activate(anna)
        let late = store.refresh()
        store.activate(ben)
        await late?.value
        await store.refresh()?.value
        #expect(store.shelf(for: ben) == nil)
        #expect(cache.watchlist(identity: ben)?.items.isEmpty == true)
    }

    @Test("goes back when the service refuses, and says so once", arguments: [404, 503])
    func refused(code: Int) async {
        WatchlistStub.reset(["Token=anna": ["movie:1"]], refusal: { method, _ in method == "GET" ? nil : code })
        let store = await opened(anna)
        store.set(true, title("movie:9"), for: anna)
        #expect(store.contains(title("movie:9"), for: anna))
        await wait("taken back") { !store.contains(title("movie:9"), for: anna) }
        store.set(false, title("movie:1"), for: anna)
        #expect(!store.contains(title("movie:1"), for: anna))
        await wait("put back") { store.contains(title("movie:1"), for: anna) }
        #expect(keys(store, anna) == ["movie:1"])
        #expect(said.lines.count == 2)
    }

    @Test("quick presses end on the last choice")
    func quickPresses() async {
        WatchlistStub.reset(["Token=anna": []])
        let store = await opened(anna)
        for _ in 0..<5 { store.toggle(title("movie:3"), for: anna) }
        #expect(store.contains(title("movie:3"), for: anna))
        await wait("on") { WatchlistStub.list("anna") == ["movie:3"] }
        for _ in 0..<4 { store.toggle(title("movie:3"), for: anna) }
        store.toggle(title("movie:3"), for: anna)
        await wait("off") { WatchlistStub.list("anna").isEmpty }
        try? await Task.sleep(for: .milliseconds(100))
        #expect(!store.contains(title("movie:3"), for: anna) && WatchlistStub.list("anna").isEmpty)
        #expect(said.lines.isEmpty)
    }

    @Test("an older service has no watchlist anywhere, and nothing is said")
    func olderService() async {
        WatchlistStub.reset([:], refusal: { method, _ in method == "GET" ? 404 : 405 })
        let store = await opened(anna)
        #expect(!store.isOffered(for: anna) && store.shelf(for: anna) == nil)
        store.set(true, title("movie:1"), for: anna)
        #expect(!store.contains(title("movie:1"), for: anna))
        #expect(WatchlistStub.writes.isEmpty && said.lines.isEmpty)
    }

    @Test("a service that went back to an older version takes the saved list with it")
    func downgraded() async {
        WatchlistStub.reset(["Token=anna": ["movie:1"]])
        let store = await opened(anna)
        WatchlistStub.refuse { method, _ in method == "GET" ? 404 : 405 }
        store.set(true, title("movie:2"), for: anna)
        await wait("withdrawn") { !store.isOffered(for: anna) }
        #expect(said.lines.isEmpty && cache.watchlist(identity: anna) == nil)
    }

    @Test("the saved list still shows while the service is away, and adding says it was not saved")
    func away() async {
        WatchlistStub.reset(["Token=anna": ["movie:1"]])
        _ = await opened(anna)
        WatchlistStub.refuse { _, _ in 503 }
        let store = await opened(anna)
        #expect(keys(store, anna) == ["movie:1"])
        store.set(true, title("movie:2"), for: anna)
        await wait("said") { said.lines.count == 1 }
        #expect(keys(store, anna) == ["movie:1"])
    }

    @Test("signing out hides the list")
    func signedOut() async {
        WatchlistStub.reset(["Token=anna": ["movie:1"]])
        let store = await opened(anna)
        store.forget(anna)
        #expect(store.shelf(for: anna) == nil)
    }

    @Test("while the focus is in the row, titles only leave it")
    func held() async {
        WatchlistStub.reset(["Token=anna": ["movie:1", "movie:2"]])
        let store = await opened(anna)
        store.hold(true, by: "home")
        store.set(true, title("movie:3"), for: anna)
        #expect(keys(store, anna) == ["movie:1", "movie:2"])
        store.set(false, title("movie:1"), for: anna)
        #expect(keys(store, anna) == ["movie:2"])
        store.hold(false, by: "home")
        #expect(keys(store, anna) == ["movie:3", "movie:2"])
        await wait("saved") { WatchlistStub.list("anna") == ["movie:3", "movie:2"] }
    }

    @Test("a title whose removal was refused is back in its place, also under the focus")
    func refusedUnderFocus() async {
        WatchlistStub.reset(["Token=anna": ["movie:1", "movie:2", "movie:3"]], refusal: { method, _ in method == "GET" ? nil : 503 })
        let store = await opened(anna)
        store.hold(true, by: "home")
        store.set(false, title("movie:2"), for: anna)
        #expect(keys(store, anna) == ["movie:1", "movie:3"])
        await wait("back") { keys(store, anna) == ["movie:1", "movie:2", "movie:3"] }
    }

    @Test("the last title takes the row with it")
    func empty() async {
        WatchlistStub.reset(["Token=anna": ["movie:1"]])
        let store = await opened(anna)
        store.set(false, title("movie:1"), for: anna)
        #expect(store.shelf(for: anna) == nil && store.isOffered(for: anna))
        await wait("saved") { WatchlistStub.list("anna").isEmpty }
    }
}

/// Where the row stands on Home.
/// The store says why a save failed; only the Mac has no place to show it. The tests run on Apple TV, so the
/// condition is read from the source.
struct WatchlistMessageTests {
    @Test("a failed save is said on iPhone and iPad as well")
    func said() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(
            contentsOf: root.appendingPathComponent("Sodalite/App/Environment/DependencyContainer.swift"), encoding: .utf8)
        let store = try #require(source.range(of: "self.watchlist = WatchlistStore("))
        let lines = source[store.lowerBound...].components(separatedBy: "\n").prefix(4)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        #expect(Array(lines.dropFirst().prefix(2)) == ["#if !os(macOS)", "RequestDesk.say(verbatim: text)"])
    }
}

@MainActor
struct WatchlistRowTests {
    private func place(_ configs: [HomeRowConfig]) -> HomeRowType? {
        let sorted = configs.sorted { $0.sortOrder < $1.sortOrder }.filter(\.isEnabled)
        return sorted.firstIndex { $0.type == .watchlist }.flatMap { $0 > 0 ? sorted[$0 - 1].type : nil }
    }

    @Test("a saved layout gets it after Recently Added, or after Continue Watching when that is off")
    func saved() {
        var old = HomeRowConfig.defaultConfig().filter { $0.type != .watchlist }
        #expect(place(HomeRowConfig.addingWatchlist(to: old)) == .continueWatching)
        let index = old.firstIndex { $0.type == .recentlyAdded }!
        old[index].isEnabled = true
        let new = HomeRowConfig.addingWatchlist(to: old)
        #expect(place(new) == .recentlyAdded)
        #expect(new.filter { $0.type != .watchlist }.sorted { $0.sortOrder < $1.sortOrder }.map(\.id)
                == old.sorted { $0.sortOrder < $1.sortOrder }.map(\.id))
        #expect(HomeRowConfig.addingWatchlist(to: new) == new)
    }

    @Test("it is on in a new layout, after Continue Watching")
    func fresh() { #expect(place(HomeRowConfig.defaultConfig()) == .continueWatching) }
}
#endif
