import SwiftUI

/// Loads one row's full list, a stretch at a time.
@MainActor @Observable
final class DiscoveryGridModel {
    static let pageSize = 60

    let shelf: DiscoveryShelf
    private(set) var isLoading = false
    private(set) var hasFailed = false
    private(set) var hasLoaded = false
    @ObservationIgnored private var offset = 0
    @ObservationIgnored private var total = Int.max

    private let fetch: (_ offset: Int, _ limit: Int) async throws -> DiscoveryRowPage

    init(
        id: String, serverID: String,
        fetch: @escaping (_ offset: Int, _ limit: Int) async throws -> DiscoveryRowPage
    ) {
        shelf = DiscoveryShelf(id: id, items: [], serverID: serverID)
        self.fetch = fetch
    }

    var isAtEnd: Bool { offset >= total }

    func loadMore() async {
        guard !isLoading, !isAtEnd else { return }
        isLoading = true
        hasFailed = false
        defer { isLoading = false }
        do {
            let page = try await fetch(offset, Self.pageSize)
            // Counted by what was sent, so a title that could not be read is not asked for again.
            offset += page.received
            total = page.received == 0 ? offset : page.total
            hasLoaded = true
            shelf.append(page.items)
        } catch is CancellationError {
        } catch {
            hasFailed = true
        }
    }
}

/// Everything in one row or behind one mood tile.
struct DiscoveryGridView: View {
    let list: DiscoveryListRef

    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var hSizeClass
    @State private var model: DiscoveryGridModel?
    @State private var selected: DiscoveryEntry?
    #if os(tvOS)
    @State private var stage = ArtworkStage()
    @State private var scroller = FocusScroller()
    @State private var width: CGFloat = 0
    @Environment(\.appearanceTheme) private var theme
    #endif

    private var metrics: LayoutMetrics { LayoutMetrics.current(hSizeClass) }
    private var columns: [GridItem] {
        [GridItem(
            .adaptive(minimum: metrics.gridColumnMinimum(cardScale: dependencies.appearancePreferences.cardScale)),
            spacing: metrics.gridSpacing
        )]
    }

    var body: some View {
        page
            .detailDestination(item: $selected) { DiscoveryDestination(entry: $0) }
            .task { await start() }
            .modifier(DiscoveryGridUpkeep(isCovered: selected != nil))
    }

    @ViewBuilder
    private var page: some View {
        #if os(iOS)
        if PhoneLayout.isOn { phonePage } else { widePage }
        #else
        widePage
        #endif
    }

    private var widePage: some View {
        scrolls {
            VStack(alignment: .leading, spacing: 24) {
                Text(verbatim: list.title)
                    .rowTitleStyle()
                    .padding(.horizontal, metrics.gridInset)
                    .padding(.top, 40)
                if let model { content(model) }
            }
            .artworkGlowLayer()
        }
        #if os(tvOS)
        .environment(\.artworkStage, stage)
        #endif
        .ignoresSafeArea(edges: .bottom)
        .hidesShellTabBar()
    }

    #if os(iOS)
    private var phonePage: some View {
        let entries = model?.shelf.entries ?? []
        let status: AnyView? = if !entries.isEmpty {
            nil
        } else if let model, model.hasFailed {
            AnyView(PhoneTrouble(text: Text("discovery.unavailable")) { await model.loadMore() })
        } else if let model, model.hasLoaded, !model.isLoading {
            AnyView(Text("search.empty.noResults").phoneText(.body).opacity(0.76))
        } else {
            AnyView(NexusLoader(.page))
        }
        return PhoneEntriesPage(
            title: list.title, count: model?.isAtEnd == true ? entries.count : nil, entries: entries, status: status,
            foot: phoneFoot(entries.isEmpty), appeared: { index in
                guard let model, index >= entries.count - 12 else { return }
                Task { await model.loadMore() }
            }
        ) { selected = $0 }
        .task(id: FillKey(count: entries.count, revision: dependencies.discoveryStore.libraryRevision)) {
            if let model { await dependencies.discoveryStore.fillIn(model.shelf) }
        }
    }

    private func phoneFoot(_ isEmpty: Bool) -> AnyView? {
        guard !isEmpty, let model else { return nil }
        if model.isLoading { return AnyView(NexusLoader(.inline)) }
        return model.hasFailed ? AnyView(PhoneTrouble(text: Text("discovery.unavailable")) { await model.loadMore() }) : nil
    }
    #endif

    private func scrolls(@ViewBuilder _ content: @escaping () -> some View) -> some View {
        #if os(tvOS)
        FocusScroll(scroller: scroller, content: content)
        #else
        ScrollView(content: content)
        #endif
    }

