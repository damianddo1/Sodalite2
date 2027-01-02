import Foundation

/// The discovery pages of the profile that is signed in: what is on screen, what is saved, and when
/// to ask again. Nothing in here can fail loudly. Whatever goes wrong, the saved page stays, and
/// without one Home shows its own rows.
@MainActor @Observable
final class DiscoveryStore {
    enum PageKind: Hashable {
        case home, discover, movies, shows
        case genre(DiscoveryItem.Kind, String)

        /// Which saved page is this one's.
        var name: String {
            switch self {
            case .home: "home"
            case .discover: "discover"
            case .movies: "movies"
            case .shows: "shows"
            case .genre(let type, let genre): "genre-\(type.rawValue)-\(genre)"
            }
        }

        var logName: String {
            if case .genre = self { "genre" } else { name }
        }

        /// What the page's titles are, where it only has one kind.
        var type: DiscoveryItem.Kind? {
            switch self {
            case .home, .discover: nil
            case .movies: .movie
            case .shows: .series
            case .genre(let type, _): type
            }
        }

        var genre: String? {
            if case .genre(_, let genre) = self { genre } else { nil }
        }
    }

    /// What a signed-in request needs, read from the live Jellyfin session.
    struct Connection {
        let jellyfin: URL
        let authorization: String
    }

    enum Failure: LocalizedError {
        /// No address was entered and the Jellyfin address gives none away.
        case off
        /// Something answers there, but not this service.
        case notDiscovery
        /// It was not there a moment ago, so it was not asked again.
        case notThere
        /// A page with nothing on it, which must not push Home's own rows off the screen.
        case nothingToShow

        var errorDescription: String? { String(localized: "discovery.unavailable") }
    }

    /// Apple TV and iPhone, like the look these pages are drawn in.
    static var isSupported: Bool {
        #if os(tvOS)
        true
        #else
        PhoneLayout.isOn
        #endif
    }

    static let staleAfter: TimeInterval = 15 * 60
    /// How long an address is left alone after something else answered there, or nothing did. The
    /// second is short: a device that just woke has no network for a moment.
    static let strangerRest: TimeInterval = 15 * 60
    static let silenceRest: TimeInterval = 60

    /// On screen, per page. Replaced only when the page is next shown.
    @ObservationIgnored private var places: [PageKind: Place] = [:]
    /// Each page watches its own, so that one with something new does not put the others together again.
    @Observable
    final class Place {
        fileprivate(set) var page: DiscoveryScreenPage?
    }
    @ObservationIgnored var libraryRetries: [Duration] = [.seconds(1), .seconds(3), .seconds(10)]
    /// The pages somebody is looking at.
    @ObservationIgnored private var onScreen: Set<PageKind> = []
    private var failed: Set<PageKind> = []
    private var loading: Set<PageKind> = []
    /// Moves on when the viewer changed something (watched, favourite) that the cards show.
    private(set) var libraryRevision = 0
    /// Moves on when an address or a first contact changes what `hasDiscoverTab` answers.
    private var settingsRevision = 0
    /// Focus is in Home's rows, where nothing may move.
    @ObservationIgnored var isBrowsingHome = false

    @ObservationIgnored private var identity: CacheIdentity?
    @ObservationIgnored private var latest: [PageKind: DiscoveryScreenPage] = [:]
    @ObservationIgnored private var refreshedAt: [PageKind: Date] = [:]
    @ObservationIgnored private var tasks: [PageKind: Task<Void, Never>] = [:]
    /// Moves on with every change of profile or address, so a late answer for the old one is dropped.
    @ObservationIgnored private var generation = 0
    /// The address that said it is the discovery service. Only this one is sent the sign-in.
    @ObservationIgnored private var confirmed: URL?
    /// The address last looked at, nil inside when there was none to look at.
    @ObservationIgnored private var asked: Asked?
    private struct Asked { let base: URL? }
    /// Where the service was not, and until when nobody asks there again.
    @ObservationIgnored private var resting: (base: URL, until: Date)?

