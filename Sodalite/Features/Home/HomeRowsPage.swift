#if os(tvOS)
import SwiftUI

/// Home on Apple TV: the banner and the rows, drawn by UIKit like the other pages' (`CardRowsPage`).
///
/// Equal while the banner shows the same thing: opening a title must not work every card out again. The
/// rows follow the view model and the discovery service by themselves.
struct HomeRowsPage<Hero: View>: View, Equatable {
    enum Choice {
        case item(JellyfinItem)
        case catalog(SeerrMedia)
        case entry(DiscoveryEntry)
        case list(DiscoveryListRef)
        case watchlist
        case tag(TagCardData, HomeRowType)
        case provider(CatalogProvider)
        case library(JellyfinLibrary)
        case allOf(HomeRowData)
        case play(JellyfinItem, fromBeginning: Bool)
        case hideShow(JellyfinItem)
        case removeHistory(JellyfinItem)
    }

    let vm: HomeViewModel
    /// What `hero` and `notice` depend on.
    let look: AnyHashable
    let hero: Hero
    /// The line above the rows about servers that did not answer.
    let notice: AnyView?
    /// Whether a row has more than it shows.
    let hasMore: (HomeRowData) -> Bool
    let onChoose: (Choice) -> Void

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
                rows: rows, metrics: .home(scale: scale, shellPaysLeading: shellPaysLeading),
                style: CardPictures.Style(
                    posterWidth: LayoutMetrics.tv.posterSize.width, scale: scale, theme: theme),
                look: AnyHashable([look, AnyHashable(height)]), header: hero, status: notice, stage: stage,
                safeArea: geometry.safeAreaInsets,
                libraryRevision: AnyHashable(
                    [AnyHashable(dependencies.discoveryStore.libraryRevision), AnyHashable(discoveryPage?.id)]),
                showsBadges: dependencies.appearancePreferences.showPosterBadges,
                select: select, near: lookUp, menu: menu, play: play,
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

    // MARK: - Contents

    private static var showAllID: String { "showAll" }

    private var discoveryPage: DiscoveryScreenPage? {
        dependencies.discoveryStore.screenPage(.home, for: appState.cacheIdentity)
    }

    private var sections: [HomeSection] { 
        vm.orderedSections(
            with: discoveryPage?.rows ?? [], watchlist: dependencies.watchlist.shelf(for: appState.cacheIdentity))
    }

    private var rules: HomeRowRules { HomeRowRules(vm: vm, dependencies: dependencies, appState: appState) }

    private var rows: [CardRow] {
        let maker = HomeCardMaker(
            cards: RowCardMaker(dependencies: dependencies, userID: appState.activeUser?.id),
            rules: rules, locale: locale, showAllID: Self.showAllID)
        return sections.compactMap { section in
            if case .media(let row) = section { return maker.row(row, id: section.id, hasMore: hasMore(row)) }
            return maker.row(section)
        }
    }

    private func section(_ row: CardRow) -> HomeSection? { sections.first { $0.id == row.id } }

    private func select(_ row: CardRow, _ card: RowCard) {
        switch section(row) {
        case .media(let data):
            if card.kind == .showAll {
                onChoose(.allOf(data))
            } else if let item = data.type == .upcoming ? card.item.flatMap(HomeRowRules.opened(byUpcoming:)) : card.item {
                onChoose(.item(item))
            }
        case .tags(let data):
            if let tag = data.tags.first(where: { $0.id == card.id }) { onChoose(.tag(tag, data.type)) }
        case .discoverProviders:
            if let provider = rules.providers.first(where: { "\($0.id)" == card.id }) { onChoose(.provider(provider)) }
        case .libraries(let libraries):
            if let library = libraries.first(where: { $0.originKey == card.id }) { onChoose(.library(library)) }
        case .trakt(let data):
            switch data.entries.first(where: { $0.id == card.id }) {
            case .owned(let item): onChoose(.item(item))
            case .catalog(_, let media): onChoose(.catalog(media))
            case nil: break
            }
        case .discovery(let shelf):
            if card.kind == .showAll, let row = shelf.row {
                onChoose(.list(DiscoveryListRef(id: row.id, title: row.title)))
            } else if let entry = shelf.entries.first(where: { $0.id == card.id }) {
                onChoose(.entry(entry))
            } else if let tile = shelf.row?.tiles.first(where: { $0.id == card.id }), let list = tile.rowId {
                onChoose(.list(DiscoveryListRef(id: list, title: tile.title)))
            }
        case .watchlist(let shelf):
            if card.kind == .showAll {
                onChoose(.watchlist)
            } else if let entry = shelf.entries.first(where: { $0.id == card.id }) {
                onChoose(.entry(entry))
            }
        case nil: break
        }
    }

