import SwiftUI

/// Discover: the discovery service's own page.
struct DiscoverView: View {
    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @State private var selected: DiscoveryEntry?
    @State private var list: DiscoveryListRef?
    @State private var isPicking = false
    @Environment(\.horizontalSizeClass) private var hSizeClass
    @Environment(\.shellPaysLeadingInset) private var shellPaysLeading

    private var store: DiscoveryStore { dependencies.discoveryStore }

    var body: some View {
        ThemeNavigationStack {
            Group {
                if let page = store.screenPage(.discover, for: appState.cacheIdentity) {
                    content(page)
                } else if store.hasFailed(.discover), !store.isLoading(.discover) {
                    DiscoveryUnavailableView { await store.refresh(.discover)?.value }
                } else {
                    NexusLoader(.page)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .detailCover(item: $selected) { DiscoveryDestination(entry: $0) }
            .detailCover(item: $list) { DiscoveryGridView(list: $0) }
        }
        .modifier(DiscoveryPageUpkeep(kind: .discover, isCovered: selected != nil || list != nil || isPicking))
    }

    @ViewBuilder
    private func content(_ page: DiscoveryScreenPage) -> some View {
        #if os(tvOS)
        let picks = !store.hasFailed(.discover)
        CardRowsPage(source: .service(page), look: picks, header: header(picks: picks), status: nil) { choice in
            switch choice {
            case .entry(let entry): selected = entry
            case .list(let id, let title): list = DiscoveryListRef(id: id, title: title)
            case .genre, .item, .libraryRow, .shelf, .watchlist: break
            }
        }
        .equatable()
        .fullScreenCover(isPresented: $isPicking) { HelpMePickView() }
        #else
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 40) {
                ForEach(page.rows) { shelf in
                    if let row = shelf.row {
                        DiscoveryRowView(shelf: shelf, row: row, onSelect: { selected = $0 }, onOpenList: { list = $0 })
                    }
                }
            }
            .padding(.vertical, 40)
        }
        #endif
    }

    #if os(tvOS)
    @ViewBuilder
    private func header(picks: Bool) -> some View {
        if picks {
            HelpMePickTile { isPicking = true }
                .padding(.leading, LayoutMetrics.current(hSizeClass).rowLeading(shellPaysLeading: shellPaysLeading))
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .focusSection()
        }
    }
    #endif
}

/// Where a discovery title leads: the app's details page when the library has it.
struct DiscoveryDestination: View {
    let entry: DiscoveryEntry

    var body: some View {
        if entry.item.isInLibrary {
            DetailRouterView(item: entry.card)
        } else {
            DiscoveryTitleView(entry: entry)
        }
    }
}

/// One short sentence and a way to ask again.
struct DiscoveryUnavailableView: View {
    let onRetry: () async -> Void

    var body: some View {
        VStack(spacing: 28) {
            Text("discovery.unavailable")
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button { Task { await onRetry() } } label: {
                Text("home.retry")
                    .padding(.horizontal, 32)
                    .padding(.vertical, 12)
            }
            .buttonStyle(SettingsTileButtonStyle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Tells the store when a page comes and goes, and when the viewer's own changes have made the marks
/// on its cards old. Rows only ever change while the page is out of sight.
struct DiscoveryPageUpkeep: ViewModifier {
    let kind: DiscoveryStore.PageKind
    /// A title's page, a list or the player is over this one.
    let isCovered: Bool

    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @Environment(\.scenePhase) private var scenePhase
    @ShellPageIsShown private var pageIsShown
    @Environment(\.shellPage) private var page
    @State private var hasChanges = false

    private var store: DiscoveryStore { dependencies.discoveryStore }
    private var isOnScreen: Bool { pageIsShown && !isCovered }

    func body(content: Content) -> some View {
        content
            .onAppear {
                // Every tab page is built once and kept, so this is a first showing, or getting ready for it.
                guard pageIsShown || page?.isPrepared == true else { return }
                store.pageAppears(kind, for: appState.cacheIdentity, isShown: pageIsShown)
            }
            .onChange(of: appState.cacheIdentity) { _, identity in
                guard pageIsShown else { return }
                store.pageAppears(kind, for: identity)
            }
            .onChange(of: pageIsShown) { _, shown in
                if shown {
                    store.pageAppears(kind, for: appState.cacheIdentity)
                    dependencies.watchlist.refreshIfStale()
                } else {
                    store.pageLeaves(kind)
                }
            }
            .task(id: pageIsShown) {
                guard !pageIsShown else { return }
                try? await Task.sleep(for: ShellPageReadiness.letsGoAfter)
                if !Task.isCancelled { store.pageIsAway(kind) }
            }
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .background where !isCovered: store.pageIsAway(kind)
                case .active where pageIsShown:
                    store.refreshIfStale(kind)
                    dependencies.watchlist.refreshIfStale()
                default: break
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .homePlayedDidChange)) { _ in noteChange() }
            .onReceive(NotificationCenter.default.publisher(for: .homeFavoritesDidChange)) { _ in noteChange() }
            .onReceive(NotificationCenter.default.publisher(for: .playbackProgressDidChange)) { _ in noteChange() }
            // Asked only once this page is on screen again: a burst of requests next to a player that
            // is opening its stream is what Home avoids too (Sodalite#12).
            .onChange(of: isOnScreen) { _, onScreen in
                guard onScreen, hasChanges else { return }
                hasChanges = false
                store.libraryDidChange()
            }
    }

    private func noteChange() {
        guard DiscoveryStore.isSupported else { return }
        if isOnScreen {
            store.libraryDidChange()
        } else {
            hasChanges = true
        }
    }
}
