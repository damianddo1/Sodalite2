#if os(tvOS)
import SwiftUI

/// Home on Apple TV: the banner and the rows, drawn by UIKit like the other pages' (`CardRowsPage`).
///
/// Equal while the banner shows the same thing: opening a title must not work every card out again. The
/// rows follow the view model and the discovery service by themselves.
struct HomeRowsPage<Hero: View>: View, Equatable {
    let vm: HomeViewModel
    /// What `hero` and `notice` depend on.
    let look: AnyHashable
    let hero: Hero
    /// The line above the rows about servers that did not answer.
    let notice: AnyView?
    /// Whether a row has more than it shows.
    let hasMore: (HomeRowData) -> Bool
    let onChoose: (HomeChoice) -> Void

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        MainActor.assumeIsolated { lhs.vm === rhs.vm && lhs.look == rhs.look }
    }

    @State private var stage = ArtworkStage()
    @State private var ground = HomeGround()
    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @Environment(\.appearanceTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.shellPaysLeadingInset) private var shellPaysLeading

    var body: some View {
        let scale = dependencies.appearancePreferences.cardScale
        GeometryReader { geometry in
            let height = HomeHeroCarousel.height(in: geometry.size.height)
            CardRowsHost(
                rows: contents.rows, metrics: .home(scale: scale, shellPaysLeading: shellPaysLeading),
                style: CardPictures.Style(
                    posterWidth: LayoutMetrics.tv.posterSize.width, scale: scale, theme: theme),
                look: AnyHashable([look, AnyHashable(height)]), header: hero, status: notice, stage: stage,
                safeArea: geometry.safeAreaInsets,
                libraryRevision: AnyHashable(
                    [AnyHashable(dependencies.discoveryStore.libraryRevision), AnyHashable(contents.discoveryPage?.id)]),
                showsBadges: dependencies.appearancePreferences.showPosterBadges,
                select: contents.select, near: contents.lookUp, menu: contents.menu, play: contents.play,
                isInRows: { dependencies.discoveryStore.isBrowsingHome = $0 },
                scrolled: { ground.scrolled(to: $0) },
                entered: { dependencies.watchlist.hold($0 == HomeRowType.watchlist.rawValue, by: "home") }
            )
            .environment(\.homeHeroHeight, height)
            .environment(\.showsHeroBackdrop) { ground.heroURL = $0 }
            .ignoresSafeArea()
        }
        .background { HomeRowsBackdrop(stage: stage, ground: ground) }
    }

    private var contents: HomeContents {
        HomeContents(
            vm: vm, dependencies: dependencies, appState: appState, locale: locale, hasMore: hasMore, onChoose: onChoose)
    }
}

extension CardRowsMetrics {
    /// Where the banner and the rows have always stood.
    static func home(scale: CGFloat, shellPaysLeading: Bool) -> CardRowsMetrics {
        var metrics = tv(scale: scale, shellPaysLeading: shellPaysLeading)
        metrics.top = 24
        metrics.headerGap = 64
        metrics.topWithoutHeader = 88
        return metrics
    }
}

// MARK: - Behind the rows

/// What Home's backdrop shows. An object, so that a page of the banner or a scroll changes only that.
@MainActor @Observable
final class HomeGround {
    /// The banner's page on screen, which lends the backdrop its art while no card is selected.
    var heroURL: URL?
    /// Scrolled down into the rows, where the art steps back behind the posters.
    private(set) var isDeep = false

    func scrolled(to offset: CGFloat) {
        let deep = offset > 240
        if deep != isDeep { isDeep = deep }
    }
}

private struct HomeRowsBackdrop: View {
    let stage: ArtworkStage
    let ground: HomeGround

    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @Environment(\.shellBarScroll) private var shellBarScroll
    @Environment(\.shellLeadingSlot) private var shellLeadingSlot

    /// Smaller than the banner's, since the page dims it to a hint, and never the episode's own picture
    /// where the viewer hides spoilers.
    private func backdrop(of item: JellyfinItem) -> URL? {
        let images = dependencies.jellyfinImageService
        let isVeiled = SpoilerReveal.isHidden(item, dependencies: dependencies, appState: appState, surface: .artwork)
        return isVeiled
            ? images.parentBackdropURL(for: item, maxWidth: 960) : images.backdropURL(for: item, maxWidth: 960)
    }

    var body: some View {
        HomeBackdrop(
            stage: stage, heroURL: ground.heroURL, isDeep: ground.isDeep, backdropURL: backdrop,
            onLight: { shellBarScroll?.report($0) }
        )
        .padding(.leading, -shellLeadingSlot)
    }
}
#endif
