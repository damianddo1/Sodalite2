import Foundation

/// The signed-in person's watchlist as the service sends it, newest first.
nonisolated struct DiscoveryWatchlist: Codable, Sendable, Equatable {
    var items: [DiscoveryItem]

    /// What adding or removing answers.
    struct Change: Decodable, Sendable {
        let saved: Bool
    }

    enum CodingKeys: String, CodingKey { case items }

    init(items: [DiscoveryItem]) { self.items = items }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = try c.decode(DiscoveryList<DiscoveryItem>.self, forKey: .items).elements.uniqued(by: \.key)
    }
}

/// A title as the watchlist is told about it, and what its card shows until the service has described it.
nonisolated struct WatchlistTitle: Sendable, Equatable {
    let item: DiscoveryItem
    var key: String { item.key }

    init(_ item: DiscoveryItem) { self.item = item }

    /// Nil for anything but a film or a show.
    init?(_ item: JellyfinItem, serverID: String) {
        guard let key = DiscoveryKey.watchlist(for: item, serverID: serverID) else { return nil }
        // A title of another combined server has no pictures and no page to open on this one.
        let isHere = !item.id.hasPrefix(DiscoveryKey.standIn) && (item.serverID == nil || item.serverID == serverID)
        var images = DiscoveryImages()
        if isHere {
            images.source = .jellyfin
            images.poster = item.imageTags?.primary == nil ? .none : .inLibrary
            images.logo = item.imageTags?.logo == nil ? .none : .inLibrary
            images.backdrop = item.backdropImageTags?.isEmpty == false ? .inLibrary : .none
        }
        self.item = DiscoveryItem(
            key: key, type: item.type == .movie ? .movie : .series, title: item.name, year: item.productionYear,
            jellyfinID: isHere ? item.id : nil, tmdbID: item.tmdbID, status: isHere ? .owned : .available, images: images)
    }

    init?(_ title: RequestTitle) {
        guard let key = DiscoveryKey.make(title.key.type == .movie ? .movie : .series, tmdbID: title.key.tmdbID) else { return nil }
        var images = DiscoveryImages()
        images.source = .tmdb
        images.poster = title.poster.map { .path($0) } ?? .none
        item = DiscoveryItem(
            key: key, type: title.key.type == .movie ? .movie : .series, title: title.name,
            year: title.year.flatMap { Int($0) }, jellyfinID: nil, tmdbID: title.key.tmdbID,
            status: title.listed == nil ? .available : .requested, images: images)
    }
}

nonisolated extension DiscoveryItem {
    /// What is known of a title before the service has described it.
    init(
        key: String, type: Kind, title: String, year: Int?, jellyfinID: String?, tmdbID: Int?, status: Status,
        images: DiscoveryImages, releaseDate: String? = nil, runtimeMinutes: Int? = nil, certification: String? = nil,
        genres: [String] = [], overview: String? = nil, imdb: Score? = nil, critics: Double? = nil, owned: Bool? = nil,
        reason: String? = nil
    ) {
        self.key = key
        self.type = type
        self.title = title
        self.year = year
        self.owned = owned ?? (jellyfinID != nil)
        self.jellyfinID = jellyfinID.flatMap(Self.checkedLibraryID)
        self.tmdbID = tmdbID
        self.status = status
        self.releaseDate = releaseDate
        self.runtimeMinutes = runtimeMinutes
        self.certification = certification
        self.genres = genres
        self.overview = overview
        self.imdb = imdb
        self.critics = critics
        self.images = images
        self.reason = reason
    }
}
