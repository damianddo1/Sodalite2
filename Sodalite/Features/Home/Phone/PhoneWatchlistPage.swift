#if os(iOS)
import SwiftUI

struct WatchlistRef: Identifiable, Hashable { let id = 0 }

/// The whole watchlist, newest first, behind Show All at the end of its row.
struct PhoneWatchlistPage: View {
    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @State private var selected: DiscoveryEntry?

    var body: some View {
        let entries = dependencies.watchlist.shelf(for: appState.cacheIdentity)?.entries ?? []
        let maker = RowCardMaker(dependencies: dependencies, userID: appState.activeUser?.id)
        let artwork = DiscoveryArtwork(images: dependencies.jellyfinImageService)
        let policy = dependencies.spoilerPolicy(userID: appState.activeUser?.id)
        GeometryReader { geometry in
            let metrics = PhoneMetrics(size: CGSize(
                width: geometry.size.width + geometry.safeAreaInsets.leading + geometry.safeAreaInsets.trailing,
                height: geometry.size.height + geometry.safeAreaInsets.top + geometry.safeAreaInsets.bottom))
            let columns = max(2, Int((geometry.size.width - 2 * metrics.margin + metrics.spacing) / (metrics.poster.width - 12 + metrics.spacing)))
            let width = ((geometry.size.width - 2 * metrics.margin - CGFloat(columns - 1) * metrics.spacing) / CGFloat(columns)).rounded(.down)
            let sized = metrics.with(poster: CGSize(width: width, height: width * 1.5))
            ScrollView {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.fixed(width), spacing: metrics.spacing), count: columns), spacing: 20
                ) {
                    ForEach(entries) { entry in
                        PhoneCard(
                            card: maker.entry(entry, artwork: artwork, policy: policy), metrics: sized,
                            open: { selected = entry }
                        ) { menu($0, entry) }
                    }
                }
                .padding(.horizontal, metrics.margin)
                .padding(.vertical, 16)
            }
            .overlay {
                if entries.isEmpty { Text("search.empty.noResults").foregroundStyle(.secondary) }
            }
        }
        .background { Color.Theme.phoneGround.ignoresSafeArea() }
        .navigationTitle(Text("watchlist.title"))
        .detailDestination(item: $selected) { DiscoveryDestination(entry: $0) }
        .onChange(of: selected == nil, initial: true) { _, isInFront in
            dependencies.watchlist.hold(isInFront, by: "list")
        }
        .onDisappear { dependencies.watchlist.hold(false, by: "list") }
        .task { await dependencies.watchlist.fillIn() }
    }

    private func menu(_ card: RowCard, _ entry: DiscoveryEntry) -> GlassMenu? {
        if let title = card.request { return RequestMenu.menu(for: title, dependencies) { selected = entry } }
        return card.item.map { RowCardMenu.menu(for: $0, dependencies, ways: .init(open: { _ in selected = entry })) }
    }
}

private extension PhoneMetrics {
    func with(poster: CGSize) -> PhoneMetrics {
        var metrics = self
        metrics.poster = poster
        return metrics
    }
}
#endif
