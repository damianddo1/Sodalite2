#if os(tvOS)
import SwiftUI

/// The Library tab: what the viewer owns, always in the same order, on the rows Movies and Shows use.
/// Everything comes from Jellyfin but the Watchlist, which stands after Recently Added.
struct LibraryPage: View {
    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @Environment(\.shellPage) private var page
    @Environment(\.shellPaysLeadingInset) private var shellPaysLeading
    @Environment(\.scenePhase) private var scenePhase
    @ShellPageIsShown private var isShown

    @State private var shelf = LibraryShelf()
    @State private var item: JellyfinItem?
    @State private var grid: LibraryGridRef?
    @State private var collections: CollectionsRef?
    @State private var entry: DiscoveryEntry?
    @State private var watchlist: WatchlistRef?

    private struct CollectionsRef: Identifiable { let id = 0 }

    private var sources: [HomeSource] { dependencies.homeSources(activeUserID: appState.activeUser?.id ?? "") }
    private var identity: CacheIdentity? { HomeViewModel.feedIdentity(sources: sources, active: appState.cacheIdentity) }
    private var isCovered: Bool { item != nil || grid != nil || collections != nil || entry != nil || watchlist != nil }
    private var isEntered: Bool { isShown && (page?.isEntered ?? true) }

    /// Asked for once it is looked at; built ahead of that, it only shows what it knew.
    private struct Visit: Equatable {
        let identity: CacheIdentity?
        let isShown: Bool
        let isPrepared: Bool
    }

    var body: some View {
        rows
            .detailCover(item: $item) { DetailRouterView(item: $0) }
            .detailCover(item: $grid) { LibraryGridPage(ref: $0) }
            .detailCover(item: $collections) { _ in CollectionsGridPage() }
            .detailCover(item: $entry) { DiscoveryDestination(entry: $0) }
            .detailCover(item: $watchlist) { _ in WatchlistPage() }
            .task(id: Visit(identity: identity, isShown: isShown, isPrepared: page?.isPrepared ?? false)) {
                guard let identity, isShown || page?.isPrepared == true else { return }
                await shelf.restore(for: identity)
                guard isShown else {
                    // Once the page has faded, and not on a quick way back to it.
                    try? await Task.sleep(for: ShellPageReadiness.letsGoAfter)
                    if !Task.isCancelled { shelf.release() }
                    return
                }
                if isEntered { shelf.hold() }
                dependencies.watchlist.refreshIfStale()
                await shelf.refresh(from: sources)
            }
            .onChange(of: isEntered) { _, entered in if entered { shelf.hold() } }
            .onChange(of: isCovered) { _, covered in if !covered { update() } }
            .onChange(of: scenePhase) { _, phase in if phase == .active, isShown { update() } }
            .onReceive(NotificationCenter.default.publisher(for: .homePlayedDidChange)) { _ in noteChange() }
            .onReceive(NotificationCenter.default.publisher(for: .homeFavoritesDidChange)) { _ in noteChange() }
            .onReceive(NotificationCenter.default.publisher(for: .playbackProgressDidChange)) { _ in noteChange() }
    }

    private func noteChange() {
        shelf.noteChange()
        dependencies.watchlist.marksDidChange()
        if isShown, !isCovered { update() }
    }

    private func update() {
        let sources = sources
        Task { await shelf.refresh(from: sources) }
    }

    // MARK: - Contents

    private var rows: some View {
        let hasRows = shelf.state == .loaded
        return CardRowsPage(
            source: .shelf(hasRows ? shelf : nil),
            look: AnyHashable(hasRows ? "" : "\(shelf.state) \(LibraryRowsWaiting.trouble(appState))"),
            header: header,
            status: hasRows ? nil : AnyView(LibraryRowsWaiting(hasFailed: shelf.state == .failed) {
                await shelf.refresh(from: sources)
            })
        ) { choice in
            switch choice {
            case .item(let item): self.item = item
            case .shelf(.collections, _): collections = CollectionsRef()
            case .shelf(let kind, let tile): grid = Self.grid(for: kind, tile: tile, studios: studios)
            case .entry(let entry): self.entry = entry
            case .watchlist: watchlist = WatchlistRef()
            case .genre, .list, .libraryRow: break
            }
        }
        .equatable()
    }

    private var studios: [String] { shelf.rows.first { $0.kind == .studios }?.tiles.map(\.id) ?? [] }

    private var header: some View {
        PageEntryTile(title: "home.showAll", detail: Text(BrowseTab.library.showAllDetail), systemImage: "square.grid.3x3") {
            grid = LibraryGridRef(tab: .library)
        }
        .padding(.leading, LayoutMetrics.tv.rowLeading(shellPaysLeading: shellPaysLeading))
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .focusSection()
    }

    /// The full grid a row or one of its tiles opens, with what it stands for already set in the bar.
    static func grid(for kind: LibraryShelf.Kind, tile: String?, studios: [String] = []) -> LibraryGridRef {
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

/// Every collection of every combined server, by name.
private struct CollectionsGridPage: View {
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