    /// Another address was entered for a server, and its saved pages are gone.
    @ObservationIgnored var addressChanged: (_ serverID: String) -> Void = { _ in }

    @ObservationIgnored private let client: DiscoveryClient
    @ObservationIgnored private let cache: FilterCache
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let connect: (CacheIdentity) async throws -> Connection
    @ObservationIgnored private let library: (CacheIdentity, [String]) async -> [JellyfinItem]?
    @ObservationIgnored private let now: () -> Date

    init(
        client: DiscoveryClient = DiscoveryClient(),
        cache: FilterCache = .shared,
        defaults: UserDefaults = .standard,
        now: @escaping () -> Date = { Date() },
        connect: @escaping (CacheIdentity) async throws -> Connection,
        library: @escaping (CacheIdentity, [String]) async -> [JellyfinItem]? = { _, _ in nil }
    ) {
        self.client = client
        self.cache = cache
        self.defaults = defaults
        self.now = now
        self.connect = connect
        self.library = library
    }

    // MARK: - What a page shows

    /// Asked for with the identity on screen, so one person's rows cannot answer for another's.
    func screenPage(_ kind: PageKind, for identity: CacheIdentity?) -> DiscoveryScreenPage? {
        // Read first, so a view that got nothing is still told when there is something.
        let page = place(kind).page
        guard Self.isSupported, let identity, identity == self.identity else { return nil }
        return page
    }

    private func place(_ kind: PageKind) -> Place {
        if let place = places[kind] { return place }
        let place = Place()
        places[kind] = place
        return place
    }

    func isLoading(_ kind: PageKind) -> Bool { loading.contains(kind) }
    func hasFailed(_ kind: PageKind) -> Bool { failed.contains(kind) }

    // MARK: - Page life

    /// The page is coming on screen: show the newest one there is, and ask for a newer one when that
    /// is 15 minutes old. What comes back waits for the next time, unless there was nothing to show, or
    /// the page is only getting ready (`isShown` false): then it is there before anyone arrives.
    func pageAppears(_ kind: PageKind, for identity: CacheIdentity?, isShown: Bool = true) {
        guard Self.isSupported, let identity else { return }
        open(identity)
        if isShown { onScreen.insert(kind) }
        if latest[kind] == nil, let saved = cache.discoveryPage(kind.name, identity: identity) {
            latest[kind] = DiscoveryScreenPage(saved, serverID: identity.serverID)
        }
        showLatest(kind)
        refreshIfStale(kind)
    }

    /// Somebody went to another page. The rows move a moment later (`pageIsAway`): now they would hold up
    /// the page that is arriving.
    func pageLeaves(_ kind: PageKind) { onScreen.remove(kind) }

    /// The page is off screen, which is when rows may move without anyone seeing it.
    func pageIsAway(_ kind: PageKind) {
        showLatest(kind)
    }

    func refreshIfStale(_ kind: PageKind) {
        if let last = refreshedAt[kind], now().timeIntervalSince(last) < Self.staleAfter { return }
        load(kind)
    }

    /// Every page seen so far, asked for again whatever its age.
    func refreshAll() {
        libraryDidChange()
        for kind in latest.keys { refresh(kind) }
    }

    /// Asked for by a person, so an address that was not answering is tried again too.
    @discardableResult
    func refresh(_ kind: PageKind) -> Task<Void, Never>? {
        resting = nil
        return load(kind)
    }

