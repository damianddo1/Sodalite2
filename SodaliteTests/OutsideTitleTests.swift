import Foundation
import Testing
@testable import Sodalite

/// A title only Seerr knows, on the page every other title has.
@MainActor
struct OutsideTitleTests {
    private final class Media: SeerrMediaServiceProtocol, @unchecked Sendable {
        var movie = "{}", show = "{}"
        var hasSeasons = true
        var asked: [String] = []

        struct Gone: Error {}
        static func read<T: Decodable>(_ json: String) throws -> T {
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            return try decoder.decode(T.self, from: Data(json.utf8))
        }

        func movieDetail(tmdbID: Int) async throws -> SeerrMovieDetail { try Self.read(movie) }
        func tvDetail(tmdbID: Int) async throws -> SeerrTVDetail { try Self.read(show) }
        func tvSeasonDetail(tmdbID: Int, seasonNumber: Int) async throws -> SeerrSeasonDetail {
            asked.append("season \(seasonNumber)")
            guard hasSeasons else { throw Gone() }
            return try Self.read("""
            {"id": 1, "seasonNumber": \(seasonNumber), "episodes": [
              {"id": 1, "episodeNumber": 1, "name": "One", "overview": "Salt &amp; sand", "runtime": 50, "stillPath": "/s\(seasonNumber).jpg"},
              {"id": 2, "episodeNumber": 2, "runtime": 0}]}
            """)
        }
        func collection(collectionID: Int) async throws -> SeerrCollection { throw Gone() }
        func recommendations(mediaType: SeerrMediaType, tmdbID: Int) async throws -> [SeerrMedia] {
            asked.append("similar")
            return [try Self.read(#"{"id": 9, "mediaType": "movie", "title": "Next"}"#)]
        }
        func similar(mediaType: SeerrMediaType, tmdbID: Int) async throws -> [SeerrMedia] { [] }
        func ratings(mediaType: SeerrMediaType, tmdbID: Int) async throws -> SeerrRatings {
            asked.append("ratings")
            return try Self.read(#"{"rt": {"criticsScore": 81}}"#)
        }
        func personDetail(tmdbID: Int) async throws -> SeerrPersonDetail { throw Gone() }
        func personCredits(tmdbID: Int) async throws -> SeerrPersonCredits { throw Gone() }
        func removeMovieFromRadarr(tmdbID: Int) async throws -> Bool { false }
        func removeSeriesFromSonarr(tmdbID: Int) async throws -> Bool { false }
    }

    private let media = Media()

    private func listed(_ json: String) throws -> SeerrMedia { try Media.read(json) }

    private func page(_ item: SeerrMedia) -> OutsideTitle {
        let client = SeerrClient(httpClient: HTTPClient())
        let request = RequestTitle(item).map {
            TitleRequest($0, services: .init(
                media: media, requests: SeerrRequestService(client: client), config: SeerrServiceConfigService(client: client),
                library: CombinedSearchTests.FakeItems(), store: RequestStore(), person: { nil }, viewer: { nil }))
        }
        return OutsideTitle(DiscoveryEntry(DiscoveryItem(item), serverID: "s"), request: request, media: media)
    }

    /// Without a discovery service, which settles the question at once.
    private func settle(_ page: OutsideTitle) async {
        let store = DiscoveryStore(
            client: DiscoveryClient(), defaults: UserDefaults(suiteName: "outside-\(UUID().uuidString)")!,
            connect: { _ in throw Media.Gone() }, library: { _, _ in nil })
        await page.extras.load(nil, from: store, for: nil)
    }

    private var prefs: AppearancePreferences {
        let prefs = AppearancePreferences(store: UserDefaults(suiteName: "outside-\(UUID().uuidString)")!)
        prefs.showCriticRating = true
        prefs.showCommunityRating = true
        return prefs
    }

    // MARK: - From Seerr's form

    @Test func aListedFilmKeepsWhatItsCardSaid() throws {
        let item = DiscoveryItem(try listed("""
        {"id": 7, "mediaType": "movie", "title": "Film", "releaseDate": "2005-06-01", "overview": "Pants &amp; friends",
         "posterPath": "/p.jpg", "backdropPath": "/b.jpg", "mediaInfo": {"id": 1, "status": 2}}
        """))
        #expect(item.key == "movie:7")
        #expect(item.year == 2005)
        #expect(item.overview == "Pants & friends")
        #expect(item.status == .requested)
        #expect(!item.isInLibrary)
        #expect(item.images.source == .tmdb)
        #expect(item.images.poster.path == "/p.jpg")
        #expect(RequestTitle(item)?.key == .init(type: .movie, tmdbID: 7))
    }

    /// Seerr has no library id for it, so its page is this one, which finds it in the library by itself.
    @Test func aShowOnTheServerIsOwnedAndStillHasAPage() throws {
        let item = DiscoveryItem(try listed(#"{"id": 8, "mediaType": "tv", "name": "Show", "mediaInfo": {"id": 1, "status": 5}}"#))
        #expect(item.key == "tv:8")
        #expect(item.type == .series)
        #expect(item.owned)
        #expect(DiscoveryMark.text(for: item) == nil)
        #expect(RequestTitle(item) != nil)
    }

    @Test func whatIsMissingIsFilledInAndNothingElseChanges() throws {
        let bare = DiscoveryItem(try listed(#"{"id": 7, "mediaType": "movie", "title": "", "posterPath": "/own.jpg"}"#))
        let full = DiscoveryItem(try listed("""
        {"id": 7, "mediaType": "movie", "title": "Film", "releaseDate": "2005-06-01", "overview": "Story",
         "posterPath": "/other.jpg", "backdropPath": "/b.jpg", "mediaInfo": {"id": 1, "status": 3}}
        """))
        let filled = bare.filled(by: full)
        #expect(filled.title == "Film")
        #expect(filled.year == 2005)
        #expect(filled.overview == "Story")
        #expect(filled.images.poster.path == "/own.jpg")
        #expect(filled.images.backdrop.path == "/b.jpg")
        #expect(filled.status == bare.status)
        #expect(full.filled(by: nil) == full)
    }

    @Test func placesToWatchAreThoseOfTheViewersCountry() {
        func region(_ code: String, _ names: [String]?) -> SeerrWatchProviderRegion {
            .init(
                iso31661: code, link: nil,
                flatrate: names?.enumerated().map { SeerrWatchProvider(id: $0.offset, name: $0.element, logoPath: nil) },
                buy: [SeerrWatchProvider(id: 50, name: "Shop", logoPath: nil)], rent: nil)
        }
        let all = [region("DE", ["A"]), region("US", ["B"]), region("FR", nil)]
        #expect(WatchRegions.subscriptions(in: all, for: "DE").map(\.name) == ["A"])
        #expect(WatchRegions.subscriptions(in: all, for: "JP").map(\.name) == ["B"])
        #expect(WatchRegions.subscriptions(in: all, for: "FR").isEmpty)
        #expect(WatchRegions.subscriptions(in: [], for: "US").isEmpty)
    }

    // MARK: - The page

    @Test func withoutAServiceSeerrFillsThePage() async throws {
        media.movie = """
        {"id": 7, "title": "Film", "overview": "Story", "backdropPath": "/b.jpg", "voteAverage": 6.4, "runtime": 119,
         "genres": [{"id": 1, "name": "Drama"}], "collection": {"id": 3, "name": "Films"},
         "credits": {"cast": [{"id": 5, "name": "Ana", "character": "Bee", "profilePath": "/a.jpg"}]}}
        """
        let page = page(try listed(#"{"id": 7, "mediaType": "movie", "title": ""}"#))
        await settle(page)
        #expect(!page.isSettled)
        await page.fill(isConnected: true, prefs: prefs)
        #expect(page.isSettled)
        #expect(page.entry.item.title == "Film")
        #expect(page.story == "Story")
        #expect(page.item.genres == ["Drama"])
        #expect(page.item.runtimeMinutes == 119)
        #expect(page.scores(prefs).tomatoes == 81)
        #expect(page.scores(prefs).star == 6.4)
        #expect(page.similar?.entries.map(\.id) == ["movie:9"])

        // Rows wait for the top of the page.
        #expect(page.groups.isEmpty && page.collection == nil)
        page.takeOver(isAtTop: false)
        #expect(page.collection == nil)
        page.takeOver(isAtTop: true)
        #expect(page.collection?.name == "Films")
        #expect(page.groups.flatMap(\.people).map(\.name) == ["Ana"])
    }

    @Test func withoutSeerrNothingIsAskedAndThePageSettles() async throws {
        let page = page(try listed(#"{"id": 7, "mediaType": "movie", "title": "Film"}"#))
        await settle(page)
        await page.fill(isConnected: false, prefs: prefs)
        #expect(page.isSettled)
        #expect(media.asked.isEmpty)
    }

    @Test func seasonsSayHowFarTheyAreAndLeaveOutTheSpecials() async throws {
        media.show = """
        {"id": 8, "name": "Show", "seasons": [
           {"id": 1, "seasonNumber": 0}, {"id": 2, "seasonNumber": 1}, {"id": 3, "seasonNumber": 2}],
         "mediaInfo": {"id": 1, "status": 4, "seasons": [{"id": 1, "seasonNumber": 1, "status": 5}]}}
        """
        let page = page(try listed(#"{"id": 8, "mediaType": "tv", "name": "Show"}"#))
        await page.request?.load()
        page.takeOver(isAtTop: true)
        #expect(page.seasonItems.map(\.indexNumber) == [1, 2])
        #expect(page.seasonItems.first?.name.contains(" · ") == true)
        #expect(page.seasonItems.last?.name.contains(" · ") == false)
    }

    // MARK: - Episodes

    private func season(_ number: Int) throws -> JellyfinItem {
        JellyfinItem(try Media.read(#"{"id": 1, "seasonNumber": \#(number)}"#) as SeerrSeason, of: 8, name: "S")
    }

    @Test func eachSeasonIsReadOnce() async throws {
        let seasons = OutsideSeasons(show: 8, media: media)
        let one = try season(1), two = try season(2)
        #expect(await seasons.choose(one))
        #expect(await seasons.choose(two))
        #expect(await seasons.choose(one))
        #expect(media.asked == ["season 1", "season 2"])
        #expect(seasons.open == one.id)
        #expect(!seasons.isLoading)
        let first = try #require(seasons.episodes.first)
        #expect(first.overview == "Salt & sand")
        #expect(first.runTimeTicks == Int64(30_000_000_000))
        #expect(first.seasonId == one.id)
        #expect(seasons.episodes.last?.runTimeTicks == nil)
        #expect(seasons.picture(of: first)?.lastPathComponent == "s1.jpg")
        // What was revealed of one show says nothing about another.
        let other = OutsideSeasons(show: 9, media: media)
        #expect(await other.choose(one))
        #expect(other.episodes.first?.id != first.id)
    }

    @Test func aSeasonThatDoesNotComeLeavesTheOpenOne() async throws {
        let seasons = OutsideSeasons(show: 8, media: media)
        #expect(await seasons.choose(try season(1)))
        media.hasSeasons = false
        #expect(await !seasons.choose(try season(2)))
        #expect(seasons.open == JellyfinItem.seasonID(1, of: 8))
        #expect(seasons.episodes.count == 2)
        #expect(!seasons.isLoading)
    }

    @Test func theServicesStoryIsReadableToo() throws {
        let item = try JSONDecoder().decode(
            DiscoveryItem.self, from: Data(#"{"key": "movie:1", "type": "movie", "title": "T", "overview": "You &amp; me"}"#.utf8))
        #expect(item.overview == "You & me")
    }

    /// A card of it said "Not in Library" on iPhone.
    @Test func aTitleSeerrHasCarriesThatToItsRequest() throws {
        for (status, listed) in [(5, SeerrMediaStatus.available), (4, .available), (3, .processing)] {
            let item = DiscoveryItem(try self.listed(
                #"{"id": 7, "mediaType": "movie", "title": "Film", "mediaInfo": {"id": 1, "tmdbId": 7, "status": \#(status)}}"#))
            #expect(RequestTitle(item)?.listed == listed)
        }
        let unknown = DiscoveryItem(try listed(#"{"id": 7, "mediaType": "movie", "title": "Film"}"#))
        #expect(RequestTitle(unknown)?.listed == nil)
    }
}
