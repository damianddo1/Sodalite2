#if !os(macOS)
import SwiftUI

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
                id: tile.id, title: Int(tile.id).map(LibraryFilterSelection.title(ofDecade:)) ?? tile.id, picture: wide(tile.art))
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
        // On the server by Seerr's word, without the id that would open it there.
        if entry.item.owned, !entry.item.isInLibrary { card.status = .available }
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
#endif