    @discardableResult
    private func load(_ kind: PageKind) -> Task<Void, Never>? {
        guard let identity else { return nil }
        if let running = tasks[kind] { return running }
        let mine = generation
        loading.insert(kind)
        let task = Task {
            let result: Result<DiscoveryPage, Error>
            do {
                let page = try await withService(identity) { base, authorization in
                    if case .genre(let type, let genre) = kind {
                        return try await client.genre(genre, type: type, at: base, authorization: authorization)
                    }
                    return try await client.page(kind.name, at: base, authorization: authorization)
                }
                result = page.rows.isEmpty ? .failure(Failure.nothingToShow) : .success(page)
            } catch {
                result = .failure(error)
            }
            // The profile or the address changed while this ran.
            guard mine == generation else { return }
            tasks[kind] = nil
            loading.remove(kind)
            finish(kind, identity: identity, result)
        }
        tasks[kind] = task
        return task
    }

    private func finish(_ kind: PageKind, identity: CacheIdentity, _ result: Result<DiscoveryPage, Error>) {
        switch result {
        case .success(let page):
            LogTap.shared.note("[Discover] \(kind.logName): \(page.rows.count) rows")
            failed.remove(kind)
            refreshedAt[kind] = now()
            // The same again changes nothing, and every card would be worked out anew.
            if latest[kind]?.page != page { latest[kind] = DiscoveryScreenPage(page, serverID: identity.serverID) }
            cache.setDiscoveryPage(page, name: kind.name, identity: identity)
            if place(kind).page == nil || !onScreen.contains(kind), kind != .home || !isBrowsingHome { showLatest(kind) }
        case .failure(let error):
            if !Self.isExpected(error) {
                LogTap.shared.note("[Discover] \(kind.logName): not refreshed (\(Self.describe(error)))")
            }
            failed.insert(kind)
        }
    }

    private func showLatest(_ kind: PageKind) {
        guard let page = latest[kind], place(kind).page !== page else { return }
        place(kind).page = page
    }

    /// Everything on screen belongs to one profile; another one starts from its own saved pages.
    private func open(_ identity: CacheIdentity) {
        guard identity != self.identity else { return }
        reset()
        self.identity = identity
    }

    private func reset() {
        generation += 1
        tasks.values.forEach { $0.cancel() }
        tasks = [:]
        // Kept, and emptied: the pages on screen are watching them.
        for place in places.values where place.page != nil { place.page = nil }
        latest = [:]
        failed = []
        loading = []
        refreshedAt = [:]
        confirmed = nil
        asked = nil
        resting = nil
        isBrowsingHome = false
        identity = nil
    }

    /// The profile is signed out: nothing of it stays, on disk or on screen.
    func forget(_ identity: CacheIdentity) {
        if identity == self.identity { reset() }
        cache.evict(identity: identity)
    }

    func forgetServer(_ serverID: String) {
        if identity?.serverID == serverID { reset() }
        defaults.removeObject(forKey: Self.addressKey(serverID))
        defaults.removeObject(forKey: Self.foundKey(serverID))
        settingsRevision += 1
    }

    // MARK: - Rows

    func rowPage(_ list: DiscoveryListRef, offset: Int, limit: Int, for identity: CacheIdentity) async throws -> DiscoveryRowPage {
        // Somebody opened a list, or pressed Retry in it.
        resting = nil
        return try await withService(identity) { base, authorization in
            try await client.row(list, offset: offset, limit: limit, at: base, authorization: authorization)
        }
    }

    // MARK: - Calendar

    /// `isAsked` by a person, so an address that was not answering is tried again.
    func calendar(
        from: CalendarDay, to: CalendarDay, for identity: CacheIdentity, isAsked: Bool
    ) async throws -> ReleaseCalendar {
        if isAsked { resting = nil }
        return try await withService(identity) { try await client.calendar(from: from, to: to, at: $0, authorization: $1) }
    }

    // MARK: - Watchlist

    func watchlist(for identity: CacheIdentity) async throws -> DiscoveryWatchlist {
        try await withService(identity) { try await client.watchlist(at: $0, authorization: $1) }
    }

