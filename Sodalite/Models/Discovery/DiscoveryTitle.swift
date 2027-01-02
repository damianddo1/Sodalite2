import Foundation

/// The service's name for a title, built from what a Jellyfin item knows about itself.
nonisolated enum DiscoveryKey {
    /// nil without a TMDB id, and for anything that is not a film or a show: such a page has only
    /// Jellyfin to go by.
    static func make(_ type: ItemType, tmdbID: Int?) -> String? {
        guard let tmdbID, tmdbID > 0 else { return nil }
        switch type {
        case .movie: return "movie:\(tmdbID)"
        case .series: return "tv:\(tmdbID)"
        default: return nil
        }
    }

    static func make(for item: JellyfinItem) -> String? { make(item.type, tmdbID: item.tmdbID) }

    /// The same for the watchlist, where a library title without a TMDB id goes by its Jellyfin id. That
    /// id means something only on the server the list belongs to. Nil for anything but a film or a show.
    static func watchlist(for item: JellyfinItem, serverID: String) -> String? {
        guard item.type == .movie || item.type == .series else { return nil }
        // Made from the service's own answer, which gave the title its key.
        if item.id.hasPrefix(standIn) { return String(item.id.dropFirst(standIn.count)) }
        if let key = make(for: item) { return key }
        // Not asked for, so there may well be a TMDB id.
        guard item.providerIds != nil else { return nil }
        guard item.serverID == nil || item.serverID == serverID,
              let id = DiscoveryItem.checkedLibraryID(item.id) else { return nil }
        return "jf:\(id)"
    }

    /// Before the key, in the id of a title that has none in the library.
    static let standIn = "discovery:"
}

/// One person on a title: somebody who made it, or somebody in it.
nonisolated struct DiscoveryCredit: Codable, Sendable, Equatable {
    let id: Int?
    let name: String
    /// Creator, Director or Writer for the crew; the character for the cast.
    let role: String?
    /// The credit as it reads on screen (Screenplay, Novel), where the service has it.
    let job: String?
    let photo: String?

    enum CodingKeys: String, CodingKey { case id, name, role, job, photo }

    init(id: Int?, name: String, role: String?, photo: String?) {
        (self.id, self.name, self.role, self.photo) = (id, name, role, photo)
        job = nil
    }

    /// Fails without a name, which is what makes the list skip the entry.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let name = c.lenient(String.self, .name), !name.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .name, in: c, debugDescription: "no name")
        }
        self.name = name
        id = c.lenient(.id)
        role = c.lenient(.role)
        job = c.lenient(.job)
        photo = c.lenient(.photo)
    }
}

/// Everything the service knows about one title.
nonisolated struct DiscoveryTitle: Decodable, Sendable {
    let item: DiscoveryItem
    let tagline: String?
    let crew: [DiscoveryCredit]
    let cast: [DiscoveryCredit]
    /// 0 to 5.
    let letterboxd: DiscoveryItem.Score?
    /// 0 to 100.
    let metacritic: Double?
    /// The service could not reach its own sources, so what is missing here may exist after all.
    let partial: Bool

    enum CodingKeys: String, CodingKey { case tagline, crew, cast, letterboxd, metacritic, partial }

    init(from decoder: Decoder) throws {
        item = try DiscoveryItem(from: decoder)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tagline = c.lenient(.tagline)
        let crew: DiscoveryList<DiscoveryCredit>? = c.lenient(.crew)
        self.crew = crew?.elements ?? []
        let cast: DiscoveryList<DiscoveryCredit>? = c.lenient(.cast)
        self.cast = cast?.elements ?? []
        letterboxd = c.lenient(.letterboxd)
        metacritic = c.lenient(.metacritic)
        partial = c.lenient(.partial) ?? false
    }
}

nonisolated struct DiscoverySimilar: Decodable, Sendable {
    let items: [DiscoveryItem]

    enum CodingKeys: String, CodingKey { case items }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let list: DiscoveryList<DiscoveryItem>? = c.lenient(.items)
        items = (list?.elements ?? []).uniqued(by: \.key)
    }
}

/// A person and what they were in, what the library has apart from what it does not.
nonisolated struct DiscoveryPerson: Decodable, Sendable {
    struct Work: Codable, Sendable, Equatable {
        let item: DiscoveryItem
        /// The character, or the job behind the camera.
        let role: String?

        enum CodingKeys: String, CodingKey { case role }

        init(from decoder: Decoder) throws {
            item = try DiscoveryItem(from: decoder)
            role = try decoder.container(keyedBy: CodingKeys.self).lenient(.role)
        }

        func encode(to encoder: Encoder) throws {
            try item.encode(to: encoder)
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeIfPresent(role, forKey: .role)
        }
    }

    let id: Int?
    let name: String?
    let job: String?
    /// `yyyy-MM-dd`, as sent.
    let born: String?
    let died: String?
    let birthplace: String?
    let biography: String?
    let photo: String?
    let inLibrary: [Work]
    let elsewhere: [Work]

    enum CodingKeys: String, CodingKey {
        case id, name, job, born, died, birthplace, biography, photo, inLibrary, elsewhere
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenient(.id)
        name = c.lenient(.name)
        job = c.lenient(.job)
        born = c.lenient(.born)
        died = c.lenient(.died)
        birthplace = c.lenient(.birthplace)
        biography = c.lenient(.biography)
        photo = c.lenient(.photo)
        let mine: DiscoveryList<Work>? = c.lenient(.inLibrary)
        inLibrary = (mine?.elements ?? []).uniqued(by: \.item.key)
        let others: DiscoveryList<Work>? = c.lenient(.elsewhere)
        elsewhere = (others?.elements ?? []).uniqued(by: \.item.key)
    }
}
