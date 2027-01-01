import Foundation
import Testing
@testable import Sodalite

/// Foreign titles in their own language, everything else in the preferred one.
@MainActor
struct OriginalAudioTests {
    private struct NotUsed: Error {}

    private func audio(_ languages: String?...) -> [MediaStream] {
        languages.enumerated().map { index, language in
            MediaStream(index: index, type: .audio, codec: "eac3", language: language,
                        displayTitle: nil, title: nil, isDefault: nil, isForced: nil, isExternal: false,
                        height: nil, width: nil, channels: 6, videoRange: nil, videoRangeType: nil,
                        averageFrameRate: nil, realFrameRate: nil, profile: nil, bitRate: nil, dvProfile: nil)
        }
    }

    private func item(_ json: String) throws -> JellyfinItem {
        try JSONDecoder().decode(JellyfinItem.self, from: Data(json.utf8))
    }

    // MARK: - The rule

    @Test("the original is found however the file writes it", arguments: [
        ("ja", "jpn"), ("ko", "kor"), ("fr", "fre"), ("de", "ger"), ("zh", "chi"), ("cn", "yue"), ("cn", "chi"),
        ("ta", "tam"), ("fa", "fas"), ("no", "nob"), ("JA", "ja"),
    ])
    func aForeignTitleTakesItsOwnTrack(original: String, tag: String) {
        #expect(OriginalAudio.language(original: original, preferred: "eng", in: audio("eng", tag)) == tag)
    }

    @Test func anEnglishTitleStaysEnglish() {
        #expect(OriginalAudio.language(original: "en", preferred: "eng", in: audio("fre", "eng")) == nil)
    }

    @Test("not known, or not in the file, changes nothing", arguments: [nil, "", "xx", "und", "ko"])
    func theUnknownChangesNothing(original: String?) {
        #expect(OriginalAudio.language(original: original, preferred: "eng", in: audio("eng", "jpn")) == nil)
    }

    @Test func onlySeveralLanguagesAreAChoice() {
        #expect(OriginalAudio.hasChoice(audio("eng", "jpn")))
        #expect(!OriginalAudio.hasChoice(audio("eng", "en")))
        #expect(!OriginalAudio.hasChoice(audio("jpn", nil, "und")))
        #expect(!OriginalAudio.hasChoice([]))
    }

    // MARK: - In the player

    private func player(_ item: JellyfinItem, _ service: Items = Items(), on: Bool = true) -> PlayerViewModel {
        let preferences = PlaybackPreferences(store: UserDefaults(suiteName: "test.originalaudio.\(UUID())")!)
        preferences.preferredAudioLanguage = "eng"
        preferences.originalAudioForForeignTitles = on
        let vm = PlayerViewModel(item: item, startFromBeginning: false, playbackService: RecordingPlaybackService(),
                                 userID: "user", preferences: preferences, itemService: service)
        vm.sourceMediaStreams = audio("eng", "jpn")
        return vm
    }

    private var film: String { #"{"Id":"f","Name":"F","Type":"Movie","ProviderIds":{"Tmdb":"7"}"# }

    @Test func aFilmThatSaysItsLanguageNeedsNoLookup() async throws {
        let service = Items()
        #expect(await player(try item(film + #","OriginalLanguage":"ja"}"#), service).originalAudioLanguage() == "jpn")
        #expect(service.asked.isEmpty)
    }

    @Test func itIsOnUntilSwitchedOff() async throws {
        #expect(PlaybackPreferences(store: UserDefaults(suiteName: "test.originalaudio.\(UUID())")!).originalAudioForForeignTitles)
        #expect(await player(try item(film + #","OriginalLanguage":"ja"}"#), on: false).originalAudioLanguage() == nil)
    }

    @Test func anEpisodeAsksItsShowOnce() async throws {
        let service = Items()
        service.answer = try item(#"{"Id":"show","Name":"S","Type":"Series","OriginalLanguage":"ja"}"#)
        let vm = player(try item(#"{"Id":"e1","Name":"E","Type":"Episode","SeriesId":"show"}"#), service)
        #expect(await vm.originalAudioLanguage() == "jpn")
        #expect(await vm.originalAudioLanguage() == "jpn")
        #expect(service.asked == ["show"])
    }

    @Test func seerrAnswersWhereJellyfinDoesNot() async throws {
        let vm = player(try item(film + "}"))
        var asked: [Int] = []
        vm.originalLanguageLookup = { isSeries, id in
            asked.append(id)
            return isSeries ? nil : "ja"
        }
        #expect(await vm.originalAudioLanguage() == "jpn")
        #expect(asked == [7])
    }

    @Test func aFileWithOneLanguageAsksNobody() async throws {
        let service = Items(), vm = player(try item(#"{"Id":"e1","Name":"E","Type":"Episode","SeriesId":"show"}"#), service)
        vm.sourceMediaStreams = audio("jpn", "jpn")
        #expect(await vm.originalAudioLanguage() == nil)
        #expect(service.asked.isEmpty)
    }

    @Test func aSlowAnswerIsNotWaitedFor() async {
        let start = ContinuousClock.now
        let answer = await OriginalAudio.within(.milliseconds(50)) {
            try? await Task.sleep(for: .seconds(20))
            return "ja"
        }
        #expect(answer == nil)
        #expect(ContinuousClock.now - start < .seconds(5))
    }

    private final class Items: JellyfinItemServiceProtocol, @unchecked Sendable {
        var answer: JellyfinItem?
        private(set) var asked: [String] = []

        func getItemDetail(userID: String, itemID: String) async throws -> JellyfinItem {
            asked.append(itemID)
            guard let answer else { throw NotUsed() }
            return answer
        }
        func getLocalTrailers(userID: String, itemID: String) async throws -> [JellyfinItem] { [] }
        func getSpecialFeatures(userID: String, itemID: String) async throws -> [JellyfinItem] { [] }
        func getSeasons(seriesID: String, userID: String) async throws -> JellyfinItemsResponse { throw NotUsed() }
        func getEpisodes(seriesID: String, seasonID: String, userID: String) async throws -> JellyfinItemsResponse { throw NotUsed() }
        func getSimilarItems(itemID: String, userID: String, limit: Int) async throws -> JellyfinItemsResponse { throw NotUsed() }
        func getPlaylistItems(playlistID: String, userID: String, startIndex: Int, limit: Int) async throws -> JellyfinItemsResponse { throw NotUsed() }
        func setFavorite(userID: String, itemID: String, isFavorite: Bool) async throws {}
        func setPlayed(userID: String, itemID: String, isPlayed: Bool) async throws {}
        func setRating(userID: String, itemID: String, rating: Double?) async throws {}
        func clearPlaybackPosition(userID: String, itemID: String) async throws {}
        func getCollectionItems(userID: String, query: ItemQuery) async throws -> JellyfinItemsResponse { throw NotUsed() }
        func findByTmdbID(userID: String, tmdbID: Int, searchTerm: String?) async throws -> JellyfinItem? { nil }
        func findByProviderIDs(
            userID: String, tmdbID: Int?, tvdbID: Int?, imdbID: String?, includeItemTypes: [ItemType], searchTerm: String?
        ) async throws -> JellyfinItem? { nil }
        func searchPersons(userID: String, name: String, limit: Int) async throws -> [JellyfinItem] { [] }
        func deleteItem(itemID: String) async throws {}
    }
}
