import Foundation

extension JellyfinItem {
    /// Stands in for a picture's tag, which the discovery service does not send. Jellyfin only uses
    /// the tag to decide how long a picture may be kept, and serves the current one either way.
    private static let untagged = "discovery"

    /// A discovery title as the app's own cards, banner and details page take one. Complete enough
    /// to draw and to open; the viewer's own state (watched, favourite) comes with the library's copy.
    init(discovery item: DiscoveryItem, serverID: String) {
        let images = item.isInLibrary && item.images.source == .jellyfin ? item.images : DiscoveryImages()
        self.id = item.isInLibrary ? item.jellyfinID! : DiscoveryKey.standIn + item.key
        self.name = item.title
        self.sortName = nil
        self.originalTitle = nil
        self.overview = item.overview
        self.type = item.type == .movie ? .movie : .series
        self.seriesName = nil
        self.seriesId = nil
        self.seasonId = nil
        self.parentIndexNumber = nil
        self.indexNumber = nil
        self.productionYear = item.year
        self.communityRating = item.imdb?.score
        self.criticRating = nil
        self.officialRating = item.certification
        self.runTimeTicks = item.runtimeMinutes.map { Int64($0) * 60 * 10_000_000 }
        self.premiereDate = item.releaseDate
        self.endDate = nil
        self.status = nil
        self.genres = item.genres
        self.taglines = nil
        self.imageTags = ImageTags(
            primary: images.poster == .inLibrary ? Self.untagged : nil,
            backdrop: nil, thumb: nil,
            logo: images.logo == .inLibrary ? Self.untagged : nil,
            banner: nil
        )
        self.backdropImageTags = images.backdrop == .inLibrary ? [Self.untagged] : nil
        self.parentBackdropImageTags = nil
        self.userData = nil
        self.mediaStreams = nil
        self.mediaSources = nil
        self.people = nil
        self.studios = nil
        self.collectionType = nil
        self.childCount = nil
        self.localTrailerCount = nil
        self.specialFeatureCount = nil
        self.seriesPrimaryImageTag = nil
        self.providerIds = item.tmdbID.map { ["Tmdb": String($0)] } ?? [:]
        self.chapters = nil
        self.trickplay = nil
        self.albumArtist = nil
        self.artists = nil
        self.albumId = nil
        self.albumPrimaryImageTag = nil
        self.serverID = serverID
    }
}

/// One title on a discovery page.
struct DiscoveryEntry: Identifiable, Hashable {
    let item: DiscoveryItem
    /// What the cards draw: made from the service's answer first, then the library's own copy, which
    /// knows what the viewer has watched.
    private(set) var card: JellyfinItem

    var id: String { item.key }

    init(_ item: DiscoveryItem, serverID: String) {
        self.item = item
        card = JellyfinItem(discovery: item, serverID: serverID)
    }

    /// The library is asked for little (`homeRowFields`), so its copy comes without a story and genres.
    /// Those stay as the service sent them, and so does the score, which would change in plain sight.
    mutating func take(_ copy: JellyfinItem) {
        var new = copy
        new.overview = card.overview ?? copy.overview
        new.genres = card.genres?.isEmpty == false ? card.genres : copy.genres
        new.communityRating = card.communityRating ?? copy.communityRating
        card = new
    }

    /// Equality stays complete (a card has to redraw once its watched mark arrives); this only sorts.
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// A discovery title's pictures. Jellyfin's go through the app's image code, which signs them in;
/// TMDB's are plain public addresses and are never given the sign-in (`ImageAuth` matches by server).
struct DiscoveryArtwork {
    let images: JellyfinImageService

    func poster(_ entry: DiscoveryEntry) -> URL? {
        switch entry.item.images.source {
        case .jellyfin:
            guard entry.item.isInLibrary, entry.item.images.poster == .inLibrary else { return nil }
            return library(entry, .primary, width: ImageWidth.card)
        case .tmdb: return SeerrImageURL.poster(path: entry.item.images.poster.path, size: .w500)
        case nil: return nil
        }
    }

    func backdrop(_ entry: DiscoveryEntry, width: Int = ImageWidth.fullBleed) -> URL? {
        switch entry.item.images.source {
        case .jellyfin:
            guard entry.item.isInLibrary, entry.item.images.backdrop == .inLibrary else { return nil }
            return library(entry, .backdrop, width: width)
        case .tmdb: return SeerrImageURL.backdrop(path: entry.item.images.backdrop.path, size: .w1280)
        case nil: return nil
        }
    }

