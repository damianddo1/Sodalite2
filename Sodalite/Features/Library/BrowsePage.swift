#if os(tvOS)
import SwiftUI

/// The full grid, opened on a type and maybe a genre.
struct LibraryGridRef: Identifiable, Hashable {
    let tab: BrowseTab
    var genre: String?
    /// For this visit only: a row's See All opens in the row's own order.
    var sort: LibrarySort?

    var id: Self { self }
}

/// Movies and Shows, and the page of one genre: ways in at the top, genres, then rows. The rows are
/// the discovery service's where it answers, and Jellyfin's own where it does not.
struct BrowsePage: View {
    let kind: DiscoveryStore.PageKind

    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @ShellPageIsShown private var pageIsShown
    @Environment(\.horizontalSizeClass) private var hSizeClass
    @Environment(\.shellPaysLeadingInset) private var shellPaysLeading

    @State private var local = LocalBrowseRows()
    /// Once Jellyfin's rows are up they stay for this visit: the service's would replace them under
    /// the viewer's focus.
    @State private var keepsLocal = false
    @State private var waitedLongEnough = false

    @State private var selected: DiscoveryEntry?
    @State private var item: JellyfinItem?
    @State private var list: DiscoveryListRef?
    @State private var genre: GenreRef?
    @State private var grid: LibraryGridRef?
    @State private var isPicking = false

    @AppStorage(MoviesRowsTrial.key) private var triesNewRows = false

    private struct GenreRef: Identifiable, Hashable {
        let name: String
        var id: String { name }
    }

    private var store: DiscoveryStore { dependencies.discoveryStore }
    private var type: DiscoveryItem.Kind { kind.type ?? .movie }
    private var tab: BrowseTab { type == .movie ? .movies : .shows }
    private var metrics: LayoutMetrics { LayoutMetrics.current(hSizeClass) }
    private var leading: CGFloat { metrics.rowLeading(shellPaysLeading: shellPaysLeading) }

    private var page: DiscoveryScreenPage? {
        keepsLocal ? nil : store.screenPage(kind, for: appState.cacheIdentity)
    }

    /// The service has said no, or is taking its time.
    private var needsLocal: Bool {
        page == nil && (waitedLongEnough || (store.hasFailed(kind) && !store.isLoading(kind)))
    }

    private var isCovered: Bool {
        selected != nil || item != nil || list != nil || genre != nil || grid != nil || isPicking
    }

    var body: some View {
        Group {
            if triesNewRows, kind == .movies {
                newRows
            } else {
                RowsPage {
                    header.titlePageSection(.hero)
                    if let page {
                        serviceRows(page)
                    } else {
                        localRows
                    }
                }
            }
        }
        .detailCover(item: $selected) { DiscoveryDestination(entry: $0) }
        .detailCover(item: $item) { DetailRouterView(item: $0) }
        .detailCover(item: $list) { DiscoveryGridView(list: $0) }
        .detailCover(item: $genre) { BrowsePage(kind: .genre(type, $0.name)) }
        .detailCover(item: $grid) { LibraryGridPage(ref: $0) }
        .fullScreenCover(isPresented: $isPicking) { HelpMePickView() }
        .modifier(DiscoveryPageUpkeep(kind: kind, isCovered: isCovered))
        .onChange(of: pageIsShown) { _, isShown in
            if isShown { keepsLocal = false }
        }
        .task(id: page == nil) {
            guard page == nil else { return }
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled { waitedLongEnough = true }
        }
        .task(id: needsLocal) {
            guard needsLocal, local.state != .loaded else { return }
            await loadLocal()
        }
    }

    private func loadLocal() async {
        await local.load(
            type: type == .movie ? .movie : .series, genre: kind.genre,
            sources: dependencies.homeSources(activeUserID: appState.activeUser?.id ?? ""))
        if local.state == .loaded, page == nil { keepsLocal = true }
    }

    // MARK: - The top

    /// Only where the service is answering, and not again inside a genre.
    private var picksForYou: Bool { kind.genre == nil && page != nil && !store.hasFailed(kind) }

    private var header: some View {
        VStack(alignment: .leading, spacing: 22) {
            if let genre = kind.genre {
                Text(verbatim: genre)
                    .font(AppType.pageTitle)
                    .tracking(AppType.pageTitleTracking)
                    .foregroundStyle(.white)
            }
            HStack(spacing: 28) {
                PageEntryTile(title: "home.showAll", detail: Text(tab.showAllDetail), systemImage: "square.grid.3x3") {
                    grid = LibraryGridRef(tab: tab, genre: kind.genre)
                }
                if picksForYou {
                    HelpMePickTile { isPicking = true }
                }
            }
        }
        .padding(.leading, leading)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .focusSection()
    }

