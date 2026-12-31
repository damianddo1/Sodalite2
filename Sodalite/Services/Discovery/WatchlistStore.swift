import Foundation

/// The watchlist of the profile that is signed in. A change shows everywhere at once and is taken back if
/// the service refuses it; of several quick ones the last counts.
///
/// Shown only where the service is known to have watchlists: it said so in this session, or in an
/// earlier one that left a saved list.
@MainActor @Observable
final class WatchlistStore {
    static let staleAfter: TimeInterval = 5 * 60

    private struct Wish {
        let isOn: Bool
        let item: DiscoveryItem
        /// The newest stands first.
        let order: Int
    }

    private var isOffered = false
    /// What the service has, as far as is known.
    private var listed: [DiscoveryItem] = []
    /// What was chosen here and is still on its way.
    private var wishes: [String: Wish] = [:]
    /// The row as it is on screen, the same one for every page.
    private var row: DiscoveryShelf?
    /// Moves on with a mark (watched, favorite) that the cards show.
    private var marks = 0

    @ObservationIgnored private var identity: CacheIdentity?
    /// Moves on with the profile, so a late answer for the last one is dropped.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var writers: [String: Task<Void, Never>] = [:]
    /// Changes the service has taken. A list asked for before one of them no longer says how things are.
    @ObservationIgnored private var changes = 0
    @ObservationIgnored private var orders = 0
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var refreshedAt: Date?
    /// The pages whose focus is in the row.
    @ObservationIgnored private var holders: Set<String> = []
    @ObservationIgnored private var isLookedAt = false

    @ObservationIgnored private let service: DiscoveryStore
    @ObservationIgnored private let cache: FilterCache
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let say: (String) -> Void

    init(
        service: DiscoveryStore, cache: FilterCache = .shared, now: @escaping () -> Date = { Date() },
        say: @escaping (String) -> Void
    ) {
        self.service = service
        self.cache = cache
        self.now = now
        self.say = say
    }

    // MARK: - What is shown

    // Asked for with the identity on screen, so one person's list cannot answer for another's.

    func isOffered(for identity: CacheIdentity?) -> Bool {
        isOffered && identity != nil && identity == self.identity
    }

    /// Nil while there is nothing to show.
    func shelf(for identity: CacheIdentity?) -> DiscoveryShelf? {
        guard isOffered(for: identity), let row, !row.entries.isEmpty else { return nil }
        return row
    }

    func contains(_ title: WatchlistTitle, for identity: CacheIdentity?) -> Bool {
        guard isOffered(for: identity) else { return false }
        let key = key(of: title)
        return wishes[key]?.isOn ?? isListed(key)
    }

    /// The list may know a library title by another key than its Jellyfin copy gives away.
    private func key(of title: WatchlistTitle) -> String {
        if wishes[title.key] != nil || isListed(title.key) { return title.key }
        guard let id = title.item.jellyfinID else { return title.key }
        return listed.first { $0.jellyfinID == id }?.key ?? title.key
    }

    private func isListed(_ key: String) -> Bool { listed.contains { $0.key == key } }

    // MARK: - Life

    /// The profile on screen, or nil for none. Its saved list is there at once, the service's follows.
    func activate(_ identity: CacheIdentity?) {
        guard DiscoveryStore.isSupported, identity != self.identity else { return }
        reset()
        self.identity = identity
        guard let identity else { return }
        if let saved = cache.watchlist(identity: identity) {
            isOffered = true
            listed = saved.items
            show()
        }
        refresh()
    }

    private func reset() {
        generation += 1
        loading?.cancel()
        loading = nil
        writers.values.forEach { $0.cancel() }
        writers = [:]
        wishes = [:]
        listed = []
        row = nil
        isOffered = false
        refreshedAt = nil
        holders = []
        isLookedAt = false
        identity = nil
    }

    /// The profile is signed out. Its saved copy goes with the service's other pages (`DiscoveryStore.forget`).
    func forget(_ identity: CacheIdentity) {
        if identity == self.identity { reset() }
    }

    func forgetServer(_ serverID: String) {
        if identity?.serverID == serverID { reset() }
    }

    /// Another address is another service with lists of its own.
    func addressChanged(serverID: String) {
        guard let identity, identity.serverID == serverID else { return }
        reset()
        activate(identity)
    }

    // MARK: - Reading

    func refreshIfStale() {
        if let refreshedAt, now().timeIntervalSince(refreshedAt) < Self.staleAfter { return }
        refresh()
    }

    @discardableResult
    func refresh() -> Task<Void, Never>? {
        guard let identity else { return nil }
        if let loading { return loading }
        let mine = generation
        let task = Task {
            let before = changes
            var found: Result<DiscoveryWatchlist, Error>
            do { found = .success(try await service.watchlist(for: identity)) } catch { found = .failure(error) }
            guard mine == generation else { return }
            loading = nil
            switch found {
            case .success(let list):
                isOffered = true
                refreshedAt = now()
                // Asked before a change went through, so it may not have it. Asked again once all have.
                guard before == changes, writers.isEmpty else {
                    if writers.isEmpty { refresh() }
                    return
                }
                listed = list.items
                save()
                show()
            case .failure(let error):
                if Self.isTooOld(error) { withdraw() }
            }
        }
        loading = task
        return task
    }