    /// Asked for as a row comes near the screen: watched marks, then quality badges.
    private func lookUp(_ row: CardRow) {
        guard let section = section(row) else { return }
        Task {
            var items = row.cards.filter(\.hasMenu).compactMap(\.item)
            if case .discovery(let shelf) = section {
                await dependencies.discoveryStore.fillIn(shelf)
                items = shelf.entries.filter(\.item.isInLibrary).map(\.card)
            }
            if case .watchlist(let shelf) = section {
                await dependencies.watchlist.fillIn()
                items = shelf.entries.prefix(RowCardMaker.watchlistLength).filter(\.item.isInLibrary).map(\.card)
            }
            guard let userID = appState.activeUser?.id, !items.isEmpty else { return }
            await dependencies.posterBadgeStore.enrich(userID: userID, items)
        }
    }

    private func menu(_ card: RowCard, _ row: CardRow) -> GlassMenu? {
        guard let item = card.item, let section = section(row) else { return nil }
        var ways = RowCardMenu.Ways(open: { onChoose(.item($0)) })
        ways.play = { onChoose(.play($0, fromBeginning: $1)) }
        switch section {
        case .discovery, .watchlist: ways.open = { _ in select(row, card) }
        case .media(let data) where data.type == .continueWatching || data.type == .nextUp:
            ways.hideShow = { onChoose(.hideShow($0)) }
            ways.removeHistory = { onChoose(.removeHistory($0)) }
        default: break
        }
        return RowCardMenu.menu(for: item, dependencies, ways: ways)
    }