    // MARK: - The new rows

    private var newRows: some View {
        let hasRows = page != nil || local.state == .loaded
        return CardRowsPage(
            source: page.map { .service($0) } ?? .library(hasRows ? local : nil),
            look: AnyHashable([picksForYou ? "picks" : "", hasRows ? "" : "\(local.state)"]),
            header: header,
            status: hasRows ? nil : AnyView(localRows)
        ) { choice in
            switch choice {
            case .entry(let entry): selected = entry
            case .item(let item): self.item = item
            case .genre(let name): genre = GenreRef(name: name)
            case .list(let id, let title): open(DiscoveryListRef(id: id, title: title, type: kind.type, genre: kind.genre))
            case .libraryRow(let row): showAll(row)
            }
        }
        .equatable()
    }

    // MARK: - The service's rows

    private func serviceRows(_ page: DiscoveryScreenPage) -> some View {
        ForEach(page.rows) { shelf in
            if let row = shelf.row {
                DiscoveryRowView(
                    shelf: shelf, row: row,
                    onSelect: { selected = $0 },
                    onOpenList: { open($0) },
                    page: kind,
                    onOpenGenre: { genre = GenreRef(name: $0) }
                )
                .drawnNearScreen()
            }
        }
    }

    /// Two rows of a genre's page exist only there, so their full list is the library's own grid.
    private func open(_ ref: DiscoveryListRef) {
        guard let genre = kind.genre, let order = GenrePageRows.gridSort(for: ref.id) else {
            list = ref
            return
        }
        grid = LibraryGridRef(tab: tab, genre: genre, sort: order)
    }

    // MARK: - Jellyfin's rows

    @ViewBuilder
    private var localRows: some View {
        switch local.state {
        case .loaded:
            if !local.genres.isEmpty {
                genreTiles
            }
            ForEach(local.rows) { row in
                HorizontalMediaRow(
                    title: "browse.row.topRated",
                    verbatimTitle: row.kind.title,
                    items: row.items,
                    imageURLProvider: { dependencies.jellyfinImageService.posterURL(for: $0) },
                    onItemSelected: { item = $0 },
                    onShowAll: row.items.count < LocalBrowseRows.rowLength ? nil : { showAll(row) }
                )
                .drawnNearScreen()
            }
        case .failed:
            ServerUnreachableView(
                state: appState.serverReachability.blockingState(hasContent: false, loadFailedEntirely: true) ?? .unreachable,
                serverName: appState.activeServer?.name ?? "",
                onAddExternalAddress: nil,
                onRetry: {
                    await dependencies.retryAfterFailure()
                    await loadLocal()
                },
                onOpenDownloads: dependencies.downloadStore.items.isEmpty ? nil : { appState.requestedTab = .downloads }
            )
            .frame(maxWidth: .infinity, minHeight: 500)
        case .idle, .loading:
            NexusLoader(.page).frame(maxWidth: .infinity, minHeight: 500)
        }
    }

    private var genreTiles: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("library.filter.group.genres")
                .rowTitleStyle()
                .padding(.leading, leading)
            RowScrollView(leading: leading, trailing: metrics.rowInset, vertical: metrics.rowVerticalPadding) {
                LazyHStack(spacing: metrics.itemSpacing) {
                    ForEach(local.genres) { tile in
                        ArtworkTile(
                            title: tile.name,
                            artworkURL: tile.art.flatMap {
                                dependencies.jellyfinImageService.backdropURL(for: $0, maxWidth: ImageWidth.wideCard)
                                    ?? dependencies.jellyfinImageService.posterURL(for: $0, maxWidth: ImageWidth.wideCard)
                            },
                            size: metrics.tileSize(cardScale: dependencies.appearancePreferences.cardScale)
                        ) {
                            genre = GenreRef(name: tile.name)
                        } fallback: {
                            ArtworkTileSurface()
                        }
                    }
                }
            }
            .focusSection()
        }
    }

    private func showAll(_ row: LocalBrowseRows.Row) {
        var genre = kind.genre
        if case .genre(let name) = row.kind { genre = name }
        grid = LibraryGridRef(tab: tab, genre: genre, sort: row.sort)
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
            opening: LibraryGridOpening(tab: ref.tab, genre: ref.genre, sort: ref.sort)
        )
    }
}
#endif
