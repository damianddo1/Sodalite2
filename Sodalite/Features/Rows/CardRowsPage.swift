#if os(tvOS)
import SwiftUI

/// Movies, Shows, a genre's page and Discover: a header and rows of cards, drawn by UIKit, with the selected title's
/// light and backdrop behind them.
///
/// Equal while it shows the same thing: a page switch must not work every card out again.
struct CardRowsPage<Header: View>: View, Equatable {
    enum Source {
        case service(DiscoveryScreenPage)
        /// Nil while there is nothing to show yet.
        case library(LocalBrowseRows?)

        var id: ObjectIdentifier? {
            switch self {
            case .service(let page): ObjectIdentifier(page)
            case .library(let rows): rows.map { ObjectIdentifier($0) }
            }
        }
    }

    enum Choice {
        case entry(DiscoveryEntry)
        case item(JellyfinItem)
        case genre(String)
        case list(id: String, title: String)
        case libraryRow(LocalBrowseRows.Row)
    }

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

    var body: some View {
        let scale = dependencies.appearancePreferences.cardScale
        GeometryReader { geometry in
            CardRowsHost(
                rows: rows, metrics: .tv(scale: scale, shellPaysLeading: shellPaysLeading),
                style: CardPictures.Style(
                    posterWidth: LayoutMetrics.tv.posterSize.width, scale: scale, theme: theme),
                look: look, header: header, status: status, stage: stage, safeArea: geometry.safeAreaInsets,
                libraryRevision: dependencies.discoveryStore.libraryRevision,
                showsBadges: dependencies.appearancePreferences.showPosterBadges,
                select: select, near: lookUp, menu: menu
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

    // MARK: - Contents

    private static var showAllID: String { "showAll" }
    private static var genresID: String { "genres" }

    private var rows: [CardRow] {
        let maker = RowCardMaker(dependencies: dependencies, userID: appState.activeUser?.id)
        switch source {
        case .service(let page):
            return page.rows.compactMap { shelf in shelf.row.map { maker.row(shelf, $0, showAllID: Self.showAllID) } }
        case .library(let local):
            guard let local else { return [] }
            var rows = local.rows.map { maker.row($0, id: Self.id(of: $0), showAllID: Self.showAllID) }
            if !local.genres.isEmpty { rows.insert(maker.genres(local.genres, id: Self.genresID), at: 0) }
            return rows
        }
    }

    private static func id(of row: LocalBrowseRows.Row) -> String { "library:\(row.kind)" }

    private func shelf(_ row: CardRow) -> DiscoveryShelf? {
        guard case .service(let page) = source else { return nil }
        return page.rows.first { $0.id == row.id }
    }

    private func select(_ row: CardRow, _ card: RowCard) {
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
    private func lookUp(_ row: CardRow) {
        let shelf = shelf(row)
        Task {
            if let shelf { await dependencies.discoveryStore.fillIn(shelf) }
            guard let userID = appState.activeUser?.id else { return }
            let items = shelf.map { $0.entries.filter(\.item.isInLibrary).map(\.card) } ?? row.cards.compactMap(\.item)
            if !items.isEmpty { await dependencies.posterBadgeStore.enrich(userID: userID, items) }
        }
    }

    /// The hold menu of the other cards on this page (`MediaContextMenu`).
    private func menu(_ card: RowCard, _ row: CardRow) -> UIMenu? {
        guard let item = card.item else { return nil }
        let marks = item.userData, isPlayed = marks?.played ?? false, isFavorite = marks?.isFavorite ?? false
        func action(_ title: String.LocalizationValue, _ symbol: String, _ run: @escaping () -> Void) -> UIAction {
            UIAction(title: String(localized: title), image: UIImage(systemName: symbol)) { _ in run() }
        }
        let open = action("detail.episode.showDetails", "info.circle") { select(row, card) }
        var changes: [UIAction] = []
        if item.type == .movie {
            changes.append(action(
                isPlayed ? "contextMenu.markUnwatched" : "contextMenu.markWatched",
                isPlayed ? "eye.slash" : "checkmark.circle"
            ) { MediaMarks.setPlayed(!isPlayed, item, dependencies) })
        }
        changes.append(action(
            isFavorite ? "contextMenu.unfavorite" : "contextMenu.favorite", isFavorite ? "heart.slash" : "heart"
        ) { MediaMarks.setFavorite(!isFavorite, item, dependencies) })
        if item.type == .movie, (marks?.playbackPositionTicks ?? 0) > 0 {
            changes.append(action("contextMenu.removeFromContinueWatching", "xmark.circle") {
                MediaMarks.clearPosition(item, dependencies)
            })
        }
        return UIMenu(children: [open, UIMenu(options: .displayInline, children: changes)])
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

/// Works out what every card shows, by the same rules as `MediaCard`, `DiscoveryCard` and `ArtworkTile`.
@MainActor
struct RowCardMaker {
    let dependencies: DependencyContainer
    let userID: String?

    func row(_ shelf: DiscoveryShelf, _ row: DiscoveryRow, showAllID: String) -> CardRow {
        let artwork = DiscoveryArtwork(images: dependencies.jellyfinImageService)
        if row.style == .tiles {
            return CardRow(id: shelf.id, title: row.title, cards: row.tiles.map {
                tile(id: $0.id, title: $0.title, picture: artwork.tile($0, serverID: shelf.serverID))
            })
        }
        let policy = dependencies.spoilerPolicy(userID: userID)
        var cards = shelf.entries.enumerated().map { index, entry in
            var card = poster(entry.card, id: entry.id, picture: artwork.poster(entry), policy: policy)
            if row.style == .ranked { card.kind = .ranked(index + 1) }
            card.backdrop = artwork.backdrop(entry, width: 960)
            card.mark = DiscoveryMark.text(for: entry.item)
            card.hasMenu = entry.item.isInLibrary
            return card
        }
        if row.hasMore { cards.append(RowCard(id: showAllID, kind: .showAll)) }
        return CardRow(id: shelf.id, title: row.title, cards: cards)
    }

    func row(_ row: LocalBrowseRows.Row, id: String, showAllID: String) -> CardRow {
        let policy = dependencies.spoilerPolicy(userID: userID)
        var cards = row.items.map { item in
            var card = poster(
                item, id: "\(item.originKey)", picture: dependencies.jellyfinImageService.posterURL(for: item),
                policy: policy)
            card.hasMenu = true
            return card
        }
        if row.items.count >= LocalBrowseRows.rowLength { cards.append(RowCard(id: showAllID, kind: .showAll)) }
        return CardRow(id: id, title: row.kind.title, cards: cards)
    }

    func genres(_ genres: [LocalBrowseRows.Genre], id: String) -> CardRow {
        let images = dependencies.jellyfinImageService
        return CardRow(id: id, title: String(localized: "library.filter.group.genres"), cards: genres.map { genre in
            tile(id: genre.id, title: genre.name, picture: genre.art.flatMap {
                images.backdropURL(for: $0, maxWidth: ImageWidth.wideCard)
                    ?? images.posterURL(for: $0, maxWidth: ImageWidth.wideCard)
            })
        })
    }

    private func tile(id: String, title: String, picture: URL?) -> RowCard {
        RowCard(id: id, kind: .tile, title: title, pictures: [picture].compactMap { $0 })
    }

    private func poster(_ item: JellyfinItem, id: String, picture: URL?, policy: SpoilerPolicy) -> RowCard {
        let appearance = dependencies.appearancePreferences, marks = item.userData
        var card = RowCard(id: id, title: policy.displayName(of: item))
        card.subtitle = item.productionYear.map(String.init) ?? ""
        card.pictures = [picture].compactMap { $0 }
        card.pills = appearance.showPosterBadges ? dependencies.posterBadgeStore.badges(for: item).pills : []
        card.rating = appearance.showPosterRating ? marks?.rating : nil
        card.isPlayed = marks?.played == true
        card.progress = ResumeIndicator.cardFraction(
            style: .poster, posterProgressEnabled: appearance.showPosterProgress,
            playedPercentage: marks?.playedPercentage, isPlayed: card.isPlayed,
            playbackPositionTicks: marks?.playbackPositionTicks
        ).map { RowCard.Progress(fraction: $0, remaining: item.resumeRemainingTicks?.ticksToDurationDisplay) }
        card.item = item
        if item.type == .series { card.symbol = "tv" }
        return card
    }
}

// MARK: - Into UIKit

/// Its own view, so that what the shell says to a page does not work the rows out again.
private struct CardRowsHost<Header: View>: View {
    let rows: [CardRow]
    let metrics: CardRowsMetrics
    let style: CardPictures.Style
    let look: AnyHashable
    let header: Header
    let status: AnyView?
    let stage: ArtworkStage
    let safeArea: EdgeInsets
    let libraryRevision: Int
    let showsBadges: Bool
    let select: (CardRow, RowCard) -> Void
    let near: (CardRow) -> Void
    let menu: (RowCard, CardRow) -> UIMenu?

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

        private var library: AnyHashable { AnyHashable([host.libraryRevision, host.showsBadges ? 1 : 0]) }

        func makeCoordinator() -> Coordinator { Coordinator(toTop: toTop, focus: focus, library: library) }

        func makeUIViewController(context: Context) -> CardRowsController {
            CardRowsController(stage: host.stage, actions: actions(context.environment))
        }

        private func actions(_ environment: EnvironmentValues) -> CardRowsController.Actions {
            let registry = environment.dependencies.sessionRegistry, bar = environment.shellBarScroll
            return CardRowsController.Actions(
                select: host.select, near: host.near, menu: host.menu,
                auth: { ImageAuth.snapshot(registry) },
                scrolled: { bar?.report($0) },
                barHasFocus: { bar?.barHasFocus ?? false })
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
                    header: AnyView(host.header.environment(\.self, environment)),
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
                DispatchQueue.main.async { controller.takeFocus() }
            }
        }
    }
}
#endif
