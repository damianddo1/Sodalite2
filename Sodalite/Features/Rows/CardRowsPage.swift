#if os(tvOS)
import SwiftUI

/// Movies, Shows, a genre's page and Discover: a header and rows of cards, drawn by UIKit, with the selected title's
/// light and backdrop behind them.
///
/// Equal while it shows the same thing: a page switch must not work every card out again.
struct CardRowsPage<Header: View>: View, Equatable {
    typealias Source = CardRowsContents.Source
    typealias Choice = CardRowsContents.Choice

    let source: Source
    /// What `header` and `status` depend on.
    let look: AnyHashable
    let header: Header
    let status: AnyView?
    let onChoose: (Choice) -> Void

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        MainActor.assumeIsolated { lhs.source.id == rhs.source.id && lhs.look == rhs.look }
    }

    @State private var stage = ArtworkStage()
    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @Environment(\.appearanceTheme) private var theme
    @Environment(\.shellBarScroll) private var shellBarScroll
    @Environment(\.shellLeadingSlot) private var shellLeadingSlot
    @Environment(\.shellPaysLeadingInset) private var shellPaysLeading

    private var contents: CardRowsContents {
        CardRowsContents(source: source, dependencies: dependencies, appState: appState, onChoose: onChoose)
    }

    var body: some View {
        let scale = dependencies.appearancePreferences.cardScale, contents = contents
        GeometryReader { geometry in
            CardRowsHost(
                rows: contents.rows, metrics: .tv(scale: scale, shellPaysLeading: shellPaysLeading),
                style: CardPictures.Style(
                    posterWidth: LayoutMetrics.tv.posterSize.width, scale: scale, theme: theme),
                look: look, header: header, status: status, stage: stage, safeArea: geometry.safeAreaInsets,
                libraryRevision: AnyHashable([AnyHashable(dependencies.discoveryStore.libraryRevision), AnyHashable(contents.pageID)]),
                showsBadges: dependencies.appearancePreferences.showPosterBadges,
                select: contents.select, near: contents.lookUp, menu: contents.menu,
                entered: { if contents.isLibrary { dependencies.watchlist.hold($0 == CardRowsContents.watchlistID, by: "library") } }
            )
            .ignoresSafeArea()
        }
        .background {
            HomeBackdrop(
                stage: stage, heroURL: nil, isDeep: true,
                backdropURL: { dependencies.jellyfinImageService.backdropURL(for: $0, maxWidth: 960) },
                onLight: { shellBarScroll?.report($0) }
            )
            .padding(.leading, -shellLeadingSlot)
        }
    }
}

extension CardRowsMetrics {
    static func tv(scale: CGFloat, shellPaysLeading: Bool) -> CardRowsMetrics {
        let tier = LayoutMetrics.tv
        return CardRowsMetrics(
            poster: CGSize(width: tier.posterSize.width * scale, height: tier.posterSize.height * scale),
            tile: tier.tileSize(cardScale: scale),
            leading: tier.rowLeading(shellPaysLeading: shellPaysLeading), trailing: tier.rowInset,
            spacing: tier.itemSpacing, vertical: tier.rowVerticalPadding)
    }
}

// MARK: - Into UIKit

/// Its own view, so that what the shell says to a page does not work the rows out again.
struct CardRowsHost<Header: View>: View {
    let rows: [CardRow]
    let metrics: CardRowsMetrics
    let style: CardPictures.Style
    let look: AnyHashable
    let header: Header
    let status: AnyView?
    let stage: ArtworkStage?
    let safeArea: EdgeInsets
    /// Moves on when what the library knows about the cards has to be asked for again.
    let libraryRevision: AnyHashable
    let showsBadges: Bool
    let select: (CardRow, RowCard) -> Void
    let near: (CardRow) -> Void
    let menu: (RowCard, CardRow) -> GlassMenu?
    var play: (RowCard) -> (() -> Void)? = { _ in nil }
    var isInRows: (Bool) -> Void = { _ in }
    var scrolled: (CGFloat) -> Void = { _ in }
    var entered: (String?) -> Void = { _ in }
    var nearEnd: (CardRow) -> Void = { _ in }
    var manner = CardRowsController.Manner()
    /// Whether a click on the top bar puts the focus on the rows. Not where something else comes first.
    var takesFocus = true

    @Environment(\.shellPage) private var page
    @ShellPageIsShown private var isShown

    var body: some View {
        CardRowsView(
            host: self, isShown: isShown || page?.isPrepared == true, toTop: page?.toTopRequests ?? 0,
            focus: page?.focusRequests ?? 0)
    }

    private struct CardRowsView: UIViewControllerRepresentable {
        let host: CardRowsHost
        let isShown: Bool
        let toTop: Int
        let focus: Int

        final class Coordinator {
            var toTop: Int
            var focus: Int
            var library: AnyHashable
            /// What the header was last handed over for.
            var look: AnyHashable?

            init(toTop: Int, focus: Int, library: AnyHashable) {
                self.toTop = toTop
                self.focus = focus
                self.library = library
            }
        }

        private var library: AnyHashable { AnyHashable([host.libraryRevision, AnyHashable(host.showsBadges)]) }

        func makeCoordinator() -> Coordinator { Coordinator(toTop: toTop, focus: focus, library: library) }

        func makeUIViewController(context: Context) -> CardRowsController {
            CardRowsController(stage: host.stage, actions: actions(context.environment), manner: host.manner)
        }

        private func actions(_ environment: EnvironmentValues) -> CardRowsController.Actions {
            let registry = environment.dependencies.sessionRegistry, bar = environment.shellBarScroll
            let dependencies = environment.dependencies, host = host
            return CardRowsController.Actions(
                select: host.select, near: host.near,
                menu: { card, row in
                    // The same on every page, so no page has to think of it.
                    if let title = card.request {
                        return RequestMenu.menu(for: title, dependencies) { host.select(row, card) }
                    }
                    return host.menu(card, row)
                },
                auth: { ImageAuth.snapshot(registry) },
                scrolled: { offset in
                    // Clamped, so nothing changes once the page is clearly under the bar.
                    bar?.report(min(offset, TopBarMetrics.travel))
                    host.scrolled(offset)
                },
                barHasFocus: { bar?.barHasFocus ?? false },
                isInRows: host.isInRows, play: host.play, entered: host.entered, nearEnd: host.nearEnd)
        }

        func updateUIViewController(_ controller: CardRowsController, context: Context) {
            let environment = context.environment
            controller.actions = actions(environment)
            controller.insets = UIEdgeInsets(
                top: host.safeArea.top, left: host.safeArea.leading,
                bottom: host.safeArea.bottom, right: host.safeArea.trailing)
            let look = AnyHashable([host.look, AnyHashable(host.style)])
            if context.coordinator.look != look {
                context.coordinator.look = look
                controller.set(
                    header: AnyView(host.header
                        .artworkGlowLayer()
                        .environment(\.artworkStage, controller.headerStage)
                        .environment(\.self, environment)),
                    status: host.status.map { AnyView($0.environment(\.self, environment)) })
            }
            controller.set(rows: host.rows, metrics: host.metrics, style: host.style)
            controller.isShown(isShown)

            let asked = context.coordinator
            if asked.library != library {
                asked.library = library
                controller.libraryChanged()
            }
            if asked.toTop != toTop {
                asked.toTop = toTop
                controller.returnToTop()
            }
            if asked.focus != focus {
                asked.focus = focus
                guard host.takesFocus else { return }
                DispatchQueue.main.async { controller.takeFocus() }
            }
        }
    }
}
#endif
