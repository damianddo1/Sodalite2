import Foundation

/// An array that drops the entries it cannot read, so one bad title never takes its row with it.
nonisolated struct DiscoveryList<Element: Codable & Sendable>: Codable, Sendable {
    var elements: [Element]
    /// How many entries the service sent, the unreadable ones included. Paging counts by it.
    var received: Int

    init(_ elements: [Element]) {
        self.elements = elements
        received = elements.count
    }

    /// Reads nothing, which steps over whatever is there.
    private struct Skipped: Decodable {}

    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        elements = []
        received = 0
        while !container.isAtEnd {
            received += 1
            if try container.decodeNil() { continue }
            if let element = try? container.decode(Element.self) {
                elements.append(element)
            } else {
                _ = try container.decode(Skipped.self)
            }
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.unkeyedContainer()
        for element in elements { try container.encode(element) }
    }
}

/// One title as the discovery service describes it.
nonisolated struct DiscoveryItem: Codable, Sendable, Equatable, Identifiable {
    enum Kind: String, Codable, Sendable {
        case movie, series
    }

    enum Status: String, Codable, Sendable {
        case owned, requested, available, upcoming
    }

    struct Score: Codable, Sendable, Equatable {
        let score: Double?
        let votes: Int?
    }

    /// The service's stable name for a title, the same on every page.
    let key: String
    let type: Kind
    let title: String
    let year: Int?
    let owned: Bool
    let jellyfinID: String?
    let tmdbID: Int?
    let status: Status
    /// `yyyy-MM-dd`, as sent.
    let releaseDate: String?
    let runtimeMinutes: Int?
    let certification: String?
    let genres: [String]
    let overview: String?
    let imdb: Score?
    /// Rotten Tomatoes, in percent.
    let critics: Double?
    let images: DiscoveryImages
    let reason: String?

    var id: String { key }

    /// Opens the app's own details page. A title marked owned without a library id has none to open.
    var isInLibrary: Bool { owned && jellyfinID != nil }

    enum CodingKeys: String, CodingKey {
        case key, type, title, year, owned, status, releaseDate, runtimeMinutes, certification
        case genres, overview, imdb, critics, images, reason
        case jellyfinID = "jellyfinId"
        case tmdbID = "tmdbId"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        type = try c.decode(Kind.self, forKey: .type)
        title = try c.decode(String.self, forKey: .title)
        year = c.lenient(.year)
        owned = c.lenient(.owned) ?? false
        jellyfinID = c.lenient(String.self, .jellyfinID).flatMap(Self.checkedLibraryID)
        tmdbID = c.lenient(.tmdbID)
        status = c.lenient(.status) ?? (owned ? .owned : .available)
        releaseDate = c.lenient(.releaseDate)
        runtimeMinutes = c.lenient(.runtimeMinutes)
        certification = c.lenient(.certification)
        genres = c.lenient(.genres) ?? []
        // TMDB's own text has "&amp;" in it now and then.
        overview = c.lenient(String.self, .overview)?.epgDisplayText
        imdb = c.lenient(.imdb)
        critics = c.lenient(.critics)
        images = c.lenient(.images) ?? DiscoveryImages()
        reason = c.lenient(.reason)
    }

    /// The id goes into Jellyfin addresses, so it may only be what a Jellyfin id is.
    static func checkedLibraryID(_ id: String) -> String? {
        let allowed = !id.isEmpty && id.utf8.allSatisfy {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45
        }
        return allowed ? id : nil
    }
}

/// Where a title's pictures are: in Jellyfin (yes or no per kind) or on TMDB (a path per kind).
nonisolated struct DiscoveryImages: Codable, Sendable, Equatable {
    enum Source: String, Codable, Sendable {
        case jellyfin, tmdb
    }

    enum Picture: Codable, Sendable, Equatable {
        case none
        case inLibrary
        case path(String)

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let flag = try? container.decode(Bool.self) {
                self = flag ? .inLibrary : .none
            } else if let path = try? container.decode(String.self), path.hasPrefix("/") {
                self = .path(path)
            } else {
                self = .none
            }
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case .none: try container.encodeNil()
            case .inLibrary: try container.encode(true)
            case .path(let path): try container.encode(path)
            }
        }

        var path: String? {
            if case .path(let path) = self { path } else { nil }
        }
    }

    var source: Source?
    var poster = Picture.none
    var logo = Picture.none
    var backdrop = Picture.none

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        source = c.lenient(.source)
        poster = c.lenient(.poster) ?? .none
        logo = c.lenient(.logo) ?? .none
        backdrop = c.lenient(.backdrop) ?? .none
    }
}

/// A tile that stands for a whole row, such as a mood, or for a genre with a page of its own.
nonisolated struct DiscoveryTile: Codable, Sendable, Equatable, Identifiable {
    struct Art: Codable, Sendable, Equatable {
        let jellyfinId: String?
    }

    /// Nil on a genre tile, which names its genre instead.
    let rowId: String?
    let genre: String?
    let title: String
    let total: Int?
    let art: Art?

    var id: String { rowId ?? "genre:\(genre ?? "")" }

    enum CodingKeys: String, CodingKey {
        case rowId, genre, title, total, art
    }

    /// Fails for a tile that leads nowhere, which is what makes the row skip it.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rowId = c.lenient(.rowId)
        genre = c.lenient(.genre)
        guard rowId?.isEmpty == false || genre?.isEmpty == false else {
            throw DecodingError.dataCorruptedError(forKey: .rowId, in: c, debugDescription: "neither a row nor a genre")
        }
        title = try c.decode(String.self, forKey: .title)
        total = c.lenient(.total)
        art = c.lenient(.art)
    }
}

