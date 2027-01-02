#if os(iOS)
import SwiftUI

/// Movies and Shows, and the page of one genre, on the iPhone. The rows are the discovery service's where it
/// answers, and Jellyfin's own where it does not, by the same rules as on Apple TV (`BrowsePage`).
struct PhoneBrowsePage: View {
    let kind: DiscoveryStore.PageKind

    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @Environment(\.phoneSharedPlaces) private var places
    @ShellPageIsShown private var isShown

    @State private var local = LocalBrowseRows()
    /// Once Jellyfin's rows are up they stay for this visit.
    @State private var keepsLocal = false
    @State private var waitedLongEnough = false

    @State private var selected: DiscoveryEntry?
    @State private var item: JellyfinItem?
    @State private var list: DiscoveryListRef?
    @State private var genre: GenreRef?
    @State private var grid: LibraryGridRef?
    @State private var pick: PhonePickRef?

    private struct GenreRef: Identifiable, Hashable {
        let name: String
        var id: String { name }
    }

    private var store: DiscoveryStore { dependencies.discoveryStore }
    private var type: DiscoveryItem.Kind { kind.type ?? .movie }
    private var tab: BrowseTab { type == .movie ? .movies : .shows }
    private var page: DiscoveryScreenPage? {
        keepsLocal ? nil : store.screenPage(kind, for: appState.cacheIdentity)
    }
    /// The service has said no, or is taking its time.
    private var needsLocal: Bool {
        isShown && page == nil && (waitedLongEnough || (store.hasFailed(kind) && !store.isLoading(kind)))
    }
    private var isCovered: Bool {
        selected != nil || item != nil || list != nil || genre != nil || grid != nil || pick != nil
    }
    /// Only where the service is answering, and not again inside a genre.
    private var picksForYou: Bool { kind.genre == nil && page != nil && !store.hasFailed(kind) }

    var body: some View {
        rows
            .detailCover(item: $selected) { DiscoveryDestination(entry: $0) }
            .detailCover(item: $item) { DetailRouterView(item: $0) }
            .detailCover(item: $list) { DiscoveryGridView(list: $0) }
            .detailCover(item: $genre) { PhoneBrowsePage(kind: .genre(type, $0.name)) }
            .detailCover(item: $grid) { LibraryGridPage(ref: $0) }
            .detailCover(item: $pick) { _ in PhonePickPage() }
            .hidesToolbarBackground()
            .modifier(DiscoveryPageUpkeep(kind: kind, isCovered: isCovered))
            .onChange(of: isShown) { _, isShown in
                if isShown { keepsLocal = false }
            }
            .task(id: page == nil && isShown) {
                guard page == nil, isShown else { return }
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

    private var rows: some View {
        let hasRows = page != nil || (local.state == .loaded && !local.hasNothing)
        return PhoneRowsPage(
            source: page.map { .service($0) } ?? .library(hasRows ? local : nil),
            look: AnyHashable([picksForYou ? "picks" : "", hasRows ? "" : "\(local.state)"]),
            isInFront: isShown,
            shared: kind.genre != nil ? nil : type == .movie ? places?.movies : places?.shows,
            status: hasRows ? nil : AnyView(
                PhoneRowsWaiting(hasFailed: local.state == .failed, hasNothing: local.hasNothing) { await loadLocal() })
        ) { choice in
            switch choice {
            case .entry(let entry): selected = entry
            case .item(let item): self.item = item
            case .genre(let name): genre = GenreRef(name: name)
            case .list(let id, let title): open(DiscoveryListRef(id: id, title: title, type: kind.type, genre: kind.genre))
            case .libraryRow(let row): showAll(row)
            case .shelf, .watchlist: break
            }
        } top: { space, metrics in
            VStack(alignment: .leading, spacing: 14) {
                if let genre = kind.genre {
                    Text(verbatim: genre).phoneText(.pageTitle).accessibilityAddTraits(.isHeader)
                }
                HStack(spacing: 12) {
                    PhoneWayTile(title: "home.showAll", symbol: "square.grid.2x2", isSmall: metrics.isSmall) {
                        grid = LibraryGridRef(tab: tab, genre: kind.genre)
                    }
                    if picksForYou {
                        PhoneWayTile(title: "pick.title", symbol: "wand.and.stars", isSmall: metrics.isSmall) { pick = PhonePickRef() }
                    }
                }
                // Held upright and open, the profile stands low enough to reach the tiles.
                .padding(.trailing, space.metrics.shape == .openTall ? 44 : 0)
            }
            .padding(.top, kind.genre == nil ? metrics.content : metrics.pushed)
        }
        .equatable()
    }

    /// Two rows of a genre's page exist only there, so their full list is the library's own grid.
    private func open(_ ref: DiscoveryListRef) {
        guard let genre = kind.genre, let order = GenrePageRows.gridSort(for: ref.id) else {
            list = ref
            return
        }
        grid = LibraryGridRef(tab: tab, genre: genre, sort: order)
    }

    private func showAll(_ row: LocalBrowseRows.Row) {
        var genre = kind.genre
        if case .genre(let name) = row.kind { genre = name }
        grid = LibraryGridRef(tab: tab, genre: genre, sort: row.sort)
    }
}

/// In the place of the library's rows while there are none.
struct PhoneRowsWaiting: View {
    let hasFailed: Bool
    var hasNothing = false
    let load: () async -> Void

    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies

    var body: some View {
        if hasNothing {
            NothingHereView(retry: load)
        } else if hasFailed {
            PhoneServerTrouble {
                await dependencies.retryAfterFailure()
                await load()
            }
        } else {
            NexusLoader(.page)
        }
    }
}
#endif
