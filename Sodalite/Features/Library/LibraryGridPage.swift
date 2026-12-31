#if !os(macOS)
import SwiftUI

/// The full grid, opened on a type and maybe a genre.
struct LibraryGridRef: Identifiable, Hashable {
    let tab: BrowseTab
    var genre: String?
    /// For this visit only: a row's See All opens in the row's own order.
    var sort: LibrarySort?
    /// See `LibraryGridOpening`.
    var filters: LibraryFilterSelection?
    var watch = WatchStatusFilter.all
    var studios: [String] = []

    var id: Self { self }

    /// The full grid a row or one of its tiles opens, with what it stands for already set in the bar.
    static func behind(_ kind: LibraryShelf.Kind, tile: String?, studios: [String] = []) -> LibraryGridRef {
        var ref = LibraryGridRef(tab: .library, sort: LibraryShelf.sort(for: kind), filters: LibraryFilterSelection())
        switch kind {
        case .recentlyAdded, .collections: break
        case .genres: ref.filters?.genres = tile.map { [$0] } ?? []
        case .notWatched: ref.watch = .unwatched
        case .favorites: ref.filters?.states = [.favorites]
        case .decades: ref.filters?.years = tile.flatMap { Int($0) }.map(LibraryFilterSelection.years(ofDecade:)) ?? []
        case .studios:
            ref.filters?.studios = tile.map { [$0] } ?? []
            ref.studios = studios
        }
        return ref
    }
}

/// The rows only a genre's page has.
enum GenrePageRows {
    /// The order the full grid opens in, or nil for a row the service keeps a list of its own for.
    static func gridSort(for rowID: String) -> LibrarySort? {
        switch rowID {
        case "best": LibrarySort(key: .rating, descending: true)
        case "newest": LibrarySort(key: .releaseDate, descending: true)
        default: nil
        }
    }
}

/// The library's one grid with the filter bar, over every combined server.
struct LibraryGridPage: View {
    let ref: LibraryGridRef
    var isTabRoot = false

    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies

    var body: some View {
        let sources = dependencies.homeSources(activeUserID: appState.activeUser?.id ?? "")
        FilteredGridView(
            title: ref.tab.title,
            query: ItemQuery(
                includeItemTypes: ref.tab.itemTypes,
                sortBy: "SortName",
                sortOrder: "Ascending",
                limit: 50,
                fields: JellyfinEndpoint.homeRowFields
            ),
            cacheScope: HomeViewModel.feedIdentity(sources: sources, active: appState.cacheIdentity).map {
                FilterCacheScope(key: FilterCacheKey.Home.row(ref.tab.rowKey), identity: $0)
            },
            sortScope: appState.profileKey.map { LibrarySortScope.homeRow(ref.tab.rowKey, scope: $0.storageScope) },
            sources: sources.count > 1 ? sources : nil,
            isTabRoot: isTabRoot,
            showsWatchFilter: false,
            opening: LibraryGridOpening(
                tab: ref.tab, genre: ref.genre, sort: ref.sort, filters: ref.filters, watch: ref.watch,
                studios: ref.studios)
        )
    }
}

/// Every collection of every combined server, by name.
struct CollectionsGridPage: View {
    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies

    var body: some View {
        let sources = dependencies.homeSources(activeUserID: appState.activeUser?.id ?? "")
        FilteredGridView(
            title: LibraryShelf.Kind.collections.title,
            query: ItemQuery(
                includeItemTypes: [.boxSet], sortBy: "SortName", sortOrder: "Ascending", limit: 50,
                fields: JellyfinEndpoint.homeRowFields),
            cacheScope: HomeViewModel.feedIdentity(sources: sources, active: appState.cacheIdentity).map {
                FilterCacheScope(key: FilterCacheKey.Home.row("collections"), identity: $0)
            },
            sources: sources.count > 1 ? sources : nil,
            showsWatchFilter: false)
    }
}
#endif
