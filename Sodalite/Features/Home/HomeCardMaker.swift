#if !os(macOS)
import SwiftUI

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
#endif
