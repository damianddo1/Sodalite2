import SwiftUI

/// Discover: the discovery service's own page.
struct DiscoverView: View {
    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @State private var selected: DiscoveryEntry?
    @State private var list: DiscoveryListRef?
    @State private var isPicking = false
    @State private var isCalendarOpen = false
    @State private var requests: MyRequestsRef?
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
            .detailCover(item: $requests) { _ in MyRequestsPage() }
        }
        .modifier(DiscoveryPageUpkeep(kind: .discover, isCovered: selected != nil || list != nil || isPicking || isCalendarOpen || requests != nil))
        .modifier(CalendarTileUpkeep(isCovered: isCalendarOpen || isPicking || requests != nil))
    }

    @ViewBuilder
    private func content(_ page: DiscoveryScreenPage) -> some View {
        #if os(tvOS)
        let picks = !store.hasFailed(.discover)
        let calendar = picks ? CalendarTileLook(
            dependencies.releaseCalendar, ReleasePictures(dependencies, appState), limit: 4) : nil
        CardRowsPage(
            source: .service(page), look: DiscoverHeaderLook(picks: picks, asks: appState.isSeerrConnected, calendar: calendar),
            header: header(picks: picks, calendar: calendar), status: nil
        ) { choice in
            switch choice {
            case .entry(let entry): selected = entry
            case .list(let id, let title): list = DiscoveryListRef(id: id, title: title)
            case .genre, .item, .libraryRow, .shelf, .watchlist: break
            }
        }
        .equatable()
        .fullScreenCover(isPresented: $isPicking) { HelpMePickView() }
        .fullScreenCover(isPresented: $isCalendarOpen) { ReleaseCalendarView() }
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
    private func header(picks: Bool, calendar: CalendarTileLook?) -> some View {
        if picks {
            DiscoverWays(calendar: calendar, asks: appState.isSeerrConnected) { way in
                switch way {
                case .calendar:
                    dependencies.releaseCalendar.open()
                    isCalendarOpen = true
                case .requests: requests = MyRequestsRef()
                case .pick: isPicking = true
                }
            }
            .padding(.leading, LayoutMetrics.current(hSizeClass).rowLeading(shellPaysLeading: shellPaysLeading))
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .focusSection()
        }
    }
    #endif
}

/// What the top of Discover draws, so it is drawn again only when that changes.
struct DiscoverHeaderLook: Hashable {
    let picks: Bool
    /// Whether there is a Seerr to ask, and so requests to look at.
    let asks: Bool
    let calendar: CalendarTileLook?

    func hash(into hasher: inout Hasher) {
        hasher.combine(picks)
        hasher.combine(asks)
        hasher.combine(calendar?.line)
        hasher.combine(calendar?.days.map(\.day))
    }
}

#if os(tvOS)
/// The ways in at the top of Discover: the calendar, and beside it two tiles that are together as high.
/// Without a calendar those two stand next to each other.
private struct DiscoverWays: View {
    enum Way: Hashable { case calendar, requests, pick }

    let calendar: CalendarTileLook?
    let asks: Bool
    let go: (Way) -> Void
    @FocusState private var focus: Way?

    var body: some View {
        let isStacked = calendar != nil && asks
        let height = isStacked ? (CalendarTile.height - 20) / 2 : 108
        let tiles = isStacked ? AnyLayout(VStackLayout(spacing: 20)) : AnyLayout(HStackLayout(spacing: 30))
        HStack(alignment: .bottom, spacing: 30) {
            if let calendar {
                CalendarTile(look: calendar) { go(.calendar) }.focused($focus, equals: .calendar)
            }
            tiles {
                if asks {
                    PageEntryTile(
                        title: "catalog.tab.myRequests", detail: Text("requests.tile.detail"), systemImage: "tray.and.arrow.down",
                        height: height) { go(.requests) }
                        .focused($focus, equals: .requests)
                }
                HelpMePickTile(height: height) { go(.pick) }.focused($focus, equals: .pick)
            }
        }
        // Coming down from the bar, whichever tile stands under it.
        .defaultFocus($focus, calendar != nil ? .calendar : asks ? .requests : .pick, priority: .userInitiated)
    }
}
#endif

struct MyRequestsRef: Identifiable, Hashable { let id = 0 }

/// What this person asked for, as the Catalog lists it, on a page of its own.
struct MyRequestsPage: View {
    #if os(iOS)
    @Environment(\.dismiss) private var dismiss
    #endif
    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @Environment(\.horizontalSizeClass) private var hSizeClass
    @State private var model: CatalogViewModel?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            #if os(tvOS)
            Text("catalog.tab.myRequests")
                .rowTitleStyle()
                .padding(.horizontal, LayoutMetrics.current(hSizeClass).gridInset)
                .padding(.top, 40)
            #endif
            if let model {
                CatalogMyRequestsView(viewModel: model)
            } else {
                NexusLoader(.page).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        #if os(iOS)
        .navigationTitle(Text("catalog.tab.myRequests"))
        .navigationBarTitleDisplayMode(.inline)
        .hidesToolbarBackground()
        .background { PhonePicturedGround(art: nil, light: .neutral, height: 0, isDimmed: false).ignoresSafeArea() }
        // "Open Discover", where nothing is asked for yet: this page came from there.
        .environment(\.phoneBrowse) { _ in dismiss() }
        #endif
        .hidesShellTabBar()
        .task { await load() }
        .onReceive(NotificationCenter.default.publisher(for: .seerrRequestsDidChange)) { _ in Task { await load() } }
    }

    private func load() async {
        guard let person = appState.activeSeerrUser?.id else { return }
        let model = model ?? CatalogViewModel(
            discoverService: dependencies.seerrDiscoverService, requestService: dependencies.seerrRequestService,
            mediaService: dependencies.seerrMediaService, cacheIdentity: appState.cacheIdentity)
        model.requestStore = dependencies.requestStore
        self.model = model
        await model.loadMyRequests(userID: person)
    }
}

/// Learns whether there is a calendar whenever Discover comes up, and every now and then after that.
struct CalendarTileUpkeep: ViewModifier {
    let isCovered: Bool
    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @Environment(\.scenePhase) private var scenePhase
    @ShellPageIsShown private var pageIsShown

    private struct Moment: Equatable { let identity: CacheIdentity?, isUp: Bool, revision: Int }

    func body(content: Content) -> some View {
        content.task(id: Moment(
            identity: appState.cacheIdentity, isUp: pageIsShown && !isCovered && scenePhase == .active,
            revision: dependencies.discoveryStore.libraryRevision)
        ) {
            guard pageIsShown, !isCovered, scenePhase == .active else { return }
            await dependencies.releaseCalendar.prepare()
        }
    }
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
