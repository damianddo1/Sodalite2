#if !os(macOS)
import SwiftUI

/// Everything the page of a title outside the library shows, on the iPhone, the iPad and Apple TV. The
/// discovery service describes it. Seerr fills in what the service leaves out, which is all of it where
/// there is no service, and alone knows the seasons, the collection and where else it can be watched.
@MainActor @Observable
final class OutsideTitle {
    let listed: DiscoveryEntry
    /// Nil for a title without the number Seerr goes by.
    let request: TitleRequest?
    let extras = TitleExtras()
    let seasons: OutsideSeasons?
    /// Seerr's rows were there while nothing on screen would move for them.
    private(set) var showsSeerrRows = false
    private var ratings: ExternalRatings?
    private var suggestions: DiscoveryShelf?
    /// Seerr has been asked for what the service did not say.
    private var isFilled = false
    @ObservationIgnored private let media: SeerrMediaServiceProtocol
    @ObservationIgnored private let region = Locale.current.region?.identifier ?? "US"

    init(_ entry: DiscoveryEntry, request: TitleRequest?, media: SeerrMediaServiceProtocol) {
        listed = entry
        self.request = request
        self.media = media
        seasons = entry.item.type == .series ? entry.item.tmdbID.map { OutsideSeasons(show: $0, media: media) } : nil
    }

    convenience init(_ entry: DiscoveryEntry, _ title: RequestTitle?, _ dependencies: DependencyContainer, _ appState: AppState) {
        self.init(
            entry, request: (title ?? RequestTitle(entry.item)).map { TitleRequest($0, dependencies, appState) },
            media: dependencies.seerrMediaService)
    }

    // MARK: - What it is

    private var seerr: DiscoveryItem? {
        if let movie = request?.movie { return DiscoveryItem(movie, region: region) }
        return request?.show.map { DiscoveryItem($0, region: region) }
    }

    /// The list this page was opened from knows less than the title's own answer.
    var item: DiscoveryItem {
        (extras.shownTitle?.item ?? listed.item).filled(by: listed.item).filled(by: seerr)
    }

    /// Its name and pictures: those of the list stay, so nothing changes in plain sight.
    var entry: DiscoveryEntry {
        DiscoveryEntry(listed.item.filled(by: extras.shownTitle?.item).filled(by: seerr), serverID: listed.card.serverID ?? "")
    }

    var story: String? { item.overview.flatMap { $0.isEmpty ? nil : $0 } }

    /// Nothing more will come.
    var isSettled: Bool { extras.hasSettled && isFilled }

    /// The service alone knew them, so nobody waits for Seerr's.
    var hasAllScores: Bool { extras.hasSettled && extras.hasAllScores }

    var groups: [CreditGroup] {
        let known = extras.shownTitle?.cast ?? []
        let cast = known.isEmpty && showsSeerrRows ? request?.movie?.credits?.cast ?? request?.show?.credits?.cast ?? [] : []
        return TitleCredits.groups(
            crew: extras.shownTitle?.crew ?? [],
            cast: known + cast.map { DiscoveryCredit(id: $0.id, name: $0.name, role: $0.character, photo: $0.profilePath) },
            people: [], isSeries: listed.item.type != .movie
        ) { _ in nil }
    }

    func scores(_ prefs: AppearancePreferences) -> TitleScores {
        var scores = TitleScores.resolve(
            discovery: item, title: extras.shownTitle, item: nil, external: ratings, isWaiting: false,
            showsCommunity: prefs.showCommunityRating, showsCritics: prefs.showCriticRating)
        // TMDB's own, once no better one can come and take its place.
        if isSettled, prefs.showCommunityRating, scores.imdb == nil,
           let own = request?.movie?.voteAverage ?? request?.show?.voteAverage, own > 0 { scores.star = own }
        return scores
    }

    // MARK: - Its rows

    var similar: DiscoveryShelf? { extras.shownSimilar ?? (extras.hasSimilar ? nil : suggestions) }
    var collection: SeerrCollectionRef? { showsSeerrRows ? request?.movie?.collection : nil }
    var providers: [SeerrWatchProvider] {
        guard showsSeerrRows else { return [] }
        return WatchRegions.subscriptions(in: request?.movie?.watchProviders ?? request?.show?.watchProviders ?? [], for: region)
    }
    /// Each with how far it is, where it is not simply missing.
    var seasonItems: [JellyfinItem] {
        guard showsSeerrRows, let request else { return [] }
        return request.seasons.map { season in
            let name = "\(String(localized: "catalog.season", defaultValue: "Season")) \(season.seasonNumber)"
            let word = RequestState.word(forSeason: request.seasonStatus(season.seasonNumber))
            return JellyfinItem(season, of: request.title.key.tmdbID, name: [name, word].compactMap { $0 }.joined(separator: " · "))
        }
    }

    /// Rows come in only while the page stands at its top, where all of them are below the screen.
    func takeOver(isAtTop: Bool) {
        if isAtTop, request?.hasLoaded == true, !showsSeerrRows { showsSeerrRows = true }
    }

    // MARK: - Reading

