#if !os(macOS)
import SwiftUI

/// What was chosen on Home, for the page to act on.
enum HomeChoice {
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

/// Home's rows and what its cards do, for whoever draws them: Apple TV's page and the iPhone's.
@MainActor
struct HomeContents {
    let vm: HomeViewModel
    let dependencies: DependencyContainer
    let appState: AppState
    let locale: Locale
    /// Whether a row has more than it shows.
    let hasMore: (HomeRowData) -> Bool
    let onChoose: (HomeChoice) -> Void

    private static var showAllID: String { "showAll" }

    var discoveryPage: DiscoveryScreenPage? {
        dependencies.discoveryStore.screenPage(.home, for: appState.cacheIdentity)
    }

    private var sections: [HomeSection] {
        vm.orderedSections(
            with: discoveryPage?.rows ?? [], watchlist: dependencies.watchlist.shelf(for: appState.cacheIdentity))
    }

    private var rules: HomeRowRules { HomeRowRules(vm: vm, dependencies: dependencies, appState: appState) }

    var rows: [CardRow] {
        let maker = HomeCardMaker(
            cards: RowCardMaker(dependencies: dependencies, userID: appState.activeUser?.id),
            rules: rules, locale: locale, showAllID: Self.showAllID)
        return sections.compactMap { section in
            if case .media(let row) = section { return maker.row(row, id: section.id, hasMore: hasMore(row)) }
            return maker.row(section)
        }
    }

    private func section(_ row: CardRow) -> HomeSection? { sections.first { $0.id == row.id } }

    func select(_ row: CardRow, _ card: RowCard) {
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
    func lookUp(_ row: CardRow) {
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

    func menu(_ card: RowCard, _ row: CardRow) -> GlassMenu? {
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
    func play(_ card: RowCard) -> (() -> Void)? {
        guard card.hasMenu, let item = card.item, PlayMediaItemAction.plays(item),
              dependencies.musicPlaybackCoordinator.currentItem == nil else { return nil }
        return { onChoose(.play(item, fromBeginning: false)) }
    }
}
#endif
