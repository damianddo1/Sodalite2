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
                libraryRevision: AnyHashable([AnyHashable(dependencies.discoveryStore.libraryRevision), AnyHashable(pageID)]),
                showsBadges: dependencies.appearancePreferences.showPosterBadges,
                select: select, near: lookUp, menu: menu,
                entered: { if isLibrary { dependencies.watchlist.hold($0 == Self.watchlistID, by: "library") } }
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

    private var pageID: UUID? { if case .service(let page) = source { page.id } else { nil } }

    private static var showAllID: String { "showAll" }
    private static var genresID: String { "genres" }
    private static var watchlistID: String { "watchlist" }

    private var isLibrary: Bool { if case .shelf = source { true } else { false } }
    /// Only the Library page has it.
    private var watchlist: DiscoveryShelf? {
        isLibrary ? dependencies.watchlist.shelf(for: appState.cacheIdentity) : nil
    }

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
    private func lookUp(_ row: CardRow) {
        let shelf = shelf(row)
        Task {
            if let shelf { await dependencies.discoveryStore.fillIn(shelf) }
            if isLibrary, row.id == Self.watchlistID { await dependencies.watchlist.fillIn() }
            guard let userID = appState.activeUser?.id else { return }
            let items = shelf.map { $0.entries.filter(\.item.isInLibrary).map(\.card) } ?? row.cards.compactMap(\.item)
            if !items.isEmpty { await dependencies.posterBadgeStore.enrich(userID: userID, items) }
        }
    }

    private func menu(_ card: RowCard, _ row: CardRow) -> GlassMenu? {
        card.item.map { RowCardMenu.menu(for: $0, dependencies, ways: .init(open: { _ in select(row, card) })) }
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
            var card = self.entry(entry, artwork: artwork, policy: policy)
            if row.style == .ranked { card.kind = .ranked(index + 1) }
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

    func row(_ row: LibraryShelf.Row, showAllID: String) -> CardRow {
        let policy = dependencies.spoilerPolicy(userID: userID), images = dependencies.jellyfinImageService
        var cards = row.items.map { item in
            var card = poster(item, id: item.originKey, picture: images.posterURL(for: item), policy: policy)
            card.hasMenu = true
            return card
        }
        if cards.count >= LibraryShelf.rowLength { cards.append(RowCard(id: showAllID, kind: .showAll)) }
        cards += row.tiles.map { tile in
            switch row.kind {
            case .studios: studio(tile)
            case .decades: self.tile(
                id: tile.id, title: Int(tile.id).map(LibraryFilterBar.decadeTitle) ?? tile.id, picture: wide(tile.art))
            default: self.tile(id: tile.id, title: tile.id, picture: wide(tile.art))
            }
        }
        return CardRow(id: row.kind.rawValue, title: row.kind.title, cards: cards)
    }

    /// As long as the Library's own rows.
    static let watchlistLength = LibraryShelf.rowLength

    /// Show All also stands at the end of a short list that has both films and shows: it leads to the one
    /// place where they can be told apart.
    func watchlist(_ shelf: DiscoveryShelf, id: String, title: String, showAllID: String) -> CardRow {
        let artwork = DiscoveryArtwork(images: dependencies.jellyfinImageService)
        let policy = dependencies.spoilerPolicy(userID: userID)
        var cards = shelf.entries.prefix(Self.watchlistLength).map { entry($0, artwork: artwork, policy: policy) }
        if shelf.entries.count > Self.watchlistLength || Set(shelf.entries.map(\.item.type)).count > 1 {
            cards.append(RowCard(id: showAllID, kind: .showAll))
        }
        return CardRow(id: id, title: title, cards: cards)
    }

    private func wide(_ item: JellyfinItem?) -> URL? {
        let images = dependencies.jellyfinImageService
        return item.flatMap {
            images.backdropURL(for: $0, maxWidth: ImageWidth.wideCard) ?? images.posterURL(for: $0, maxWidth: ImageWidth.wideCard)
        }
    }

    /// The server's picture of a studio is its logo on a ground of its own. One that has only a bare
    /// logo gets the app's, and one with neither its name.
    private func studio(_ tile: LibraryShelf.Tile) -> RowCard {
        func picture(_ type: ImageType, _ tag: String?) -> URL? {
            guard let art = tile.art, let tag else { return nil }
            return dependencies.jellyfinImageService.imageURL(
                itemID: art.id, serverID: art.serverID, imageType: type, tag: tag, maxWidth: ImageWidth.wideCard)
        }
        let tags = tile.art?.imageTags
        if let thumb = picture(.thumb, tags?.thumb) {
            return RowCard(id: tile.id, kind: .library(showsName: false), title: tile.id, pictures: [thumb], symbol: "building.2")
        }
        return RowCard(
            id: tile.id, kind: .provider(logo: picture(.logo, tags?.logo) ?? picture(.primary, tags?.primary)), title: tile.id)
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

    func entry(_ entry: DiscoveryEntry, artwork: DiscoveryArtwork, policy: SpoilerPolicy) -> RowCard {
        var card = poster(entry.card, id: entry.id, picture: artwork.poster(entry), policy: policy)
        card.backdrop = artwork.backdrop(entry, width: 960)
        card.mark = DiscoveryMark.text(for: entry.item, asked: dependencies.requestStore)
        card.hasMenu = entry.item.isInLibrary
        card.request = RequestTitle(entry.item)
        return card
    }

    /// A title Seerr knows, as `SeerrMediaCard` shows it. `picture` is one from elsewhere.
    static func media(_ media: SeerrMedia, id: String, picture: URL? = nil, asked: RequestStore) -> RowCard {
        let picture = picture ?? SeerrImageURL.poster(path: media.posterPath, size: .covering(ImageWidth.card))
        let title = RequestTitle(media)
        let status = title.flatMap(asked.status(of:))
        var card = RowCard(
            id: id, title: media.displayTitle, subtitle: media.displayYear ?? "", pictures: [picture].compactMap { $0 },
            status: status == .unknown ? nil : status, symbol: media.symbol)
        card.request = title
        return card
    }

    static func provider(_ provider: CatalogProvider, picture: URL?) -> RowCard {
        RowCard(
            id: "\(provider.id)", kind: .provider(logo: SeerrImageURL.duotoneLogo(path: provider.logoPath)),
            title: provider.name, pictures: [picture].compactMap { $0 })
    }

    func tile(id: String, title: String, picture: URL?) -> RowCard {
        RowCard(id: id, kind: .tile, title: title, pictures: [picture].compactMap { $0 })
    }

    /// `style` is the picture's shape, and with `.landscape` the words are on it.
    func poster(
        _ item: JellyfinItem, id: String, picture: URL?, policy: SpoilerPolicy, style: MediaCardStyle = .poster
    ) -> RowCard {
        let appearance = dependencies.appearancePreferences, marks = item.userData
        var card = RowCard(id: id, title: policy.displayName(of: item))
        if style == .landscape { card.kind = .wide }
        card.subtitle = item.productionYear.map(String.init) ?? ""
        card.pictures = [picture].compactMap { $0 }
        // An album has no picture to describe.
        if style != .square {
            card.pills = appearance.showPosterBadges ? dependencies.posterBadgeStore.badges(for: item).pills : []
            card.rating = appearance.showPosterRating ? marks?.rating : nil
        }
        card.isPlayed = marks?.played == true
        card.progress = ResumeIndicator.cardFraction(
            style: style, posterProgressEnabled: appearance.showPosterProgress,
            playedPercentage: marks?.playedPercentage, isPlayed: card.isPlayed,
            playbackPositionTicks: marks?.playbackPositionTicks
        ).map { RowCard.Progress(fraction: $0, remaining: item.resumeRemainingTicks?.ticksToDurationDisplay) }
        card.item = item
        card.symbol = MediaCard.symbol(for: item.type)
        return card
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
