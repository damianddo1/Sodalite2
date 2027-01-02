import Foundation
import Observation

/// What the Library page shows: the viewer's own titles, always in the same order of rows, from Jellyfin
/// alone and over every combined server.
///
/// `rows` is what is on screen and `fresh` what the servers said last. The two only meet while nobody is
/// looking for something in the page, so nothing ever moves under the focus.
@MainActor @Observable
final class LibraryShelf {
    /// The rows in their order. The Watchlist is not Jellyfin's: `CardRowsPage` puts it after `recentlyAdded`.
    nonisolated enum Kind: String, Codable, CaseIterable, Sendable {
        case recentlyAdded, collections, genres, notWatched, favorites, decades, studios

        var title: String {
            switch self {
            case .recentlyAdded: String(localized: "browse.row.recentlyAdded")
            case .collections: String(localized: "browse.row.collections")
            case .genres: String(localized: "library.filter.group.genres")
            case .notWatched: String(localized: "browse.row.notWatched")
            case .favorites: String(localized: "library.filter.favorites")
            case .decades: String(localized: "browse.row.decades")
            case .studios: String(localized: "browse.row.studios")
            }
        }

        /// The rows of tiles are all worked out from one list of everything there is.
        var isFromIndex: Bool { self == .genres || self == .decades || self == .studios }
    }

    nonisolated struct Tile: Codable, Identifiable, Sendable {
        /// The genre's or studio's name, or the decade's first year.
        let id: String
        /// A title to picture it, or for a studio the studio itself with its own pictures.
        var art: JellyfinItem?
    }

    nonisolated struct Row: Codable, Identifiable, Sendable {
        let kind: Kind
        var items: [JellyfinItem] = []
        var tiles: [Tile] = []
        var id: Kind { kind }
        var isEmpty: Bool { items.isEmpty && tiles.isEmpty }
    }

    enum State: Equatable { case idle, loading, loaded, failed }

    static let rowLength = 20
    static let mostStudios = 20
    static let fewestStudioTitles = 5
    /// More than a row holds, for the rows that leave some of what they get out.
    static let readsAhead = 60
    static let indexPage = 500
    /// Later than this after the rows below it, a row waits for the next visit instead of pushing in.
    static let grace: Duration = .seconds(3)
    /// A visit after this long asks again although nothing is known to have changed.
    static let staleAfter: TimeInterval = 5 * 60
    /// Genres, decades and studios need the whole library read, and hardly ever change.
    static let indexStaleAfter: TimeInterval = 60 * 60

    private(set) var state = State.idle
    private(set) var rows: [Row] = []

    /// Jellyfin answered, and there is nothing in the library.
    var hasNothing: Bool { state == .loaded && rows.isEmpty }

    /// Asked for by hand: everything is read again.
    func lookAgain(in sources: [HomeSource]) async {
        askedAt = nil
        indexedAt = nil
        await refresh(from: sources)
    }

    @ObservationIgnored private var fresh: [Kind: Row] = [:]
    @ObservationIgnored private var identity: CacheIdentity?
    @ObservationIgnored private var askedAt: Date?
    @ObservationIgnored private var indexedAt: Date?
    /// A title was watched or made a favorite since the rows were asked for.
    @ObservationIgnored private var hasChanges = false
    /// The viewer has gone into the page on this visit, so its rows stay as they are.
    @ObservationIgnored private(set) var isHeld = false
    @ObservationIgnored private let cache: FilterCache
    @ObservationIgnored private let now: () -> Date

    init(cache: FilterCache = .shared, now: @escaping () -> Date = Date.init) {
        self.cache = cache
        self.now = now
    }

    // MARK: - Life of the page

    /// The rows this person saw last, before anything is asked. Read off the disk away from the main thread.
    func restore(for identity: CacheIdentity) async {
        guard self.identity != identity else { return }
        self.identity = identity
        rows = []
        fresh = [:]
        askedAt = nil
        indexedAt = nil
        state = .idle
        let cache = cache
        let saved = await Task.detached { cache.libraryShelf(identity: identity) }.value
        guard self.identity == identity, rows.isEmpty, let saved, !saved.isEmpty else { return }
        fresh = Dictionary(saved.map { ($0.kind, $0) }, uniquingKeysWith: { first, _ in first })
        rows = saved
        state = .loaded
    }

    /// The focus went into the page.
    func hold() { isHeld = true }

    /// The page is out of sight: it takes what has arrived in the meantime.
    func release() {
        isHeld = false
        settle()
    }

    func noteChange() { hasChanges = true }

    private var isStale: Bool {
        guard let askedAt else { return true }
        return hasChanges || state == .failed || now().timeIntervalSince(askedAt) > Self.staleAfter
    }

