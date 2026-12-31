#if !os(macOS)
import SwiftUI

/// The rows of Movies, Shows, a genre's page, Discover and Library, and what a card in them does. The Apple TV and
/// the iPhone draw them each in their own way.
@MainActor
struct CardRowsContents {
    enum Source {
        case service(DiscoveryScreenPage)
        /// Nil while there is nothing to show yet.
        case library(LocalBrowseRows?)
        /// The Library page's own rows, and nil while there is nothing to show yet.
        case shelf(LibraryShelf?)

        var id: ObjectIdentifier? {
            switch self {
            case .service(let page): ObjectIdentifier(page)
            case .library(let rows): rows.map { ObjectIdentifier($0) }
            case .shelf(let shelf): shelf.map { ObjectIdentifier($0) }
            }
        }
    }

    enum Choice {
        case entry(DiscoveryEntry)
        case item(JellyfinItem)
        case genre(String)
        case list(id: String, title: String)
        case libraryRow(LocalBrowseRows.Row)
        /// A tile of a Library row, or without one its See All.
        case shelf(LibraryShelf.Kind, tile: String?)
        case watchlist
    }

    let source: Source
    let dependencies: DependencyContainer
    let appState: AppState
    let onChoose: (Choice) -> Void

    var pageID: UUID? { if case .service(let page) = source { page.id } else { nil } }

    private static var showAllID: String { "showAll" }
    private static var genresID: String { "genres" }
    static var watchlistID: String { "watchlist" }

    var isLibrary: Bool { if case .shelf = source { true } else { false } }
    /// Only the Library page has it.
    private var watchlist: DiscoveryShelf? {
        isLibrary ? dependencies.watchlist.shelf(for: appState.cacheIdentity) : nil
    }

    var rows: [CardRow] {
        let maker = RowCardMaker(dependencies: dependencies, userID: appState.activeUser?.id)
        switch source {
        case .service(let page):
            return page.rows.compactMap { shelf in shelf.row.map { maker.row(shelf, $0, showAllID: Self.showAllID) } }
        case .library(let local):
            guard let local else { return [] }
            var rows = local.rows.map { maker.row($0, id: Self.id(of: $0), showAllID: Self.showAllID) }
            if !local.genres.isEmpty { rows.insert(maker.genres(local.genres, id: Self.genresID), at: 0) }
            return rows
        case .shelf(let shelf):
            guard let shelf else { return [] }
            var rows = shelf.rows.map { maker.row($0, showAllID: Self.showAllID) }
            if let watchlist {
                let place = rows.firstIndex { $0.id == LibraryShelf.Kind.recentlyAdded.rawValue }.map { $0 + 1 } ?? 0
                rows.insert(maker.watchlist(
                    watchlist, id: Self.watchlistID, title: String(localized: "watchlist.title"),
                    showAllID: Self.showAllID), at: place)
            }
            return rows
        }
    }

    private static func id(of row: LocalBrowseRows.Row) -> String { "library:\(row.kind)" }

    private func shelf(_ row: CardRow) -> DiscoveryShelf? {
        guard case .service(let page) = source else { return nil }
        return page.rows.first { $0.id == row.id }
    }

    func select(_ row: CardRow, _ card: RowCard) {
        if let shelf = shelf(row) {
            if card.kind == .showAll, let row = shelf.row {
                onChoose(.list(id: row.id, title: row.title))
            } else if let entry = shelf.entries.first(where: { $0.id == card.id }) {
                onChoose(.entry(entry))
            } else if let tile = shelf.row?.tiles.first(where: { $0.id == card.id }) {
                if let list = tile.rowId {
                    onChoose(.list(id: list, title: tile.title))
                } else if let genre = tile.genre {
                    onChoose(.genre(genre))
                }
            }
            return
        }
        if isLibrary, row.id == Self.watchlistID {
            if card.kind == .showAll {
                onChoose(.watchlist)
            } else if let entry = watchlist?.entries.first(where: { $0.id == card.id }) {
                onChoose(.entry(entry))
            }
            return
        }
        if case .shelf = source, let kind = LibraryShelf.Kind(rawValue: row.id) {
            onChoose(card.item.map { .item($0) } ?? .shelf(kind, tile: card.kind == .showAll ? nil : card.id))
            return
        }
        guard case .library(let local?) = source else { return }
        if row.id == Self.genresID {
            onChoose(.genre(card.title))
        } else if card.kind == .showAll, let row = local.rows.first(where: { Self.id(of: $0) == row.id }) {
            onChoose(.libraryRow(row))
        } else if let item = card.item {
            onChoose(.item(item))
        }
    }

    /// What the other rows ask for as they come near the screen: watched marks, then quality badges.
    func lookUp(_ row: CardRow) {
        let shelf = shelf(row)
        Task {
            if let shelf { await dependencies.discoveryStore.fillIn(shelf) }
            if isLibrary, row.id == Self.watchlistID { await dependencies.watchlist.fillIn() }
            guard let userID = appState.activeUser?.id else { return }
            let items = shelf.map { $0.entries.filter(\.item.isInLibrary).map(\.card) } ?? row.cards.compactMap(\.item)
            if !items.isEmpty { await dependencies.posterBadgeStore.enrich(userID: userID, items) }
        }
    }

    func menu(_ card: RowCard, _ row: CardRow) -> GlassMenu? {
        card.item.map { RowCardMenu.menu(for: $0, dependencies, ways: .init(open: { _ in select(row, card) })) }
    }
}
#endif
