#if os(iOS)
import SwiftUI

/// Library on the iPhone: what the viewer owns, in the order Apple TV has it (`LibraryPage`).
struct PhoneLibraryPage: View {
    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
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

    private struct Visit: Equatable {
        let identity: CacheIdentity?
        let isShown: Bool
    }

    var body: some View {
        rows
            .detailCover(item: $item) { DetailRouterView(item: $0) }
            .detailCover(item: $grid) { LibraryGridPage(ref: $0) }
            .detailCover(item: $collections) { _ in CollectionsGridPage() }
            .detailCover(item: $entry) { DiscoveryDestination(entry: $0) }
            .detailCover(item: $watchlist) { _ in PhoneWatchlistPage() }
            .task(id: Visit(identity: identity, isShown: isShown)) {
                guard let identity, isShown else { return }
                await shelf.restore(for: identity)
                dependencies.watchlist.refreshIfStale()
                await shelf.refresh(from: sources)
            }
            .onChange(of: isShown) { _, isShown in
                if !isShown {
                    shelf.release()
                    dependencies.watchlist.hold(false, by: "library")
                }
            }
            .onChange(of: isCovered) { _, covered in if covered { hold() } else { update() } }
            .onChange(of: scenePhase) { _, phase in if phase == .active, isShown { update() } }
            .onReceive(NotificationCenter.default.publisher(for: .homePlayedDidChange)) { _ in noteChange() }
            .onReceive(NotificationCenter.default.publisher(for: .homeFavoritesDidChange)) { _ in noteChange() }
            .onReceive(NotificationCenter.default.publisher(for: .playbackProgressDidChange)) { _ in noteChange() }
    }

    /// Someone is looking for something here, so the rows stay as they are until the page is left.
    private func hold() { shelf.hold() }

    private func noteChange() {
        shelf.noteChange()
        dependencies.watchlist.marksDidChange()
        if isShown, !isCovered { update() }
    }

    private func update() {
        let sources = sources
        Task { await shelf.refresh(from: sources) }
    }

    private var rows: some View {
        let hasRows = shelf.state == .loaded && !shelf.hasNothing
        return PhoneRowsPage(
            source: .shelf(hasRows ? shelf : nil),
            look: hasRows ? "" : "\(shelf.state)",
            isInFront: isShown,
            status: hasRows ? nil : AnyView(PhoneRowsWaiting(hasFailed: shelf.state == .failed, hasNothing: shelf.hasNothing) {
                await shelf.lookAgain(in: sources)
            }),
            scrolled: hold
        ) { choice in
            switch choice {
            case .item(let item): self.item = item
            case .shelf(.collections, _): collections = CollectionsRef()
            case .shelf(let kind, let tile): grid = .behind(kind, tile: tile, studios: studios)
            case .entry(let entry): self.entry = entry
            case .watchlist: watchlist = WatchlistRef()
            case .genre, .list, .libraryRow: break
            }
        } top: { _, metrics in
            PhoneWayTile(title: "home.showAll", symbol: "square.grid.2x2", isSmall: metrics.isSmall) {
                grid = LibraryGridRef(tab: .library)
            }
            .padding(.top, metrics.content)
        }
        .equatable()
    }

    private var studios: [String] { shelf.rows.first { $0.kind == .studios }?.tiles.map(\.id) ?? [] }
}
#endif