    private func settle() {
        guard !isHeld else { return }
        let next = Self.ordered(fresh)
        if !next.isEmpty, next != rows { rows = next }
    }

    private static func ordered(_ known: [Kind: Row]) -> [Row] {
        Kind.allCases.compactMap { known[$0] }.filter { !$0.isEmpty }
    }

    // MARK: - Loading

    /// Asks for every row where that is due. Each has its own request, so a slow or failed one keeps
    /// nothing else back.
    func refresh(from sources: [HomeSource]) async {
        guard state != .loading, !sources.isEmpty, isStale, let asked = identity else { return }
        let isFirst = rows.isEmpty
        if isFirst { state = .loading }
        let marksAreOld = hasChanges
        hasChanges = false
        let started = now()
        let needsIndex = indexedAt.map { started.timeIntervalSince($0) > Self.indexStaleAfter } ?? true

        var answered: Set<Kind> = [], failed: Set<Kind> = []
        if !needsIndex { answered.formUnion(Kind.allCases.filter(\.isFromIndex)) }
        var skipped: Set<Kind> = []
        var timer: Task<Void, Never>?
        defer { timer?.cancel() }

        /// On a first visit the rows come in from the top, each at the end of what is there.
        func appendWhatIsReady() {
            guard isFirst, identity == asked else { return }
            var next: [Row] = []
            for kind in Kind.allCases where !skipped.contains(kind) {
                guard answered.contains(kind) || failed.contains(kind) else { break }
                if let row = fresh[kind], !row.isEmpty { next.append(row) }
            }
            guard next.count > rows.count, Array(next.prefix(rows.count)) == rows else { return }
            rows = next
            state = .loaded
        }

        /// Something below is ready and this has kept it waiting long enough.
        func skipWhatIsLate() {
            let known = answered.union(failed)
            guard let last = Kind.allCases.last(where: known.contains) else { return }
            for kind in Kind.allCases.prefix(while: { $0 != last }) where !known.contains(kind) { skipped.insert(kind) }
            appendWhatIsReady()
        }

        func arrived(_ found: [Row]?, for kinds: [Kind]) {
            guard identity == asked else { return }
            if let found {
                for row in found { fresh[row.kind] = row }
                answered.formUnion(kinds)
            } else {
                failed.formUnion(kinds)
            }
            appendWhatIsReady()
            guard isFirst else { return }
            timer?.cancel()
            timer = Task {
                try? await Task.sleep(for: Self.grace)
                if !Task.isCancelled { skipWhatIsLate() }
            }
        }

        await withTaskGroup(of: ([Kind], [Row]?).self) { group in
            // The first screen's own requests go out ahead of the rest.
            for kind in [Kind.recentlyAdded, .collections] {
                group.addTask { ([kind], await Self.titles(kind, from: sources).map { [$0] }) }
            }
            var later: [@MainActor @Sendable () async -> ([Kind], [Row]?)] = [
                { ([.notWatched], await Self.titles(.notWatched, from: sources).map { [$0] }) },
                { ([.favorites], await Self.titles(.favorites, from: sources).map { [$0] }) },
            ]
            if needsIndex {
                let logos = fresh[.studios]?.tiles ?? []
                later.insert({
                    let kinds = Kind.allCases.filter(\.isFromIndex)
                    guard let index = await Self.index(from: sources) else { return (kinds, nil) }
                    return (kinds, [
                        Row(kind: .genres, tiles: Self.genres(in: index)),
                        Row(kind: .decades, tiles: Self.decades(in: index)),
                        await Self.studios(in: index, known: logos, from: sources),
                    ])
                }, at: 0)
            }
            var sent = false
            for await (kinds, found) in group {
                arrived(found, for: kinds)
                if !sent {
                    sent = true
                    for work in later { group.addTask { await work() } }
                }
            }
        }
        guard identity == asked else { return }
        guard !Task.isCancelled else {
            hasChanges = hasChanges || marksAreOld
            if state == .loading { state = .idle }
            return
        }
        if answered.isEmpty, isFirst {
            state = .failed
            return
        }
        // What failed keeps what it had and is asked for again on the next visit.
        askedAt = failed.isEmpty ? started : nil
        if needsIndex, answered.contains(.genres) { indexedAt = started }
        state = .loaded
        if isFirst { appendWhatIsReady() } else { settle() }
        let known = Self.ordered(fresh)
        if !known.isEmpty { cache.setLibraryShelf(known, identity: asked) }
        if marksAreOld { await refreshMarks(from: sources) }
    }

