#if os(iOS)
import SwiftUI

/// Where the top of Discover, Library, Movies and Shows stands: the choice between them, then the ways in.
nonisolated struct PhoneBrowseMetrics: Equatable, Sendable {
    /// From the top of the screen to the choice, and to what comes under it.
    let choice: CGFloat
    let content: CGFloat
    /// What a pushed page begins with stands clear of the system's Back button.
    let pushed: CGFloat
    let option: CGSize
    let isSmall: Bool

    /// `insets` count the bar of a pushed page, `window` is the top of the screen without it.
    init(shape: PhoneMetrics.Shape, insets: EdgeInsets, window: CGFloat) {
        switch shape {
        case .tall: (choice, option) = (max(window - 4, 20), CGSize(width: 76, height: 40))
        case .short: (choice, option) = (max(window, 20), CGSize(width: 64, height: 33))
        // Beside the clock, which is on the right.
        case .openTall: (choice, option) = (46, CGSize(width: 76, height: 40))
        case .padTall, .padWide: (choice, option) = (PhoneMetrics.padTop(insets, window: window) + 8, CGSize(width: 92, height: 40))
        case .openWide: (choice, option) = (max(window, 22), CGSize(width: 76, height: 40))
        }
        isSmall = shape == .short
        content = choice + (isSmall ? 54 : 66)
        // Where the clock is at the side, Back is there too.
        pushed = switch shape {
        case .tall: choice + 54
        case .openTall: 88
        case .padTall, .padWide: PhoneMetrics.padTop(insets, window: window) + 12
        case .short, .openWide: PhoneMetrics.keepsClockAside(insets) ? choice + 4 : max(insets.top, 20) + 4
        }
    }
}

extension PhoneBrowseMetrics {
    @MainActor init(_ space: PhonePageSpace) {
        self.init(shape: space.metrics.shape, insets: space.insets, window: PhoneLayout.windowInsets.top)
    }
}

/// What a page of rows shows and does.
@MainActor
struct PhoneRowSet {
    let rows: [CardRow]
    /// Moves on when what the library knows about the cards has to be asked for again.
    let revision: AnyHashable
    let select: (CardRow, RowCard) -> Void
    let lookUp: (CardRow) -> Void
    let menu: (RowCard, CardRow) -> GlassMenu?
}

struct PhoneRowsSource {
    /// Another one is another page.
    let id: AnyHashable?
    /// Asked for where the rows are drawn, so what they are read from draws them again and nothing else.
    let rows: @MainActor (DependencyContainer, AppState) -> PhoneRowSet
}

extension PhoneRowsPage {
    init(
        source: CardRowsContents.Source, look: AnyHashable, isInFront: Bool, shared: PhoneSharedPlace? = nil,
        status: AnyView?, scrolled: @escaping () -> Void = {}, onChoose: @escaping (CardRowsContents.Choice) -> Void,
        @ViewBuilder top: @escaping (PhonePageSpace, PhoneBrowseMetrics) -> Top
    ) {
        let rows = PhoneRowsSource(id: source.id) { dependencies, appState in
            let contents = CardRowsContents(
                source: source, dependencies: dependencies, appState: appState, onChoose: onChoose)
            return PhoneRowSet(
                rows: contents.rows, revision: contents.pageID, select: contents.select, lookUp: contents.lookUp, menu: contents.menu)
        }
        self.init(
            source: rows, look: look, isInFront: isInFront, shared: shared, status: status, scrolled: scrolled, top: top)
    }
}

