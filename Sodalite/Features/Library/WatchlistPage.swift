#if os(tvOS)
import SwiftUI

struct WatchlistRef: Identifiable, Hashable { let id = 0 }

/// The whole watchlist, newest first, with the choice between films and shows.
struct WatchlistPage: View {
    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appearanceTheme) private var theme
    @State private var type = BrowseTab.library
    @State private var selected: DiscoveryEntry?
    @State private var stage = ArtworkStage()
    @State private var scroller = FocusScroller()
    @State private var width: CGFloat = 0

    private var metrics: LayoutMetrics { LayoutMetrics.tv }

    static func entries(_ all: [DiscoveryEntry], of type: BrowseTab) -> [DiscoveryEntry] {
        switch type {
        case .library: all
        case .movies: all.filter { $0.item.type == .movie }
        case .shows: all.filter { $0.item.type == .series }
        }
    }

    var body: some View {
        let entries = Self.entries(dependencies.watchlist.shelf(for: appState.cacheIdentity)?.entries ?? [], of: type)
        FocusScroll(scroller: scroller) {
            VStack(alignment: .leading, spacing: 24) {
                Text("watchlist.title")
                    .font(AppType.pageTitle)
                    .tracking(AppType.pageTitleTracking)
                    .foregroundStyle(.white)
                    .padding(.top, 40)
                bar(count: entries.count)
                if entries.isEmpty {
                    Text("search.empty.noResults")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 400)
                } else {
                    grid(entries)
                        .padding(.vertical, 16)
                        .enrichesPosterBadges(entries.filter(\.item.isInLibrary).map(\.card))
                }
            }
            .padding(.horizontal, metrics.gridInset)
            .artworkGlowLayer()
        }
        .environment(\.artworkStage, stage)
        .ignoresSafeArea(edges: .bottom)
        .hidesShellTabBar()
        .detailDestination(item: $selected) { DiscoveryDestination(entry: $0) }
        // What is added again on a title's page comes back while that one covers this.
        .onChange(of: selected == nil, initial: true) { _, isInFront in
            dependencies.watchlist.hold(isInFront, by: "list")
        }
        .onDisappear { dependencies.watchlist.hold(false, by: "list") }
        .task { await dependencies.watchlist.fillIn() }
        .onReceive(NotificationCenter.default.publisher(for: .homePlayedDidChange)) { _ in noteChange() }
        .onReceive(NotificationCenter.default.publisher(for: .homeFavoritesDidChange)) { _ in noteChange() }
        .onReceive(NotificationCenter.default.publisher(for: .playbackProgressDidChange)) { _ in noteChange() }
    }

    private func noteChange() { dependencies.watchlist.marksDidChange() }

    /// The library grid's own bar, with the one choice that means something here.
    private func bar(count: Int) -> some View {
        HStack(spacing: 4) {
            BarMenu(isSet: type != .library) {
                GlassMenu(title: String(localized: "library.bar.type"), groups: [[
                    (String(localized: "library.bar.allTypes"), BrowseTab.library), (BrowseTab.movies.title, .movies),
                    (BrowseTab.shows.title, .shows),
                ].map { title, value in
                    GlassMenu.Item(title, icon: .none, isChecked: value == type) { type = value }
                }])
            } label: {
                HStack(spacing: 10) {
                    type == .library ? Text("library.bar.allTypes") : Text(verbatim: type.title)
                    Image(systemName: "chevron.down").font(.system(size: 17, weight: .semibold)).opacity(0.6)
                }
            }
            Spacer(minLength: 12)
            Text("library.bar.count \(count)")
                .font(AppType.meta)
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.7))
                .lineLimit(1)
                .fixedSize()
                .padding(.trailing, 24)
        }
        .padding(6)
        .appGlass(in: Capsule(), shade: 0.12)
        .focusSection()
    }

    private func grid(_ entries: [DiscoveryEntry]) -> some View {
        let scale = dependencies.appearancePreferences.cardScale
        let maker = RowCardMaker(dependencies: dependencies, userID: appState.activeUser?.id)
        let policy = dependencies.spoilerPolicy(userID: appState.activeUser?.id)
        let artwork = DiscoveryArtwork(images: dependencies.jellyfinImageService)
        let entry = { (index: Int) in entries.indices.contains(index) ? entries[index] : nil }
        return PosterGrid(
            count: entries.count,
            columns: max(1, GridScrollGeometry.columns(
                width: width, minimum: metrics.gridColumnMinimum(cardScale: scale), spacing: metrics.gridSpacing)),
            columnSpacing: metrics.gridSpacing, rowSpacing: metrics.gridSpacing,
            cardSize: CGSize(width: metrics.posterSize.width * scale, height: metrics.posterSize.height * scale),
            look: CardPictures.Style(posterWidth: metrics.posterSize.width, scale: scale, theme: theme),
            stage: stage,
            card: { entry($0).map { maker.entry($0, artwork: artwork, policy: policy) } },
            onDrawn: { _ in },
            onSelect: { selected = entry($0) },
            menu: { index, card in
                if let title = card.request {
                    return RequestMenu.menu(for: title, dependencies) { selected = entry(index) }
                }
                return card.item.map {
                    RowCardMenu.menu(for: $0, dependencies, ways: .init(open: { _ in selected = entry(index) }))
                }
            }
        )
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}
#endif