nonisolated struct DiscoveryRow: Codable, Sendable, Equatable, Identifiable {
    enum Style: String, Codable, Sendable {
        case poster, ranked, tiles
    }

    /// Picked anew every day; the service keeps no full list behind it.
    static let dailyPickID = "today"

    let id: String
    let title: String
    let style: Style
    let total: Int
    let items: [DiscoveryItem]
    let tiles: [DiscoveryTile]

    /// A full list worth opening stands behind the titles in the row.
    var hasMore: Bool {
        style != .tiles && id != Self.dailyPickID && total > items.count
    }

    enum CodingKeys: String, CodingKey {
        case id, title, style, total, items, tiles
    }

    /// Fails for a style this version cannot draw, which is what makes the page skip that row.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        style = try c.decode(Style.self, forKey: .style)
        let list: DiscoveryList<DiscoveryItem>? = c.lenient(.items)
        items = (list?.elements ?? []).uniqued(by: \.key)
        let tileList: DiscoveryList<DiscoveryTile>? = c.lenient(.tiles)
        tiles = (tileList?.elements ?? []).uniqued(by: \.id)
        total = c.lenient(.total) ?? items.count
    }

    var isEmpty: Bool { style == .tiles ? tiles.isEmpty : items.isEmpty }
}

nonisolated struct DiscoveryPage: Codable, Sendable, Equatable {
    let hero: [DiscoveryItem]
    let rows: [DiscoveryRow]

    enum CodingKeys: String, CodingKey {
        case hero, rows
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let hero: DiscoveryList<DiscoveryItem>? = c.lenient(.hero)
        self.hero = (hero?.elements ?? []).uniqued(by: \.key)
        // Required, unlike everything inside it: an answer without rows is not this service's page.
        rows = try c.decode(DiscoveryList<DiscoveryRow>.self, forKey: .rows).elements
            .filter { !$0.isEmpty }
            .uniqued(by: \.id)
    }
}

/// A stretch of one row's full list.
nonisolated struct DiscoveryRowPage: Decodable, Sendable {
    let total: Int
    let items: [DiscoveryItem]
    /// Entries in this stretch, unreadable ones included.
    let received: Int

    enum CodingKeys: String, CodingKey {
        case total, items
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let list = try c.decode(DiscoveryList<DiscoveryItem>.self, forKey: .items)
        items = list.elements
        received = list.received
        total = c.lenient(.total) ?? 0
    }
}

/// What a search finds: titles in the library, titles that are not, and titles about the subject.
nonisolated struct DiscoverySearch: Decodable, Sendable {
    let titles: [DiscoveryItem]
    let outside: [DiscoveryItem]
    let about: [DiscoveryItem]

    enum CodingKeys: String, CodingKey {
        case titles, outside, about
    }

    init(titles: [DiscoveryItem] = [], outside: [DiscoveryItem] = [], about: [DiscoveryItem] = []) {
        self.titles = titles
        self.outside = outside
        self.about = about
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func list(_ key: CodingKeys) -> [DiscoveryItem] {
            let list: DiscoveryList<DiscoveryItem>? = c.lenient(key)
            return (list?.elements ?? []).uniqued(by: \.key)
        }
        titles = list(.titles)
        outside = list(.outside)
        about = list(.about)
    }
}

/// Up to three picks for the answers given in Help Me Pick.
nonisolated struct DiscoverySuggestions: Decodable, Sendable {
    enum Match: String, Codable, Sendable {
        case all
        /// Nothing fitted both moods, so each pick fits one of them.
        case any
    }

    let total: Int
    let match: Match
    let items: [DiscoveryItem]

    enum CodingKeys: String, CodingKey {
        case total, match, items
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = try c.decode(DiscoveryList<DiscoveryItem>.self, forKey: .items).elements.uniqued(by: \.key)
        total = c.lenient(.total) ?? items.count
        match = c.lenient(.match) ?? .all
    }
}

nonisolated struct DiscoveryHealth: Decodable, Sendable {
    let ok: Bool
}

nonisolated extension KeyedDecodingContainer {
    /// The value, or nil where it is missing, null or not what was expected.
    func lenient<T: Decodable>(_ type: T.Type = T.self, _ key: Key) -> T? {
        (try? decodeIfPresent(type, forKey: key)) ?? nil
    }

    func lenient<T: Decodable>(_ key: Key) -> T? {
        lenient(T.self, key)
    }
}

nonisolated extension Array {
    /// The first of each, in order. A repeated identity draws a blank card.
    func uniqued<Key: Hashable>(by key: (Element) -> Key) -> [Element] {
        var seen = Set<Key>()
        return filter { seen.insert(key($0)).inserted }
    }
}