    /// The watched and favorite marks of the cards on screen, in place: no card comes, goes or moves.
    func refreshMarks(from sources: [HomeSource]) async {
        let shown = rows.flatMap(\.items)
        var marks: [String: UserItemData] = [:]
        for source in sources {
            let ids = Array(Set(shown.filter { $0.serverID == source.serverID || ($0.serverID == nil && source.isActive) }.map(\.id)))
            for start in stride(from: 0, to: ids.count, by: 50) {
                let query = ItemQuery(ids: Array(ids[start..<min(start + 50, ids.count)]), fields: "")
                guard let answer = try? await source.libraryService.getItems(userID: source.userID, query: query) else { continue }
                for item in answer.items { marks["\(source.serverID)/\(item.id)"] = item.userData }
            }
        }
        guard !marks.isEmpty else { return }
        let active = sources.first(where: \.isActive)?.serverID ?? ""
        func marked(_ row: Row) -> Row {
            var row = row
            for index in row.items.indices {
                let item = row.items[index]
                if let data = marks["\(item.serverID ?? active)/\(item.id)"] { row.items[index].userData = data }
            }
            return row
        }
        let next = rows.map(marked)
        if next != rows { rows = next }
    }

    // MARK: - Rows of titles

    static func sort(for kind: Kind) -> LibrarySort {
        switch kind {
        case .recentlyAdded: LibrarySort(key: .dateAdded, descending: true)
        case .notWatched: LibrarySort(key: .rating, descending: true)
        default: .default
        }
    }

    static func query(for kind: Kind) -> ItemQuery {
        var query = ItemQuery(
            includeItemTypes: kind == .collections ? [.boxSet] : [.movie, .series], limit: rowLength,
            fields: JellyfinEndpoint.homeRowFields)
        switch kind {
        case .collections:
            query.limit = readsAhead
            query.fields += ",ChildCount"
        case .notWatched:
            query.limit = readsAhead
            query.filters = ["IsUnplayed"]
            query.fields += ",RecursiveItemCount"
        case .favorites: query.filters = ["IsFavorite"]
        default: break
        }
        return sort(for: kind).applied(to: query)
    }

    /// Nil when the server did not answer.
    private static func titles(_ kind: Kind, from sources: [HomeSource]) async -> Row? {
        let query = query(for: kind)
        async let started = kind == .notWatched ? startedSeries(from: sources) : []
        let grid = MergedGridState()
        let outcome = await grid.load(
            sources: MergedPager.sources(from: sources, query: query), sort: sort(for: kind),
            pageSize: query.limit ?? rowLength)
        guard outcome != .failed else { return nil }
        let shows = await started
        let kept = grid.items.filter { item in
            switch kind {
            case .collections: item.childCount != 0
            case .notWatched: isUntouched(item) && !shows.contains(item.id)
            default: true
            }
        }
        return Row(kind: kind, items: Array(kept.prefix(rowLength)))
    }

    /// Rated, and nothing of it seen. The server's "unplayed" also has films and shows that were begun.
    static func isUntouched(_ item: JellyfinItem) -> Bool {
        guard let rating = item.communityRating, rating > 0 else { return false }
        guard let marks = item.userData else { return true }
        if marks.played == true || (marks.playbackPositionTicks ?? 0) > 0 || (marks.playedPercentage ?? 0) > 0 { return false }
        if let all = item.recursiveItemCount, all > 0, let left = marks.unplayedItemCount { return left >= all }
        return true
    }

    /// Shows with an episode that was only begun: the show itself does not say so.
    private static func startedSeries(from sources: [HomeSource]) async -> Set<String> {
        var shows: Set<String> = []
        for source in sources {
            let answer = try? await source.libraryService.getResumeItems(userID: source.userID, mediaType: "Video", limit: 100)
            shows.formUnion(answer?.items.compactMap(\.seriesId) ?? [])
        }
        return shows
    }

    // MARK: - Rows of tiles

    /// Every film and show with no more than a tile needs, the same title on two servers once.
    private static func index(from sources: [HomeSource]) async -> [JellyfinItem]? {
        var all: [JellyfinItem] = [], seen: Set<String> = []
        for source in sources {
            let run: @MainActor @Sendable () async -> [JellyfinItem]? = { await everything(on: source) }
            let found = source.isActive ? await run() : await Deadline.race(.seconds(20)) { await run() } ?? nil
            guard let found else {
                if source.isActive { return nil }
                continue
            }
            for item in found {
                if let key = HomeMerger.dedupeKey(item), !seen.insert(key).inserted { continue }
                all.append(item)
            }
        }
        return all
    }

