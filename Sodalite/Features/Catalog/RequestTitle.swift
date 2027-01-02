import Foundation

/// A title somebody may ask Seerr for: enough to name it on a card, in a menu and on the panel.
struct RequestTitle: Hashable, Sendable {
    struct Key: Hashable, Sendable {
        let type: SeerrMediaType
        let tmdbID: Int
    }

    let key: Key
    var name: String
    var year: String?
    /// How far a request had come when the list it stands in was made.
    var listed: SeerrMediaStatus?
    /// Its poster on TMDB, as a path.
    var poster: String?

    init(type: SeerrMediaType, tmdbID: Int, name: String, year: String? = nil, listed: SeerrMediaStatus? = nil) {
        key = Key(type: type, tmdbID: tmdbID)
        self.name = name
        self.year = year
        self.listed = listed
    }

    /// Nil for one the library has, and for one without the number Seerr goes by.
    init?(_ item: DiscoveryItem) {
        guard !item.isInLibrary, let id = item.tmdbID else { return nil }
        self.init(
            type: item.type == .movie ? .movie : .tv, tmdbID: id, name: item.title, year: item.year.map(String.init),
            listed: item.owned ? .available : item.status == .requested ? .processing : nil)
        poster = item.images.poster.path
    }

    init?(_ media: SeerrMedia) {
        guard media.mediaType == .movie || media.mediaType == .tv else { return nil }
        self.init(
            type: media.mediaType, tmdbID: media.id, name: media.displayTitle, year: media.displayYear,
            listed: media.mediaInfo?.displayStatus)
        poster = media.posterPath
    }
}

extension SeerrRequest {
    var titleKey: RequestTitle.Key? { media?.tmdbId.map { .init(type: type, tmdbID: $0) } }
}

/// Where a title stands, as its button says it.
enum RequestState: Equatable {
    case request
    case waiting
    case requested
    /// In percent, where Seerr knows.
    case downloading(Int?)
    case partlyAvailable
    case failed
    case inLibrary

    init(_ status: SeerrMediaStatus?, downloads: [SeerrDownload] = []) {
        switch status {
        case nil, .unknown, .deleted: self = .request
        case .pending: self = .waiting
        case .processing: self = downloads.isEmpty ? .requested : .downloading(Self.percent(of: downloads))
        case .partiallyAvailable: self = .partlyAvailable
        case .available: self = .inLibrary
        case .failed: self = .failed
        }
    }

    static func percent(of downloads: [SeerrDownload]) -> Int? {
        let size = downloads.compactMap(\.size).reduce(0, +)
        guard size > 0, downloads.allSatisfy({ $0.size != nil && $0.sizeLeft != nil }) else { return nil }
        let left = downloads.compactMap(\.sizeLeft).reduce(0, +)
        return Int((min(1, max(0, 1 - left / size)) * 100).rounded(.down))
    }

    var title: String {
        switch self {
        case .request: String(localized: "catalog.button.request")
        case .waiting: String(localized: "request.state.waiting")
        case .requested: String(localized: "discovery.mark.requested")
        case .downloading(let percent?): String(localized: "request.state.downloadingPercent \(percent)")
        case .downloading(nil): String(localized: "request.state.downloading")
        case .partlyAvailable: String(localized: "request.state.partlyAvailable")
        case .failed: String(localized: "request.state.failed")
        case .inLibrary: String(localized: "request.season.inLibrary")
        }
    }

    var symbol: String {
        switch self {
        case .request: "tray.and.arrow.down"
        case .waiting: "clock"
        case .requested: "checkmark"
        case .downloading: "arrow.down.circle"
        case .partlyAvailable: "circle.lefthalf.filled"
        case .failed: "exclamationmark.triangle"
        case .inLibrary: "checkmark.circle"
        }
    }
}

extension RequestState {
    /// What stands beside a season on the panel. Nothing for one that can simply be asked for.
    static func word(forSeason status: SeerrMediaStatus?) -> String? {
        switch status {
        case nil, .unknown, .deleted: nil
        case .available: String(localized: "request.season.inLibrary")
        case .partiallyAvailable: String(localized: "request.season.partly")
        case .pending: waiting.title
        case .processing: requested.title
        case .failed: failed.title
        }
    }
}