    func setOnWatchlist(_ isOn: Bool, _ key: String, for identity: CacheIdentity) async throws {
        // Asked for by a person, so an address that was not answering is tried again.
        resting = nil
        try await withService(identity) { try await client.setOnWatchlist(isOn, key, at: $0, authorization: $1) }
    }

    // MARK: - Title and person pages

    // Extras on a page that is already complete without them, so there is no error to report: the
    // service being off, slow or not knowing the title all come back as nothing.

    func title(_ key: String, for identity: CacheIdentity?) async -> DiscoveryTitle? {
        await extra("title", identity) { try await $0.title(key, at: $1, authorization: $2) }
    }

    func similar(_ key: String, for identity: CacheIdentity?) async -> [DiscoveryItem]? {
        await extra("similar", identity) { try await $0.similar(key, at: $1, authorization: $2).items }
    }

    func person(_ tmdbID: Int, for identity: CacheIdentity?) async -> DiscoveryPerson? {
        await extra("person", identity) { try await $0.person(tmdbID, at: $1, authorization: $2) }
    }

    /// Nil where the service has nothing to say: it is off, slow, or a newer search took over. What
    /// was searched for is in no log.
    func search(_ text: String, for identity: CacheIdentity?) async -> DiscoverySearch? {
        await extra("search", identity) { try await $0.search(text, at: $1, authorization: $2) }
    }

    func suggestions(_ answers: PickAnswers, page: Int, for identity: CacheIdentity?) async -> DiscoverySuggestions? {
        await extra("suggest", identity) { try await $0.suggest(answers, page: page, at: $1, authorization: $2) }
    }

    private func extra<T>(
        _ name: String, _ identity: CacheIdentity?,
        _ body: (DiscoveryClient, _ base: URL, _ authorization: String) async throws -> T
    ) async -> T? {
        guard Self.isSupported, let identity else { return nil }
        do {
            return try await withService(identity) { try await body(client, $0, $1) }
        } catch {
            if !Self.isExpected(error), !Task.isCancelled {
                LogTap.shared.note("[Discover] \(name): not loaded (\(Self.describe(error)))")
            }
            return nil
        }
    }

    func libraryCopies(of ids: [String], for identity: CacheIdentity) async -> [JellyfinItem]? {
        await library(identity, ids)
    }

    /// Goes on when the view that asked is gone: a page being put together again asks a second time,
    /// which leaves the titles to the first. The library can also be out of reach for a moment, mostly
    /// right after launch, and nothing else would ask again.
    func fillIn(_ shelf: DiscoveryShelf) async {
        guard let identity else { return }
        await Task {
            for wait in [.zero] + libraryRetries {
                try? await Task.sleep(for: wait)
                guard self.identity == identity else { return }
                if await shelf.fillIn(revision: libraryRevision, from: { await library(identity, $0) }) { return }
            }
            LogTap.shared.note("[Discover] library copies: not loaded")
        }.value
    }

    func libraryDidChange() {
        libraryRevision += 1
    }

    // MARK: - Address

    private static func addressKey(_ serverID: String) -> String { "discovery.address.\(serverID)" }
    private static func foundKey(_ serverID: String) -> String { "discovery.found.\(serverID)" }

    /// What was typed for this server; empty when the address is worked out.
    func enteredAddress(serverID: String) -> String {
        _ = settingsRevision
        return defaults.string(forKey: Self.addressKey(serverID)) ?? ""
    }

    /// Another address is another service, so what the old one sent goes with it.
    func setAddress(_ text: String, serverID: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text != enteredAddress(serverID: serverID) else { return }
        if text.isEmpty {
            defaults.removeObject(forKey: Self.addressKey(serverID))
        } else {
            defaults.set(text, forKey: Self.addressKey(serverID))
        }
        defaults.removeObject(forKey: Self.foundKey(serverID))
        cache.evictDiscoveryPages(serverID: serverID)
        if let identity, identity.serverID == serverID {
            reset()
            self.identity = identity
            refresh(.home)
        }
        settingsRevision += 1
        addressChanged(serverID)
    }

