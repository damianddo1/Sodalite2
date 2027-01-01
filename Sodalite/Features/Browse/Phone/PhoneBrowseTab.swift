#if os(iOS)
import SwiftUI

/// Discover and Library: All, Movies or Shows. Movies and Shows are the same two pages in both tabs, and
/// All leads back to the page of the tab.
struct PhoneBrowseTab<All: View>: View {
    /// Whether this tab is the one on screen.
    let isShown: Bool
    @ViewBuilder let all: () -> All

    @Environment(\.phoneTab) private var phoneTab
    @State private var chosen = BrowseTab.library
    /// A page stays as it was left, and is made only once it is asked for.
    @State private var made: Set<BrowseTab> = [.library]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static var options: [(value: BrowseTab, title: String)] {
        [(.library, String(localized: "library.filter.all")), (.movies, BrowseTab.movies.title), (.shows, BrowseTab.shows.title)]
    }

    var body: some View {
        ThemeNavigationStack {
            ZStack {
                layer(.library, all)
                if made.contains(.movies) { layer(.movies) { PhoneBrowsePage(kind: .movies) } }
                if made.contains(.shows) { layer(.shows) { PhoneBrowsePage(kind: .shows) } }
            }
            .overlay { choice }
        }
        .onChange(of: phoneTab?.wants, initial: true) { _, wanted in
            guard let wanted else { return }
            phoneTab?.wants = nil
            made.insert(wanted)
            chosen = wanted
        }
    }

    private func layer(_ tab: BrowseTab, @ViewBuilder _ page: () -> some View) -> some View {
        let isChosen = chosen == tab
        return page()
            .environment(\.shellPageIsShown, isShown && isChosen)
            .opacity(isChosen ? 1 : 0)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: isChosen)
            .allowsHitTesting(isChosen)
            // Only ever hides: a plain `false` would bring back what the page itself hides, its backgrounds.
            .accessibilityHidden(true, isEnabled: !isChosen)
            .zIndex(isChosen ? 1 : 0)
    }

    private var choice: some View {
        GeometryReader { geometry in
            let space = PhonePageSpace(geometry)
            let metrics = PhoneBrowseMetrics(space)
            PhoneSegments(options: Self.options, selection: chosen, metrics: metrics) { tab in
                made.insert(tab)
                chosen = tab
            }
            .padding(.leading, PhoneLayout.leading(space))
            .padding(.top, metrics.choice)
            .ignoresSafeArea()
        }
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

/// Discover: the discovery service's own page.
struct PhoneDiscoverPage: View {
    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @ShellPageIsShown private var isShown
    @State private var selected: DiscoveryEntry?
    @State private var list: DiscoveryListRef?
    @State private var pick: PhonePickRef?

    private var store: DiscoveryStore { dependencies.discoveryStore }

    var body: some View {
        let page = store.screenPage(.discover, for: appState.cacheIdentity)
        let hasFailed = store.hasFailed(.discover)
        PhoneRowsPage(
            source: page.map { .service($0) } ?? .library(nil), look: hasFailed, isInFront: isShown,
            status: page != nil ? nil : AnyView(waiting(hasFailed: hasFailed && !store.isLoading(.discover)))
        ) { choice in
            switch choice {
            case .entry(let entry): selected = entry
            case .list(let id, let title): list = DiscoveryListRef(id: id, title: title)
            case .genre, .item, .libraryRow, .shelf, .watchlist: break
            }
        } top: { _, metrics in
            HStack(spacing: 12) {
                if page != nil, !hasFailed {
                    PhoneWayTile(title: "pick.title", symbol: "wand.and.stars", isSmall: metrics.isSmall) { pick = PhonePickRef() }
                }
            }
            .padding(.top, metrics.content)
        }
        .equatable()
        .detailCover(item: $selected) { DiscoveryDestination(entry: $0) }
        .detailCover(item: $list) { DiscoveryGridView(list: $0) }
        .detailCover(item: $pick) { _ in PhonePickPage() }
        .modifier(DiscoveryPageUpkeep(kind: .discover, isCovered: selected != nil || list != nil || pick != nil))
    }

    @ViewBuilder
    private func waiting(hasFailed: Bool) -> some View {
        if hasFailed {
            PhoneTrouble(text: Text("discovery.unavailable")) { await store.refresh(.discover)?.value }
        } else {
            NexusLoader(.page)
        }
    }
}
#endif