    /// Once the service has said what it knows.
    func fill(isConnected: Bool, prefs: AppearancePreferences) async {
        guard extras.hasSettled, !isFilled else { return }
        guard isConnected, let request else { return isFilled = true }
        await request.load()
        let (type, id) = (request.title.key.type, request.title.key.tmdbID)
        async let scores = extras.hasAllScores ? nil : ratings(type, id, prefs)
        async let titles = extras.hasSimilar ? [] : SeerrLibraryDedupe.suggestions(service: media, mediaType: type, tmdbID: id)
        let (found, more) = await (scores, titles)
        guard !Task.isCancelled else { return }
        ratings = found
        if !more.isEmpty {
            suggestions = DiscoveryShelf(
                id: "similar-\(listed.item.key)", items: more.map { DiscoveryItem($0) }, serverID: listed.card.serverID ?? "")
        }
        isFilled = true
    }

    private func ratings(_ type: SeerrMediaType, _ id: Int, _ prefs: AppearancePreferences) async -> ExternalRatings? {
        // Nothing to draw, nothing to ask for.
        guard prefs.showCriticRating || (prefs.showCommunityRating && type == .movie),
              let found = try? await media.ratings(mediaType: type, tmdbID: id) else { return nil }
        return ExternalRatings(tmdb: nil, imdb: found.imdb?.criticsScore, rottenTomatoes: found.rt?.criticsScore)
    }
}

/// Where a title can be watched with a subscription.
enum WatchRegions {
    /// In the viewer's own country, else in the United States, else in the first there is.
    static func subscriptions(in regions: [SeerrWatchProviderRegion], for region: String) -> [SeerrWatchProvider] {
        let pick = regions.first { $0.iso31661 == region } ?? regions.first { $0.iso31661 == "US" } ?? regions.first
        return pick?.flatrate ?? []
    }
}

/// The episodes of a show that is not in the library, one season at a time.
@MainActor @Observable
final class OutsideSeasons {
    /// The season whose episodes are on screen.
    private(set) var open: String?
    private(set) var episodes: [JellyfinItem] = []
    private(set) var isLoading = false
    @ObservationIgnored private var known: [String: [SeerrEpisode]] = [:]
    @ObservationIgnored private var asked: String?
    @ObservationIgnored private let show: Int
    @ObservationIgnored private let media: SeerrMediaServiceProtocol

    init(show: Int, media: SeerrMediaServiceProtocol) { (self.show, self.media) = (show, media) }

    /// One season is asked for at a time: a show can have thirty. False where it did not come, or where
    /// another was chosen meanwhile.
    @discardableResult
    func choose(_ season: JellyfinItem) async -> Bool {
        guard let number = season.indexNumber else { return false }
        asked = season.id
        isLoading = known[season.id] == nil
        if isLoading {
            let found = try? await media.tvSeasonDetail(tmdbID: show, seasonNumber: number).episodes ?? []
            if let found { known[season.id] = found }
            guard asked == season.id else { return false }
            isLoading = false
        }
        guard let found = known[season.id] else {
            // The first has nothing before it to stay on.
            if open == nil { open = season.id }
            return false
        }
        episodes = found.map { JellyfinItem($0, season: number, of: show) }
        open = season.id
        return true
    }

    func picture(of episode: JellyfinItem) -> URL? {
        guard let season = episode.seasonId, let still = known[season]?.first(where: { $0.episodeNumber == episode.indexNumber })?.stillPath
        else { return nil }
        return SeerrImageURL.backdrop(path: still, size: .covering(ImageWidth.wideCard))
    }
}

extension View {
    /// Reads everything a title outside the library shows, and puts it on the page when that disturbs nothing.
    func loadsOutsideTitle(_ title: OutsideTitle, isDeep: Bool, isInPeople: Bool) -> some View {
        modifier(OutsideTitleLoader(title: title, isDeep: isDeep, isInPeople: isInPeople))
    }
}

private struct OutsideTitleLoader: ViewModifier {
    let title: OutsideTitle
    let isDeep: Bool
    let isInPeople: Bool

    private struct Moment: Equatable { let isLoaded: Bool, isDeep: Bool }
    private struct Need: Equatable { let isSettled: Bool, isConnected: Bool }

    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies

    func body(content: Content) -> some View {
        let isConnected = appState.isSeerrConnected
        content
            .loadsTitleExtras(title.extras, key: title.listed.item.key, isDeep: isDeep, isInPeople: isInPeople)
            .task(id: isConnected) { if isConnected { await title.request?.load() } }
            .task(id: Need(isSettled: title.extras.hasSettled, isConnected: isConnected)) {
                await title.fill(isConnected: isConnected, prefs: dependencies.appearancePreferences)
            }
            .onChange(of: Moment(isLoaded: title.request?.hasLoaded == true, isDeep: isDeep), initial: true) {
                title.takeOver(isAtTop: !isDeep)
            }
            .task(id: title.seasonItems.first?.id) {
                if let first = title.seasonItems.first, title.seasons?.open == nil { await title.seasons?.choose(first) }
            }
    }
}
#endif