    func logo(_ entry: DiscoveryEntry) -> URL? {
        guard entry.item.images.source == .tmdb else { return nil }
        return SeerrImageURL.titleLogo(path: entry.item.images.logo.path)
    }

    func tile(_ tile: DiscoveryTile, serverID: String) -> URL? {
        guard let id = tile.art?.jellyfinId.flatMap(DiscoveryItem.checkedLibraryID) else { return nil }
        return images.imageURL(itemID: id, serverID: serverID, imageType: .backdrop, maxWidth: ImageWidth.wideCard)
    }

    /// Always the same address for a title, so the library's copy arriving never reloads a poster.
    private func library(_ entry: DiscoveryEntry, _ type: ImageType, width: Int) -> URL? {
        images.imageURL(
            itemID: entry.item.jellyfinID ?? "", serverID: entry.card.serverID, imageType: type,
            tag: "discovery", maxWidth: width
        )
    }
}

/// The titles of one row (or of the banner, or of a full grid) as they are on screen.
@MainActor @Observable
final class DiscoveryShelf: Identifiable {
    let id: String
    let row: DiscoveryRow?
    let serverID: String
    private(set) var entries: [DiscoveryEntry]
    /// Which reading of the library `entries` carry, and which ones have been asked about in it.
    @ObservationIgnored private var revision: Int?
    @ObservationIgnored private var asked: Set<String> = []

    init(id: String, row: DiscoveryRow? = nil, items: [DiscoveryItem], serverID: String) {
        self.id = id
        self.row = row
        self.serverID = serverID
        entries = items.map { DiscoveryEntry($0, serverID: serverID) }
    }

    /// Shows exactly these. A title that was there keeps what the library said about it.
    func show(_ items: [DiscoveryItem]) {
        let known = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let next = items.uniqued(by: \.key).map { item in
            if let entry = known[item.key], entry.item == item { return entry }
            if let id = item.jellyfinID { asked.remove(id) }
            return DiscoveryEntry(item, serverID: serverID)
        }
        // One that left is asked about anew when it comes back.
        for id in Set(entries.compactMap(\.item.jellyfinID)).subtracting(next.compactMap(\.item.jellyfinID)) { asked.remove(id) }
        if next != entries { entries = next }
    }

    func append(_ items: [DiscoveryItem]) {
        let known = Set(entries.map(\.id))
        entries += items.uniqued(by: \.key).filter { !known.contains($0.key) }
            .map { DiscoveryEntry($0, serverID: serverID) }
    }

    /// Puts the library's own copy behind the titles in it: watched marks, favourites, progress. One
    /// request for the row, asked when it comes on screen. A title the library does not answer for
    /// keeps what the service said. False when the library could not be asked.
    @discardableResult
    func fillIn(revision: Int, from library: ([String]) async -> [JellyfinItem]?) async -> Bool {
        if self.revision != revision {
            self.revision = revision
            asked = []
        }
        let ids = entries.compactMap { $0.item.isInLibrary ? $0.item.jellyfinID : nil }.filter { !asked.contains($0) }
        guard !ids.isEmpty else { return true }
        asked.formUnion(ids)
        let found = await library(ids)
        guard self.revision == revision else { return true }
        guard let found else {
            asked.subtract(ids)
            return false
        }
        let byID = Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var updated = entries
        for index in updated.indices where updated[index].item.isInLibrary {
            guard var card = byID[updated[index].item.jellyfinID ?? ""] else { continue }
            card.serverID = serverID
            updated[index].take(card)
        }
        entries = updated
        return true
    }
}

/// A page as it is on screen. It stays as it is until the page is next shown.
@MainActor
final class DiscoveryScreenPage {
    /// New contents know nothing yet of what the library has on their titles, so it is asked again.
    nonisolated let id = UUID()
    let page: DiscoveryPage
    let hero: DiscoveryShelf
    let rows: [DiscoveryShelf]

    init(_ page: DiscoveryPage, serverID: String) {
        self.page = page
        hero = DiscoveryShelf(id: "hero", items: page.hero, serverID: serverID)
        rows = page.rows.map { DiscoveryShelf(id: $0.id, row: $0, items: $0.items, serverID: serverID) }
    }
}