    /// The remote's Play button on a card. Music in the background keeps the button it already had.
    private func play(_ card: RowCard) -> (() -> Void)? {
        guard card.hasMenu, let item = card.item, PlayMediaItemAction.plays(item),
              dependencies.musicPlaybackCoordinator.currentItem == nil else { return nil }
        return { onChoose(.play(item, fromBeginning: false)) }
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

/// Works out what Home's cards show, by the same rules as the rows it has on the other devices.
@MainActor
struct HomeCardMaker {
    let cards: RowCardMaker
    let rules: HomeRowRules
    let locale: Locale
    let showAllID: String

    private var dependencies: DependencyContainer { cards.dependencies }
    private var policy: SpoilerPolicy { dependencies.spoilerPolicy(userID: cards.userID) }
    private var scale: CGFloat { dependencies.appearancePreferences.cardScale }

    private func size(_ style: MediaCardStyle) -> CGSize {
        let size = LayoutMetrics.tv.size(for: style)
        return CGSize(width: size.width * scale, height: size.height * scale)
    }

    /// Every section but a `.media` one. Nil where there is nothing to show.
    func row(_ section: HomeSection) -> CardRow? {
        switch section {
        case .media: nil
        case .tags(let data):
            CardRow(id: section.id, title: title(data.type, custom: data.id), cards: data.tags.map {
                cards.tile(id: $0.id, title: $0.name, picture: $0.backdropURL)
            })
        case .discoverProviders: providers(id: section.id)
        case .libraries(let libraries):
            CardRow(
                id: section.id, title: title(.myMedia, custom: HomeRowType.myMedia.rawValue),
                cards: libraries.map(library))
        case .trakt(let data): trakt(data, id: section.id)
        case .discovery(let shelf):
            shelf.row.map {
                let row = cards.row(shelf, $0, showAllID: showAllID)
                return CardRow(id: section.id, title: row.title, cards: row.cards)
            }
        case .watchlist(let shelf):
            cards.watchlist(shelf, id: section.id, title: title(.watchlist, custom: section.id), showAllID: showAllID)
        }
    }

    private func title(_ type: HomeRowType, custom id: String) -> String {
        rules.vm.customTitle(forRow: id) ?? String(localized: type.localizedTitle)
    }

    func row(_ row: HomeRowData, id: String, hasMore: Bool) -> CardRow {
        let title = rules.heading(of: row) ?? String(localized: row.type.localizedTitle)
        if row.type == .upcoming { return CardRow(id: id, title: title, cards: row.items.map { upcoming($0, in: row) }) }
        let style = ArtworkShape.style(for: row.items, default: row.type.cardStyle), policy = policy
        let ownSize = style == .landscape ? rules.continueWatchingSize(row.type)?.cardSize : nil
        let size = ownSize ?? size(style)
        // Show-level art gives nothing away.
        let veils = rules.image(row.type) == .still
        var result = row.items.map { item in
            var card = cards.poster(
                item, id: item.originKey, picture: rules.picture(of: item, in: row.type), policy: policy, style: style)
            card.size = size
            card.hasOwnSize = ownSize != nil
            if let fallback = rules.fallback(of: item, in: row.type) { card.pictures.append(fallback) }
            card.isVeiled = veils && policy.isHidden(item, surface: .artwork)
            card.hasMenu = true
            words(&card, item, server: rules.vm.serverLabel(forItem: item, in: row), policy)
            return card
        }
        if hasMore { result.append(RowCard(id: showAllID, kind: .showAll, size: size)) }
        return CardRow(id: id, title: title, cards: result)
    }

    /// The show leads on an episode's wide card; under a poster it is the second line.
    private func words(_ card: inout RowCard, _ item: JellyfinItem, server: String?, _ policy: SpoilerPolicy) {
        if item.type == .episode, let series = item.seriesName {
            if card.kind == .wide {
                card.title = series
                card.subtitle = EpisodeMetadataFormatter.label(
                    season: item.parentIndexNumber, episode: item.indexNumber, title: policy.visibleTitle(of: item))
            } else {
                card.subtitle = EpisodeMetadataFormatter.label(
                    seriesName: series, season: item.parentIndexNumber, episode: nil, title: nil)
            }
        }
        if let server { card.subtitle = server }
    }

    /// An announced episode. Its number only: the title of one nobody has seen is what the spoiler
    /// settings hold back.
    private func upcoming(_ item: JellyfinItem, in row: HomeRowData) -> RowCard {
        var card = RowCard(id: item.originKey, size: size(.landscape), title: item.seriesName ?? item.name)
        card.subtitle = rules.vm.serverLabel(forItem: item, in: row)
            ?? EpisodeMetadataFormatter.seasonEpisode(season: item.parentIndexNumber, episode: item.indexNumber)
        card.pictures = [rules.picture(of: item, in: row.type)].compactMap { $0 }
        card.airs = HomeUpcoming.badge(for: item.premiereDate, now: Date(), calendar: .current, locale: locale)
        card.symbol = "calendar"
        card.item = item
        return card
    }

    private func library(_ library: JellyfinLibrary) -> RowCard {
        RowCard(
            id: library.originKey, kind: .library(showsName: dependencies.appearancePreferences.showLibraryNames),
            title: library.name,
            pictures: [dependencies.jellyfinImageService.libraryArtworkURL(for: library)].compactMap { $0 },
            server: rules.vm.serverLabel(forLibrary: library), symbol: library.tileSymbol)
    }

    private func providers(id: String) -> CardRow? {
        let providers = rules.providers
        guard !providers.isEmpty else { return nil }
        let title = title(.discoverProviders, custom: HomeRowType.discoverProviders.rawValue)
        return CardRow(id: id, title: title, cards: providers.map {
            RowCardMaker.provider($0, picture: rules.vm.providerBackdrops[$0.id])
        })
    }

    private func trakt(_ row: TraktHomeRowData, id: String) -> CardRow {
        let policy = policy
        let title = row.type == .traktWatchlist ? title(row.type, custom: row.type.rawValue) : row.listName
        return CardRow(id: id, title: title ?? String(localized: row.type.localizedTitle), cards: row.entries.map { entry in
            switch entry {
            case .owned(let item):
                var card = cards.poster(item, id: entry.id, picture: rules.picture(of: item, in: row.type), policy: policy)
                    card.hasMenu = true
                return card
            case .catalog(let listed, let media):
                return RowCardMaker.media(
                    media, id: entry.id, picture: listed.posterURL, asked: dependencies.requestStore)
            }
        })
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
