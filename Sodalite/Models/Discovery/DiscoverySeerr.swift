import Foundation

/// What Seerr says of a title, in the form the title pages read. The discovery service's own word comes
/// first wherever it has one.
extension DiscoveryItem {
    init(_ media: SeerrMedia) {
        self.init(
            type: media.mediaType, tmdbID: media.id, title: media.displayTitle, date: media.releaseDate ?? media.firstAirDate,
            status: media.mediaInfo?.displayStatus, poster: media.posterPath, backdrop: media.backdropPath, overview: media.overview)
    }

    init(_ movie: SeerrMovieDetail, region: String) {
        self.init(
            type: .movie, tmdbID: movie.id, title: movie.title, date: movie.releaseDate, status: movie.mediaInfo?.displayStatus,
            poster: movie.posterPath, backdrop: movie.backdropPath, overview: movie.overview,
            runtime: movie.runtime, certification: movie.certification(region: region), genres: movie.genres?.map(\.name) ?? [])
    }

    init(_ show: SeerrTVDetail, region: String) {
        self.init(
            type: .tv, tmdbID: show.id, title: show.name, date: show.firstAirDate, status: show.mediaInfo?.displayStatus,
            poster: show.posterPath, backdrop: show.backdropPath, overview: show.overview,
            certification: show.certification(region: region), genres: show.genres?.map(\.name) ?? [])
    }

    private init(
        type: SeerrMediaType, tmdbID: Int, title: String, date: String?, status: SeerrMediaStatus?,
        poster: String?, backdrop: String?, overview: String?,
        runtime: Int? = nil, certification: String? = nil, genres: [String] = []
    ) {
        func picture(_ path: String?) -> DiscoveryImages.Picture { path.flatMap { $0.hasPrefix("/") ? .path($0) : nil } ?? .none }
        var images = DiscoveryImages()
        (images.source, images.poster, images.backdrop) = (.tmdb, picture(poster), picture(backdrop))
        let isMovie = type != .tv
        let isOwned = status == .available || status == .partiallyAvailable
        let isRequested = status == .pending || status == .processing
        self.init(
            key: DiscoveryKey.make(isMovie ? .movie : .series, tmdbID: tmdbID) ?? "\(type.rawValue):\(tmdbID)",
            type: isMovie ? .movie : .series, title: title, year: date.flatMap { Int($0.prefix(4)) }, jellyfinID: nil, tmdbID: tmdbID,
            // "Upcoming" reads its date, and one in the past says that the title is not in the library.
            status: isOwned ? .owned : isRequested ? .requested : .upcoming, images: images,
            releaseDate: date, runtimeMinutes: runtime.flatMap { $0 > 0 ? $0 : nil }, certification: certification,
            genres: genres, overview: overview?.epgDisplayText, owned: isOwned)
    }

    /// The same title with what it lacks taken from `other`.
    nonisolated func filled(by other: DiscoveryItem?) -> DiscoveryItem {
        guard let other else { return self }
        func text(_ one: String?, _ two: String?) -> String? { one?.isEmpty == false ? one : two }
        var pictures = images
        // A library's pictures need the library's own id, so only public ones can be lent.
        if pictures.source != .jellyfin, other.images.source == .tmdb {
            pictures.source = .tmdb
            if pictures.poster.path == nil { pictures.poster = other.images.poster }
            if pictures.backdrop.path == nil { pictures.backdrop = other.images.backdrop }
            if pictures.logo.path == nil { pictures.logo = other.images.logo }
        }
        return DiscoveryItem(
            key: key, type: type, title: title.isEmpty ? other.title : title, year: year ?? other.year, jellyfinID: jellyfinID,
            tmdbID: tmdbID, status: status, images: pictures, releaseDate: text(releaseDate, other.releaseDate),
            runtimeMinutes: runtimeMinutes ?? other.runtimeMinutes, certification: text(certification, other.certification),
            genres: genres.isEmpty ? other.genres : genres, overview: text(overview, other.overview), imdb: imdb ?? other.imdb,
            critics: critics ?? other.critics, owned: owned, reason: reason)
    }
}

/// A season or an episode only Seerr knows, for the rows that show a library's.
extension JellyfinItem {
    init(_ season: SeerrSeason, of show: Int, name: String) {
        self.init(
            outside: Self.seasonID(season.seasonNumber, of: show), name: name, type: .season, overview: season.overview,
            season: nil, number: season.seasonNumber)
    }

    init(_ episode: SeerrEpisode, season: Int, of show: Int) {
        self.init(
            outside: "seerr-episode-\(show)-\(season)-\(episode.episodeNumber)", name: episode.name ?? "", type: .episode,
            overview: episode.overview, season: season, seasonID: Self.seasonID(season, of: show), number: episode.episodeNumber,
            runtime: episode.runtime, date: episode.airDate)
    }

    static func seasonID(_ number: Int, of show: Int) -> String { "seerr-season-\(show)-\(number)" }

    private init(
        outside id: String, name: String, type: ItemType, overview: String?, season: Int?, seasonID: String? = nil,
        number: Int, runtime: Int? = nil, date: String? = nil
    ) {
        self.id = id
        self.name = name
        self.type = type
        self.overview = overview?.epgDisplayText
        seasonId = seasonID
        parentIndexNumber = season
        indexNumber = number
        runTimeTicks = runtime.flatMap { $0 > 0 ? Int64($0) * 60 * 10_000_000 : nil }
        premiereDate = date
        sortName = nil
        originalTitle = nil
        seriesName = nil
        seriesId = nil
        productionYear = nil
        criticRating = nil
        officialRating = nil
        endDate = nil
        status = nil
        taglines = nil
        imageTags = nil
        backdropImageTags = nil
        parentBackdropImageTags = nil
        mediaStreams = nil
        mediaSources = nil
        people = nil
        studios = nil
        collectionType = nil
        childCount = nil
        localTrailerCount = nil
        specialFeatureCount = nil
        seriesPrimaryImageTag = nil
        providerIds = [:]
        albumArtist = nil
        artists = nil
        albumId = nil
        albumPrimaryImageTag = nil
    }
}