    /// Jellyfin is reached at another address now, at home or away, and the service with it. What is on
    /// screen stays until the new address has answered.
    func jellyfinMoved(to jellyfin: URL, serverID: String) {
        guard let identity, identity.serverID == serverID, let asked,
              DiscoveryAddress.candidate(entered: enteredAddress(serverID: serverID), jellyfin: jellyfin) != asked.base
        else { return }
        // Requests to the old address may hang until they time out, and the new one must not wait for them.
        generation += 1
        tasks.values.forEach { $0.cancel() }
        tasks = [:]
        loading = []
        refreshedAt = [:]
        confirmed = nil
        self.asked = nil
        resting = nil
        LogTap.shared.note("[Discover] Jellyfin's address changed, looking there")
        for kind in onScreen { load(kind) }
    }

    /// The bar has a Discover page where an address was entered, or where the service has answered.
    func hasDiscoverTab(serverID: String?) -> Bool {
        _ = settingsRevision
        guard Self.isSupported, let serverID else { return false }
        return !enteredAddress(serverID: serverID).isEmpty || defaults.bool(forKey: Self.foundKey(serverID))
    }

    /// Runs one signed-in request against the address that belongs to this profile's server. The
    /// address first has to say that it is the discovery service, and is asked that without the sign-in.
    private func withService<T>(
        _ identity: CacheIdentity,
        _ body: (_ base: URL, _ authorization: String) async throws -> T
    ) async throws -> T {
        let connection = try await connect(identity)
        let candidate = DiscoveryAddress.candidate(
            entered: enteredAddress(serverID: identity.serverID), jellyfin: connection.jellyfin)
        asked = Asked(base: candidate)
        guard let base = candidate else { throw Failure.off }
        let mine = generation
        if confirmed != base {
            if let resting, resting.base == base, now() < resting.until { throw Failure.notThere }
            do {
                guard try await client.isDiscovery(at: base) else { throw Failure.notDiscovery }
            } catch {
                if mine == generation, !Self.isCancellation(error) {
                    resting = (base, now() + (Self.isAnswer(error) ? Self.strangerRest : Self.silenceRest))
                }
                throw error
            }
            guard mine == generation else { throw CancellationError() }
            resting = nil
            confirmed = base
            if !defaults.bool(forKey: Self.foundKey(identity.serverID)) {
                defaults.set(true, forKey: Self.foundKey(identity.serverID))
                settingsRevision += 1
            }
        }
        do {
            return try await body(base, connection.authorization)
        } catch {
            // Whatever answers there next has to introduce itself again. A request that was called off
            // says nothing about who is there, and typing calls off one after another.
            if mine == generation, !Self.isCancellation(error) { confirmed = nil }
            throw error
        }
    }

    /// Nothing worth a line in the log: there is no service, and that is known.
    private static func isExpected(_ error: Error) -> Bool {
        switch error {
        case Failure.off, Failure.notThere: true
        default: false
        }
    }

    /// Something did answer there. Without an answer it can be this device's own network.
    private static func isAnswer(_ error: Error) -> Bool {
        switch error {
        case Failure.notDiscovery, APIError.httpError, APIError.unauthorized, APIError.decodingError: true
        default: false
        }
    }

    private static func isCancellation(_ error: Error) -> Bool {
        error is CancellationError || Task.isCancelled
    }

    static func describe(_ error: Error) -> String {
        switch error {
        case Failure.notDiscovery: "another service answers at that address"
        case Failure.nothingToShow: "no rows"
        case APIError.unauthorized: "sign-in not accepted"
        case APIError.httpError(let code, _): "HTTP \(code)"
        case APIError.timeout: "timed out"
        case APIError.serverUnreachable: "unreachable"
        case APIError.decodingError: "unreadable answer"
        case is CancellationError: "cancelled"
        default: "no connection"
        }
    }
}
