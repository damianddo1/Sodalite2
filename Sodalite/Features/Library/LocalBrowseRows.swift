import Foundation
import Observation

/// Movies, Shows and a genre's page from Jellyfin alone, for when the discovery service is off or
/// does not answer: genre tiles and a few plain rows, over every combined server.
@MainActor @Observable
final class LocalBrowseRows {
    enum State: Equatable {
        case idle, loading, loaded, failed
    }

    struct Genre: Identifiable {
        let name: String
        let art: JellyfinItem?
        var id: String { name }
    }

    struct Row: Identifiable {
        enum Kind: Hashable {
            case recentlyAdded, topRated, notWatched
            case genre(String)

            var title: String {
                switch self {
                case .recentlyAdded: String(localized: "browse.row.recentlyAdded")
                case .topRated: String(localized: "browse.row.topRated")
                case .notWatched: String(localized: "browse.row.notWatched")
                case .genre(let name): name
                }
            }
        }

        let kind: Kind
        let items: [JellyfinItem]
        var id: Kind { kind }

        /// What the full grid behind this row is sorted by.
        var sort: LibrarySort { LocalBrowseRows.sort(for: kind) }
    }

    static let rowLength = 20
    /// How many genres are looked into at most, and how many of them get a row.
    static let mostGenres = 24
    static let genreRows = 4

    private(set) var state = State.idle
    private(set) var genres: [Genre] = []
    private(set) var rows: [Row] = []

    /// Jellyfin answered, and there is nothing of this kind.
    var hasNothing: Bool { state == .loaded && rows.isEmpty && genres.isEmpty }

    static func sort(for kind: Row.Kind) -> LibrarySort {
        switch kind {
        case .recentlyAdded: LibrarySort(key: .dateAdded, descending: true)
        case .topRated, .notWatched, .genre: LibrarySort(key: .rating, descending: true)
        }
    }

    static func query(for kind: Row.Kind, type: ItemType, genre: String?) -> ItemQuery {
        var query = ItemQuery(includeItemTypes: [type], limit: rowLength, fields: JellyfinEndpoint.homeRowFields)
        query.genres = genre.map { [$0] }
        if case .genre(let name) = kind { query.genres = [name] }
        if kind == .notWatched { query.filters = ["IsUnplayed"] }
        return sort(for: kind).applied(to: query)
    }

    func load(type: ItemType, genre: String?, sources: [HomeSource]) async {
        guard state != .loading, !sources.isEmpty else { return }
        state = .loading
        var kinds: [Row.Kind] = [.recentlyAdded, .topRated]
        if genre != nil { kinds = [.topRated, .recentlyAdded, .notWatched] }

        // The plain rows first: they are one request each, and a page to look at.
        var hasAnswer = false
        var built: [Row] = []
        for kind in kinds {
            guard let items = await items(kind, type: type, genre: genre, sources: sources) else { continue }
            guard !Task.isCancelled else { return stop() }
            hasAnswer = true
            if !items.isEmpty { built.append(Row(kind: kind, items: items)) }
        }
        guard hasAnswer else {
            state = .failed
            return
        }
        guard genre == nil else {
            rows = built
            state = .loaded
            return
        }

        let found = await probeGenres(type: type, sources: sources)
        guard !Task.isCancelled else { return stop() }
        for tile in found.sorted(by: { $0.total > $1.total }).prefix(Self.genreRows) {
            let kind = Row.Kind.genre(tile.genre.name)
            if let items = await items(kind, type: type, genre: nil, sources: sources), !items.isEmpty {
                built.append(Row(kind: kind, items: items))
            }
            guard !Task.isCancelled else { return stop() }
        }
        // All at once, so nothing pushes in above a row that is being looked at.
        genres = found.map(\.genre)
        rows = built
        state = .loaded
    }

    private func stop() { state = .idle }

    private func items(
        _ kind: Row.Kind, type: ItemType, genre: String?, sources: [HomeSource]
    ) async -> [JellyfinItem]? {
        let query = Self.query(for: kind, type: type, genre: genre)
        let grid = MergedGridState()
        let outcome = await grid.load(
            sources: MergedPager.sources(from: sources, query: query),
            sort: Self.sort(for: kind), pageSize: Self.rowLength)
        return outcome == .failed ? nil : grid.items
    }

    private struct Probe: Sendable {
        let genre: Genre
        let total: Int
    }

    /// Every genre that has something of this type, in name order, with a title to picture it.
    private func probeGenres(type: ItemType, sources: [HomeSource]) async -> [Probe] {
        var owners: [(name: String, source: HomeSource)] = []
        var seen = Set<String>()
        for source in sources {
            let scope = FacetScope(parentID: nil, includeItemTypes: [type])
            let run: @MainActor @Sendable () async -> ServerFacets? = {
                try? await source.libraryService.getFilterFacets(userID: source.userID, scope: scope)
            }
            let facets = source.isActive ? await run() : await Deadline.race(.seconds(4)) { await run() } ?? nil
            for name in facets?.genres ?? [] where !name.isEmpty && seen.insert(name.lowercased()).inserted {
                owners.append((name, source))
            }
        }
        // The well-known genres win where a library has more than fit.
        let ordered = owners.filter { GenreFilter.isPrimary($0.name) } + owners.filter { !GenreFilter.isPrimary($0.name) }
        let fields = GenreTilePick.fields(JellyfinEndpoint.homeRowFields)
        let candidates = GenreTilePick.candidateCount
        var answers: [String: JellyfinItemsResponse] = [:]
        await withTaskGroup(of: (String, JellyfinItemsResponse?).self) { group in
            var waiting = ordered.prefix(Self.mostGenres).makeIterator()
            func askNext() {
                guard let (name, source) = waiting.next() else { return }
                group.addTask {
                    let query = ItemQuery(
                        includeItemTypes: [type], sortBy: "Random", limit: candidates,
                        genres: [name], fields: fields)
                    return (name, try? await source.libraryService.getItems(userID: source.userID, query: query))
                }
            }
            for _ in 0..<6 { askNext() }
            for await (name, answer) in group {
                answers[name] = answer
                askNext()
            }
        }
        let tags = answers.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { NamedItem(id: $0, name: $0) }
        let picks = GenreTilePick.pick(tags: tags, candidates: answers.mapValues(\.items))
        return tags.compactMap { tag in
            guard let pick = picks[tag.id] else { return nil }
            return Probe(genre: Genre(name: tag.name, art: pick), total: answers[tag.name]?.totalRecordCount ?? 0)
        }
    }
}
