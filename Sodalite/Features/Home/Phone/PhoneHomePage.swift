#if os(iOS)
import SwiftUI

/// Home on the iPhone: the banner and the rows over a ground that takes the color of what is in front.
///
/// Equal while the banner and the notice show the same: opening a title must not work every card out again.
struct PhoneHomePage: View, Equatable {
    static let space = "phoneHome"

    let vm: HomeViewModel
    let titles: [PhoneBannerTitle]
    /// The servers that did not answer.
    let notice: AnyView?
    let look: AnyHashable
    let cover: HomeCover
    let hasMore: (HomeRowData) -> Bool
    /// What the banner's title opens, which for one from the discovery service is not the item itself.
    let openBanner: (JellyfinItem) -> Void
    let onChoose: (HomeChoice) -> Void

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        MainActor.assumeIsolated { lhs.vm === rhs.vm && lhs.look == rhs.look && lhs.titles == rhs.titles }
    }

    @State private var state = PhoneHomeLight()
    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @Environment(\.phoneTab) private var tab

    var body: some View {
        GeometryReader { geometry in
            let insets = geometry.safeAreaInsets
            let size = CGSize(
                width: geometry.size.width + insets.leading + insets.trailing,
                height: geometry.size.height + insets.top + insets.bottom)
            let metrics = PhoneMetrics(size: size).clear(of: insets)
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 0) {
                        if titles.isEmpty {
                            Color.clear.frame(height: insets.top + 56)
                        } else {
                            PhoneHero(
                                titles: titles, state: state, metrics: metrics, rail: insets.trailing, cover: cover,
                                open: openBanner, play: { onChoose(.play($0, fromBeginning: false)) })
                        }
                        if let notice { notice }
                        PhoneHomeRows(
                            vm: vm, state: state, metrics: metrics, rail: insets.trailing, hasMore: hasMore,
                            onChoose: onChoose)
                    }
                    .id(Self.space)
                    .padding(.bottom, metrics.bottom + insets.bottom)
                    .background(alignment: .topLeading) { PhoneGlowLayer(state: state) }
                    .coordinateSpace(.named(Self.space))
                }
                .phoneScrollBar(PhonePageSpace(geometry), top: insets.top + 8)
                .ignoresSafeArea()
                .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: {
                    state.scroll(to: $1)
                }
                .onChange(of: size, initial: true) { old, new in
                    let row = state.resting, wasDown = state.hasLeftTop && !state.showsBanner
                    state.metrics = metrics
                    state.screen = new
                    // Opened, closed or turned: the row that was in the middle stays there.
                    guard old != new, wasDown, let row else { return }
                    Task {
                        for _ in 0..<3 {
                            try? await Task.sleep(for: .milliseconds(60))
                            proxy.scrollTo(row, anchor: UnitPoint(x: 0, y: PhoneLightRule.height))
                        }
                    }
                }
                .onChange(of: tab?.toTop) { _, _ in
                    withAnimation(.easeInOut(duration: 0.45)) { proxy.scrollTo(Self.space, anchor: .top) }
                }
            }
            .overlay(alignment: .top) {
                PhoneTopShade(isShown: state.hasLeftTop, metrics: metrics)
            }
        }
        .background { PhoneGround(state: state) }
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .onChange(of: titles.isEmpty, initial: true) { _, none in if none { state.removeBanner() } }
        .onAppear {
            state.auth = { [registry = dependencies.sessionRegistry] in ImageAuth.snapshot(registry) }
            state.backdrop = { [dependencies, appState] in Self.backdrop(of: $0, dependencies, appState) }
        }
    }

    /// Smaller than the banner's, since the page dims it to a hint, and never the episode's own picture
    /// where the viewer hides spoilers.
    static func backdrop(of card: RowCard, _ dependencies: DependencyContainer, _ appState: AppState) -> URL? {
        if let url = card.backdrop { return url }
        guard let item = card.item else { return nil }
        let images = dependencies.jellyfinImageService
        let isVeiled = SpoilerReveal.isHidden(item, dependencies: dependencies, appState: appState, surface: .artwork)
        return isVeiled
            ? images.parentBackdropURL(for: item, maxWidth: 960) : images.backdropURL(for: item, maxWidth: 960)
    }
}

extension PhoneMetrics {
    /// On its side a phone keeps its left edge clear as well.
    func clear(of insets: EdgeInsets) -> PhoneMetrics {
        var metrics = self
        metrics.margin = max(margin, insets.leading + (insets.leading > 0 ? 8 : 0))
        return metrics
    }
}

/// A view of its own, so that the light and the banner never work the rows out again.
private struct PhoneHomeRows: View {
    let vm: HomeViewModel
    let state: PhoneHomeLight
    let metrics: PhoneMetrics
    let rail: CGFloat
    let hasMore: (HomeRowData) -> Bool
    let onChoose: (HomeChoice) -> Void

    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @Environment(\.locale) private var locale

    private var contents: HomeContents {
        HomeContents(
            vm: vm, dependencies: dependencies, appState: appState, locale: locale, hasMore: hasMore, onChoose: onChoose)
    }

    var body: some View {
        let contents = contents
        let rows = contents.rows.filter { !$0.cards.isEmpty }
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(rows) { row in
                PhoneCardRow(
                    row: row, metrics: metrics, rail: rail,
                    revision: AnyHashable([
                        AnyHashable(dependencies.discoveryStore.libraryRevision), AnyHashable(contents.discoveryPage?.id),
                    ]),
                    state: state, select: contents.select,
                    near: contents.lookUp, menu: { menu($0, $1, contents) })
                    .equatable()
                    .id(row.id)
            }
        }
        .onChange(of: rows.map(\.id)) { _, ids in state.keep(only: Set(ids)) }
    }

    private func menu(_ card: RowCard, _ row: CardRow, _ contents: HomeContents) -> GlassMenu? {
        if let title = card.request {
            return RequestMenu.menu(for: title, dependencies) { contents.select(row, card) }
        }
        return contents.menu(card, row)
    }
}

/// Holds the clock and the picture off bright cards once the page is scrolled.
struct PhoneTopShade: View {
    let isShown: Bool
    let metrics: PhoneMetrics
    /// Where lines of text pass under the clock.
    var isStrong = false

    var body: some View {
        let ground = Color.Theme.phoneGround
        LinearGradient(
            stops: [
                .init(color: ground.opacity(isStrong ? 0.96 : 0.86), location: 0),
                .init(color: ground.opacity(isStrong ? 0.88 : 0.5), location: 0.48),
                .init(color: ground.opacity(0), location: 1),
            ], startPoint: .top, endPoint: .bottom)
            .frame(height: metrics.shape == .short || metrics.shape == .openWide ? 44 : 104)
            .opacity(isShown ? 1 : 0)
            .animation(.easeInOut(duration: 0.3), value: isShown)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
#endif