    /// The service has no watchlists, so there is none anywhere.
    private func withdraw() {
        guard let identity else { return }
        isOffered = false
        listed = []
        wishes = [:]
        refreshedAt = now()
        cache.evictWatchlist(identity: identity)
        show()
    }

    /// 404 for the list itself, or a method it does not know. The address has said before that it is the
    /// discovery service.
    private static func isTooOld(_ error: Error, isWrite: Bool = false) -> Bool {
        guard case APIError.httpError(let code, _) = error else { return false }
        return code == 405 || (!isWrite && code == 404)
    }

    private func save() {
        guard let identity else { return }
        cache.setWatchlist(DiscoveryWatchlist(items: listed), identity: identity)
    }

    // MARK: - Adding and removing

    func toggle(_ title: WatchlistTitle, for identity: CacheIdentity?) {
        set(!contains(title, for: identity), title, for: identity)
    }

    func set(_ isOn: Bool, _ title: WatchlistTitle, for identity: CacheIdentity?) {
        guard isOffered(for: identity), let identity else { return }
        let key = key(of: title)
        orders += 1
        wishes[key] = Wish(isOn: isOn, item: title.item, order: orders)
        show()
        guard writers[key] == nil else { return }
        let mine = generation
        writers[key] = Task { await write(key, for: identity, mine) }
    }

    /// One request at a time per title. What was chosen meanwhile goes out next, unless it is how things
    /// already are.
    private func write(_ key: String, for identity: CacheIdentity, _ mine: Int) async {
        while mine == generation, let wish = wishes[key], wish.isOn != isListed(key) {
            do {
                try await service.setOnWatchlist(wish.isOn, key, for: identity)
                guard mine == generation else { return }
                changes += 1
                if wish.isOn { listed.insert(wish.item, at: 0) } else { listed.removeAll { $0.key == key } }
                save()
            } catch {
                guard mine == generation else { return }
                // It may have got there all the same.
                changes += 1
                if Self.isTooOld(error, isWrite: true) {
                    writers[key] = nil
                    return withdraw()
                }
                LogTap.shared.note("[Watchlist] not saved (\(DiscoveryStore.describe(error)))")
                if wishes[key]?.isOn == wish.isOn { say(String(localized: "watchlist.notSaved")) }
                wishes[key] = nil
                if !wish.isOn { show(returning: key) }
            }
        }
        guard mine == generation else { return }
        wishes[key] = nil
        writers[key] = nil
        show()
        // What the service has on a new title, and what became of a change that failed.
        if writers.isEmpty { refresh() }
    }

    // MARK: - The row

    /// Nobody's focus is moved by what arrives: while it is in the row, titles only leave it. One whose
    /// removal was refused comes back to its place.
    func hold(_ isHeld: Bool, by page: String) {
        let wasHeld = !holders.isEmpty
        if isHeld { holders.insert(page) } else { holders.remove(page) }
        if wasHeld, holders.isEmpty { show() }
    }

    private var wanted: [DiscoveryItem] {
        let new = wishes.filter { $0.value.isOn && !isListed($0.key) }.values.sorted { $0.order > $1.order }
        return new.map(\.item) + listed.filter { wishes[$0.key]?.isOn != false }
    }

    private func show(returning: String? = nil) {
        guard let identity else { return }
        var items = wanted
        if let row {
            if !holders.isEmpty, !row.entries.isEmpty {
                let next = Dictionary(items.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
                let order = items.map(\.key)
                items = row.entries.compactMap { next[$0.id] }
                if let returning, let item = next[returning], !items.contains(where: { $0.key == returning }) {
                    let before = Set(order.prefix { $0 != returning })
                    items.insert(item, at: items.lastIndex { before.contains($0.key) }.map { $0 + 1 } ?? 0)
                }
            }
            row.show(items)
        } else {
            row = DiscoveryShelf(id: "watchlist", items: items, serverID: identity.serverID)
        }
        if isLookedAt { Task { await fillIn() } }
    }

    /// The library's own copies of the titles in it, with what the viewer has watched.
    func fillIn() async {
        isLookedAt = true
        guard let row, let identity else { return }
        await row.fillIn(revision: marks + service.libraryRevision) { ids in
            // The ids stand in the address, which can only be so long.
            var found: [JellyfinItem] = []
            for start in stride(from: 0, to: ids.count, by: 50) {
                let part = Array(ids[start..<min(start + 50, ids.count)])
                guard let copies = await service.libraryCopies(of: part, for: identity) else { return nil }
                found += copies
            }
            return found
        }
    }

    /// Something was watched or made a favorite.
    func marksDidChange() {
        marks += 1
        if isLookedAt { Task { await fillIn() } }
    }
}
