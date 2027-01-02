import Foundation

/// What comes out on which day, as the discovery service sends it. A day, an entry or a word it cannot read is
/// left out, and the rest stays.
nonisolated struct ReleaseCalendar: Decodable, Sendable, Equatable {
    /// The next title worth naming.
    struct Next: Decodable, Sendable, Equatable {
        let date: CalendarDay
        let title: String
    }

    struct Day: Codable, Sendable, Equatable {
        let date: CalendarDay
        /// In the service's own order, which is never changed here: the first one is the picture of the day.
        let entries: [Release]

        enum CodingKeys: String, CodingKey { case date, entries }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            date = try c.decode(CalendarDay.self, forKey: .date)
            let list: DiscoveryList<Release>? = c.lenient(.entries)
            entries = (list?.elements ?? []).uniqued(by: \.id)
        }
    }

    let next: Next?
    /// Only days with something on them.
    let days: [CalendarDay: [Release]]

    enum CodingKeys: String, CodingKey { case next, days }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        next = c.lenient(.next)
        // Required, unlike everything inside it: an answer without days is not this calendar.
        days = try c.decode(DiscoveryList<Day>.self, forKey: .days).elements.reduce(into: [:]) { days, day in
            guard !day.entries.isEmpty else { return }
            days[day.date] = ((days[day.date] ?? []) + day.entries).uniqued(by: \.id)
        }
    }
}

/// One thing that comes out on a day: a movie, an episode, several of them or a whole season.
nonisolated struct Release: Codable, Sendable, Equatable, Identifiable {
    enum Kind: String, Codable, Sendable { case movie, episode, episodes, season }
    enum Event: String, Codable, Sendable { case digital, episode, seriesPremiere, seasonPremiere, seasonFinale, newSeason }
    enum Size: String, Codable, Sendable { case big, medium, small }

    enum State: String, Codable, Sendable {
        /// It can be played now.
        case ready
        /// It is on its way.
        case requested
        /// Nobody asked for it.
        case available
    }

    let id: String
    /// Nil for a word this version does not know, like `event` and `state`.
    let kind: Kind?
    let event: Event?
    let size: Size
    /// Not `item.status`: a show can be in the library while this episode is not.
    let state: State?
    let season: Int?
    let episode: Int?
    let episodeTitle: String?
    let episodeCount: Int?
    let item: DiscoveryItem

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        item = try c.decode(DiscoveryItem.self, forKey: .item)
        kind = c.lenient(.kind)
        event = c.lenient(.event)
        size = c.lenient(.size) ?? .small
        state = c.lenient(.state)
        season = c.lenient(.season)
        episode = c.lenient(.episode)
        episodeTitle = c.lenient(String.self, .episodeTitle).flatMap { $0.isEmpty ? nil : $0 }
        episodeCount = c.lenient(.episodeCount)
    }

    var isMovie: Bool { item.type == .movie }

    /// What Seerr is asked for. Also for a show the library has, whose new season it may not have.
    @MainActor var request: RequestTitle? {
        guard let id = item.tmdbID else { return nil }
        var title = RequestTitle(
            type: isMovie ? .movie : .tv, tmdbID: id, name: item.title, year: item.year.map(String.init),
            listed: state == .requested ? .processing : nil)
        title.poster = item.images.poster.path
        return title
    }
}

// MARK: - The line under a title

nonisolated extension Release {
    /// "Digital", "S1, E3 · The Midnight Duel", "Season Premiere · 2 Episodes". Nil where there is nothing to say.
    var line: String? {
        if isMovie { return event == .digital ? String(localized: "calendar.digital") : nil }
        let several = episodeCount.flatMap { $0 > 1 || kind == .season ? String(localized: "calendar.episodes \($0)") : nil }
        let parts: [String?]
        if kind == .season || kind == .episodes {
            parts = [occasion, several ?? (occasion == nil ? String(localized: "calendar.newEpisode") : nil)]
        } else {
            switch event {
            // What it is the first of says more than its number.
            case .seriesPremiere, .seasonPremiere, .newSeason: parts = [occasion, ownTitle ?? number]
            case .seasonFinale: parts = [number, occasion]
            case .episode, .digital, nil: parts = [number, ownTitle]
            }
        }
        let words = parts.compactMap { $0 }
        return words.isEmpty ? String(localized: "calendar.newEpisode") : words.joined(separator: " · ")
    }

    private var occasion: String? {
        switch event {
        case .seriesPremiere: String(localized: "calendar.seriesPremiere")
        case .seasonPremiere: String(localized: "calendar.seasonPremiere")
        case .seasonFinale: String(localized: "calendar.seasonFinale")
        case .newSeason: String(localized: "calendar.newSeason")
        case .digital, .episode, nil: nil
        }
    }

    private var number: String? {
        guard let season, let episode else { return nil }
        return String(localized: "calendar.number \(season) \(episode)")
    }

    /// "Episode 3" says nothing its number does not.
    private var ownTitle: String? {
        guard let episodeTitle, episodeTitle != episode.map({ "Episode \($0)" }) else { return nil }
        return episodeTitle
    }
}

// MARK: - Filters

nonisolated enum ReleaseFilter: CaseIterable, Hashable, Sendable {
    case all, movies, shows, requested

    var title: String {
        switch self {
        case .all: String(localized: "library.filter.all")
        case .movies: String(localized: "detail.collection.filter.movies")
        case .shows: String(localized: "detail.collection.filter.shows")
        case .requested: String(localized: "discovery.mark.requested")
        }
    }
}

extension Release {
    /// Where it stands now: what was asked for or taken back in this session comes before what the service said.
    @MainActor
    func standing(_ asked: RequestStore) -> State? {
        guard let state, state != .ready, let title = request else { return state }
        switch asked.status(of: title) {
        case .pending, .processing: return .requested
        // Only part of the show is there. Whether the rest is on its way, the person who asked knows.
        case .partiallyAvailable, .available: return asked.isMine(title.key) ? .requested : state
        case nil, .unknown, .deleted, .failed: return .available
        }
    }

    @MainActor
    func fits(_ filter: ReleaseFilter, _ asked: RequestStore) -> Bool {
        switch filter {
        case .all: true
        case .movies: isMovie
        case .shows: !isMovie
        case .requested: standing(asked) == .requested
        }
    }
}