    @ViewBuilder
    private func content(_ model: DiscoveryGridModel) -> some View {
        if model.shelf.entries.isEmpty {
            if model.hasFailed {
                DiscoveryUnavailableView { await model.loadMore() }
                    .frame(minHeight: 400)
            } else if model.hasLoaded, !model.isLoading {
                waiting { Text("search.empty.noResults").foregroundStyle(.secondary) }
            } else {
                waiting { NexusLoader(.page) }
            }
        } else {
            grid(model)
        }
    }

    private func grid(_ model: DiscoveryGridModel) -> some View {
        let artwork = DiscoveryArtwork(images: dependencies.jellyfinImageService)
        let entries = model.shelf.entries
        let trigger = entries.suffix(12).first?.id
        return VStack(spacing: 0) {
            #if os(tvOS)
            cards(model, artwork: artwork)
                .padding(.horizontal, metrics.gridInset)
                .padding(.vertical, 16)
                .enrichesPosterBadges(entries.filter(\.item.isInLibrary).map(\.card))
            #else
            LazyVGrid(columns: columns, spacing: metrics.gridSpacing) {
                ForEach(entries) { entry in
                    DiscoveryCardButton(entry: entry, artwork: artwork) { selected = $0 }
                        .onAppear {
                            guard entry.id == trigger || entry.id == entries.last?.id else { return }
                            Task { await model.loadMore() }
                        }
                }
            }
            .padding(.horizontal, metrics.gridInset)
            .padding(.vertical, 16)
            .enrichesPosterBadges(entries.filter(\.item.isInLibrary).map(\.card))
            #endif
            if model.isLoading {
                NexusLoader(.inline).padding(.vertical, 24)
            } else if model.hasFailed {
                DiscoveryUnavailableView { await model.loadMore() }
                    .padding(.vertical, 24)
            }
        }
        .task(id: FillKey(count: entries.count, revision: dependencies.discoveryStore.libraryRevision)) {
            await dependencies.discoveryStore.fillIn(model.shelf)
        }
    }

    #if os(tvOS)
    private func cards(_ model: DiscoveryGridModel, artwork: DiscoveryArtwork) -> some View {
        let entries = model.shelf.entries, scale = dependencies.appearancePreferences.cardScale
        let size = CGSize(width: metrics.posterSize.width * scale, height: metrics.posterSize.height * scale)
        let maker = RowCardMaker(dependencies: dependencies, userID: appState.activeUser?.id)
        let policy = dependencies.spoilerPolicy(userID: appState.activeUser?.id)
        let entry = { (index: Int) in entries.indices.contains(index) ? entries[index] : nil }
        return PosterGrid(
            count: entries.count,
            columns: max(1, GridScrollGeometry.columns(
                width: width, minimum: metrics.gridColumnMinimum(cardScale: scale), spacing: metrics.gridSpacing)),
            columnSpacing: metrics.gridSpacing, rowSpacing: metrics.gridSpacing, cardSize: size,
            look: CardPictures.Style(posterWidth: metrics.posterSize.width, scale: scale, theme: theme),
            stage: stage,
            card: { entry($0).map { maker.entry($0, artwork: artwork, policy: policy) } },
            onDrawn: { drawn in
                if drawn.upperBound > entries.count - 12 { Task { await model.loadMore() } }
            },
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
    #endif

    private struct FillKey: Equatable {
        let count: Int
        let revision: Int
    }

    /// With something to focus, so the remote's Back leaves this page and not the app.
    private func waiting(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(spacing: 16) {
            content()
            Button("") { dismiss() }.opacity(0)
        }
        .frame(maxWidth: .infinity, minHeight: 400)
    }

    private func start() async {
        guard model == nil, let identity = appState.cacheIdentity else { return }
        let store = dependencies.discoveryStore
        let list = list
        let model = DiscoveryGridModel(id: list.id, serverID: identity.serverID) { offset, limit in
            try await store.rowPage(list, offset: offset, limit: limit, for: identity)
        }
        self.model = model
        await model.loadMore()
    }
}

/// The page under the grid counts itself as covered, so the grid asks for fresh marks itself.
private struct DiscoveryGridUpkeep: ViewModifier {
    let isCovered: Bool

    @Environment(\.dependencies) private var dependencies
    @State private var hasChanges = false

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .homePlayedDidChange)) { _ in note() }
            .onReceive(NotificationCenter.default.publisher(for: .homeFavoritesDidChange)) { _ in note() }
            .onReceive(NotificationCenter.default.publisher(for: .playbackProgressDidChange)) { _ in note() }
            .onChange(of: isCovered) { _, covered in
                guard !covered, hasChanges else { return }
                hasChanges = false
                dependencies.discoveryStore.libraryDidChange()
            }
    }

    private func note() {
        if isCovered { hasChanges = true } else { dependencies.discoveryStore.libraryDidChange() }
    }
}