/// A page of rows on the iPhone: a top of its own, then cards over a ground in the color of the row in the middle.
///
/// Equal while it shows the same: opening a title must not work every card out again.
struct PhoneRowsPage<Top: View>: View, Equatable {
    let source: PhoneRowsSource
    /// What `top` and `status` depend on.
    let look: AnyHashable
    let isInFront: Bool
    /// Shared with the same page in the other tab, so both stand in the same place.
    var shared: PhoneSharedPlace?
    /// In the rows' place while there are none.
    let status: AnyView?
    /// The page begins at its top again when this changes.
    var restart: AnyHashable?
    var scrolled: () -> Void = {}
    @ViewBuilder let top: (PhonePageSpace, PhoneBrowseMetrics) -> Top

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        MainActor.assumeIsolated {
            lhs.source.id == rhs.source.id && lhs.look == rhs.look && lhs.isInFront == rhs.isInFront
                && lhs.restart == rhs.restart
        }
    }

    @State private var state = PhoneHomeLight()
    @State private var position = ScrollPosition()
    @State private var mover: Task<Void, Never>?
    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @Environment(\.phoneTab) private var tab

    var body: some View {
        GeometryReader { geometry in
            let space = PhonePageSpace(geometry), metrics = space.metrics
            // A tab's first page is made before it has a size, and a scroll view laid out then stays empty.
            if geometry.size.width > 0 {
                ScrollViewReader { proxy in
                    ScrollView(.vertical) {
                        VStack(alignment: .leading, spacing: 0) {
                            top(space, PhoneBrowseMetrics(space))
                                .padding(.leading, metrics.margin)
                                .padding(.trailing, metrics.margin + space.rail)
                            if let status {
                                status.frame(maxWidth: .infinity, minHeight: max(240, space.size.height * 0.5))
                                    .padding(.trailing, space.rail)
                            } else {
                                PhoneSourceRows(source: source, state: state, space: space)
                            }
                        }
                        .frame(width: space.size.width, alignment: .leading)
                        .padding(.bottom, metrics.bottom + space.insets.bottom)
                        .background(alignment: .topLeading) { PhoneGlowLayer(state: state) }
                        .coordinateSpace(.named(PhoneHomePage.space))
                    }
                    .scrollPosition($position)
                    .phoneScrollBar(space, top: PhoneBrowseMetrics(space).content)
                    // The page draws its own shade, without the system's blur.
                    .scrollEdgeEffectHidden(true, for: .top)
                    .ignoresSafeArea()
                    .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: {
                        state.scroll(to: $1)
                    }
                    .onScrollPhaseChange { old, phase in
                        if phase == .interacting { mover?.cancel() }
                        guard phase == .idle, old != .idle else { return }
                        if state.hasLeftTop { scrolled() }
                    }
                    .onChange(of: space.size, initial: true) { old, new in
                        let place = state.place
                        state.metrics = metrics
                        state.screen = new
                        // Opened, closed or turned: the row that was in the middle stays there.
                        guard old != new, old.width > 0, let place else { return }
                        go(to: PhonePagePlace(row: place.row, top: place.top * new.height / max(old.height, 1)), proxy)
                    }
                    .onChange(of: isInFront, initial: true) { _, isInFront in
                        guard isInFront, let shared else { return }
                        defer { shared.last = state }
                        guard let last = shared.last, last !== state else { return }
                        if let place = last.place { go(to: place, proxy) } else { position.scrollTo(edge: .top) }
                    }
                    .onChange(of: restart) { _, _ in
                        guard state.hasLeftTop else { return }
                        mover?.cancel()
                        position.scrollTo(edge: .top)
                    }
                    .onChange(of: tab?.toTop) { _, _ in
                        guard isInFront else { return }
                        withAnimation(.easeInOut(duration: 0.45)) { position.scrollTo(edge: .top) }
                    }
                }
                .overlay(alignment: .top) { PhoneTopShade(isShown: state.hasLeftTop, metrics: metrics) }
            }
        }
        .background { if status == nil { PhoneGround(state: state) } else { PhoneLoadingGround() } }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .onAppear {
            state.removeBanner()
            state.auth = { [registry = dependencies.sessionRegistry] in ImageAuth.snapshot(registry) }
            state.backdrop = { [dependencies, appState] card in PhoneHomePage.backdrop(of: card, dependencies, appState) }
        }
    }

    /// Rows are laid out only near the screen, so the row is brought there first and then to its exact height.
    private func go(to place: PhonePagePlace, _ proxy: ScrollViewProxy) {
        mover?.cancel()
        mover = Task {
            for turn in 0..<8 {
                if let offset = state.offset(for: place) {
                    position.scrollTo(y: offset)
                } else {
                    proxy.scrollTo(place.row, anchor: .center)
                }
                try? await Task.sleep(for: .milliseconds(turn < 4 ? 40 : 90))
                if Task.isCancelled { return }
            }
        }
    }
}

/// A view of its own, so that the light never works the rows out again.
private struct PhoneSourceRows: View {
    let source: PhoneRowsSource
    let state: PhoneHomeLight
    let space: PhonePageSpace

    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies

    var body: some View {
        let contents = source.rows(dependencies, appState)
        let rows = contents.rows.filter { !$0.cards.isEmpty }
        let revision = AnyHashable([
            AnyHashable(dependencies.discoveryStore.libraryRevision), contents.revision,
        ])
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(rows) { row in
                PhoneCardRow(
                    row: row, metrics: space.metrics, rail: space.rail, revision: revision, state: state,
                    select: contents.select, near: contents.lookUp, menu: { menu($0, $1, contents) })
                    .equatable()
                    .id(row.id)
            }
        }
        // Also when they come back: a page that shows it is loading has none to report as gone.
        .onChange(of: rows.map(\.id), initial: true) { _, ids in state.keep(only: Set(ids)) }
    }

    private func menu(_ card: RowCard, _ row: CardRow, _ contents: PhoneRowSet) -> GlassMenu? {
        if let title = card.request {
            return RequestMenu.menu(for: title, dependencies) { contents.select(row, card) }
        }
        return contents.menu(card, row)
    }
}

/// Where Movies or Shows stands, whichever tab it was opened from.
@MainActor
final class PhoneSharedPlace {
    /// The page that was in front last. It is asked when the other one comes, since it may have been left
    /// while it was still moving.
    var last: PhoneHomeLight?
}

@MainActor
final class PhoneSharedPlaces {
    let movies = PhoneSharedPlace(), shows = PhoneSharedPlace()
}

extension EnvironmentValues {
    @Entry var phoneSharedPlaces: PhoneSharedPlaces?
}
#endif
