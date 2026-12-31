#if os(tvOS)
import SwiftUI

/// Catalog's rows on Apple TV, drawn by UIKit like the other pages' (`CardRowsPage`). They stand under the
/// section picker, which stays where it is, and the page has no light of its own.
struct CatalogRowsPage: View {
    let viewModel: CatalogViewModel
    let onSelect: (SeerrMedia) -> Void
    let onSelectFilter: (CatalogFilter) -> Void

    @Environment(\.dependencies) private var dependencies
    @Environment(\.appearanceTheme) private var theme
    @Environment(\.shellPaysLeadingInset) private var shellPaysLeading

    var body: some View {
        let scale = dependencies.appearancePreferences.cardScale
        GeometryReader { geometry in
            CardRowsHost(
                rows: viewModel.isWaitingForDiscover ? CatalogRows.blank : CatalogRows.cards(viewModel, asked: dependencies.requestStore),
                metrics: .catalog(scale: scale, shellPaysLeading: shellPaysLeading),
                style: CardPictures.Style(
                    posterWidth: LayoutMetrics.tv.posterSize.width, scale: scale, theme: theme),
                look: 0, header: EmptyView(), status: nil, stage: nil,
                safeArea: EdgeInsets(
                    top: 0, leading: geometry.safeAreaInsets.leading, bottom: 0,
                    trailing: geometry.safeAreaInsets.trailing),
                libraryRevision: 0, showsBadges: false,
                select: select, near: { _ in }, menu: { _, _ in nil },
                nearEnd: { row in
                    guard let kind = CatalogRows.Titles(rawValue: row.id)?.row else { return }
                    Task { await viewModel.loadMore(row: kind) }
                },
                manner: .init(clips: true), takesFocus: false
            )
            .ignoresSafeArea(edges: [.horizontal, .bottom])
        }
    }

    private func select(_ row: CardRow, _ card: RowCard) {
        if let titles = CatalogRows.Titles(rawValue: row.id) {
            if let media = titles.section(of: viewModel).items.first(where: { $0.stableKey == card.id }) { onSelect(media) }
            return
        }
        switch row.id {
        case CatalogRows.movieGenres:
            if let genre = viewModel.movieGenres.first(where: { "\($0.id)" == card.id }) {
                onSelectFilter(.movieGenre(id: genre.id, name: genre.name))
            }
        case CatalogRows.tvGenres:
            if let genre = viewModel.tvGenres.first(where: { "\($0.id)" == card.id }) {
                onSelectFilter(.tvGenre(id: genre.id, name: genre.name))
            }
        case CatalogRows.networks:
            if let provider = viewModel.visibleNetworks.first(where: { "\($0.id)" == card.id }) {
                onSelectFilter(.network(provider))
            }
        case CatalogRows.studios:
            if let studio = viewModel.visibleStudios.first(where: { "\($0.id)" == card.id }) {
                onSelectFilter(.movieStudio(id: studio.id, name: studio.name))
            }
        default: break
        }
    }
}

extension CardRowsMetrics {
    static func catalog(scale: CGFloat, shellPaysLeading: Bool) -> CardRowsMetrics {
        var metrics = tv(scale: scale, shellPaysLeading: shellPaysLeading)
        metrics.topWithoutHeader = 40
        // Room for the last row to come to rest where the others do.
        metrics.bottom = 160
        return metrics
    }
}

/// What Catalog's rows show.
@MainActor
enum CatalogRows {
    /// The rows of titles, in their order on the page.
    enum Titles: String, CaseIterable {
        case trending, upcomingMovies, upcomingShows, popularMovies, popularShows

        var title: String {
            switch self {
            case .trending: String(localized: "catalog.section.trending")
            case .upcomingMovies: String(localized: "catalog.section.upcomingMovies")
            case .upcomingShows: String(localized: "catalog.section.upcomingShows")
            case .popularMovies: String(localized: "catalog.section.popularMovies")
            case .popularShows: String(localized: "catalog.section.popularShows")
            }
        }

        var row: CatalogViewModel.DiscoverRow {
            switch self {
            case .trending: .trending
            case .upcomingMovies: .upcomingMovies
            case .upcomingShows: .upcomingTV
            case .popularMovies: .movies
            case .popularShows: .tv
            }
        }

        @MainActor
        func section(of vm: CatalogViewModel) -> CatalogViewModel.PagedSection {
            switch self {
            case .trending: vm.trending
            case .upcomingMovies: vm.upcomingMovies
            case .upcomingShows: vm.upcomingTV
            case .popularMovies: vm.popularMovies
            case .popularShows: vm.popularTV
            }
        }
    }

    static let movieGenres = "movieGenres", tvGenres = "tvGenres", networks = "networks", studios = "studios"

    /// Stands in, unseen, until the titles are there. They then only have to be put on cards that exist.
    static let blank = Titles.allCases.map { titles in
        CardRow(
            id: titles.rawValue, title: titles.title,
            cards: (0..<8).map { RowCard(id: "blank\($0)", title: " ", subtitle: " ") }, heading: .large)
    }

    static func cards(_ vm: CatalogViewModel, asked: RequestStore) -> [CardRow] {
        // By kind and number: a film and a show can share a TMDB number.
        var rows = Titles.allCases.map { titles in
            CardRow(
                id: titles.rawValue, title: titles.title,
                cards: titles.section(of: vm).items.map { RowCardMaker.media($0, id: $0.stableKey, asked: asked) },
                heading: .large)
        }
        rows.append(genres(vm.movieGenres, id: movieGenres, title: String(localized: "catalog.section.movieGenres")))
        rows.append(genres(vm.tvGenres, id: tvGenres, title: String(localized: "catalog.section.tvGenres")))
        rows.append(providers(
            vm.visibleNetworks, id: networks, title: String(localized: "catalog.section.networks"),
            backdrops: vm.networkBackdrops))
        rows.append(providers(
            vm.visibleStudios, id: studios, title: String(localized: "catalog.section.studios"),
            backdrops: vm.studioBackdrops))
        return rows.filter { !$0.cards.isEmpty }
    }

    private static func genres(_ genres: [SeerrGenreSlide], id: String, title: String) -> CardRow {
        CardRow(id: id, title: title, cards: genres.map { genre in
            let picture = SeerrImageURL.backdrop(path: genre.primaryBackdrop, size: .covering(ImageWidth.wideCard))
            return RowCard(
                id: "\(genre.id)", kind: .tile, title: genre.name, pictures: [picture].compactMap { $0 }, isTinted: true)
        }, heading: .large)
    }

    private static func providers(
        _ providers: [CatalogProvider], id: String, title: String, backdrops: [Int: String]
    ) -> CardRow {
        CardRow(id: id, title: title, cards: providers.map {
            RowCardMaker.provider(
                $0, picture: SeerrImageURL.backdrop(path: backdrops[$0.id], size: .covering(ImageWidth.wideCard)))
        })
    }
}
#endif