    private static func everything(on source: HomeSource) async -> [JellyfinItem]? {
        var found: [JellyfinItem] = []
        while true {
            let query = ItemQuery(
                includeItemTypes: [.movie, .series], sortBy: "SortName", sortOrder: "Ascending", limit: indexPage,
                startIndex: found.count, fields: "Genres,Studios,ProviderIds")
            guard let page = try? await source.libraryService.getItems(userID: source.userID, query: query) else { return nil }
            found += page.items.map { item in
                var item = item
                if item.serverID == nil { item.serverID = source.serverID }
                return item
            }
            if page.items.isEmpty || found.count >= page.totalRecordCount { return found }
        }
    }

    /// The best rated title with a wide picture that no tile before it has, else the best one.
    private static func picture(for titles: [JellyfinItem], used: inout Set<String>) -> JellyfinItem? {
        let pictured = titles.filter { $0.backdropImageTags?.isEmpty == false }
        let best = (pictured.isEmpty ? titles : pictured).sorted {
            ($0.communityRating ?? 0, $1.id) > ($1.communityRating ?? 0, $0.id)
        }
        guard let pick = best.first(where: { !used.contains($0.originKey) }) ?? best.first else { return nil }
        used.insert(pick.originKey)
        return slim(pick)
    }

    /// Only what draws a tile is kept, and saved.
    private static func slim(_ item: JellyfinItem) -> JellyfinItem {
        var item = item
        item.userData = nil
        item.overview = nil
        return item
    }

    private static func tiles(_ groups: [(id: String, titles: [JellyfinItem])]) -> [Tile] {
        var used: Set<String> = []
        return groups.map { Tile(id: $0.id, art: picture(for: $0.titles, used: &used)) }
    }

    /// Titles by a name, which servers may write in different cases. The first way is the one shown.
    private static func grouped(
        _ titles: [JellyfinItem], by names: (JellyfinItem) -> [String]
    ) -> [(id: String, titles: [JellyfinItem])] {
        var order: [String] = [], shown: [String: String] = [:], groups: [String: [JellyfinItem]] = [:]
        for item in titles {
            for (key, name) in Dictionary(names(item).map { ($0.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
            where !key.trimmingCharacters(in: .whitespaces).isEmpty {
                if groups[key] == nil {
                    order.append(key)
                    shown[key] = name
                }
                groups[key, default: []].append(item)
            }
        }
        return order.map { (shown[$0] ?? $0, groups[$0] ?? []) }
    }

    static func genres(in index: [JellyfinItem]) -> [Tile] {
        tiles(grouped(index) { $0.genres ?? [] }.sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending })
    }

    static func decades(in index: [JellyfinItem]) -> [Tile] {
        let years = LibraryFilterSelection.decades(in: index.compactMap(\.productionYear))
        return tiles(years.map { decade in
            (String(decade), index.filter { $0.productionYear.map { $0 / 10 * 10 } == decade })
        })
    }

    static func studioNames(in index: [JellyfinItem]) -> [(id: String, titles: [JellyfinItem])] {
        let owned = grouped(index) { $0.studios?.map(\.name) ?? [] }.filter { $0.titles.count >= fewestStudioTitles }
        return Array(owned.sorted {
            $0.titles.count != $1.titles.count
                ? $0.titles.count > $1.titles.count : $0.id.localizedStandardCompare($1.id) == .orderedAscending
        }.prefix(mostStudios))
    }

    /// A studio's own pictures are asked for once; one that is known is not asked for again.
    private static func studios(in index: [JellyfinItem], known: [Tile], from sources: [HomeSource]) async -> Row {
        let groups = studioNames(in: index)
        var found = Dictionary(known.filter { $0.art != nil }.map { ($0.id, $0.art) }, uniquingKeysWith: { first, _ in first })
        await withTaskGroup(of: (String, JellyfinItem?).self) { group in
            var waiting = groups.filter { found[$0.id] == nil }.makeIterator()
            func askNext() {
                guard let studio = waiting.next() else { return }
                let home = sources.first { $0.serverID == studio.titles.first?.serverID } ?? sources.first
                guard let home else { return }
                group.addTask {
                    var art = try? await home.libraryService.getStudio(userID: home.userID, name: studio.id)
                    if art?.serverID == nil { art?.serverID = home.serverID }
                    return (studio.id, art)
                }
            }
            for _ in 0..<4 { askNext() }
            for await (name, art) in group {
                if let art { found[name] = art }
                askNext()
            }
        }
        return Row(kind: .studios, tiles: groups.map { Tile(id: $0.id, art: found[$0.id] ?? nil) })
    }
}

extension LibraryShelf.Tile: Equatable {}
extension LibraryShelf.Row: Equatable {}
