import Testing
import Foundation
import AetherEngine
@testable import Sodalite

/// Sodalite#65: iOS turns captions on by itself when playback is muted. The engine reports that as
/// a `SystemCaptionRequest` and the app answers it with its own subtitles; this type owns the
/// policy so it stays testable without an engine.
@MainActor
struct SystemCaptionWindowTests {

    private func stream(index: Int, codec: String? = "subrip", lang: String? = "en",
                        title: String? = nil, forced: Bool? = nil) -> MediaStream {
        MediaStream(index: index, type: .subtitle, codec: codec, language: lang,
                    displayTitle: nil, title: title, isDefault: nil, isForced: forced,
                    isExternal: false, height: nil, width: nil, channels: nil,
                    videoRange: nil, videoRangeType: nil, averageFrameRate: nil,
                    realFrameRate: nil, profile: nil, bitRate: nil, dvProfile: nil)
    }

    // MARK: - Opening

    @Test("a request while the output is muted opens the window")
    func opensWhenMuted() {
        #expect(SystemCaptionWindow.shouldOpen(subtitlesActive: false, volume: 0))
    }

    @Test("a very low volume still counts as muted")
    func opensWhenVeryQuiet() {
        #expect(SystemCaptionWindow.shouldOpen(subtitlesActive: false, volume: 0.1))
    }

    /// The skip-back and language-mismatch triggers arrive through the same signal; they are
    /// answered elsewhere and must not switch a second track on here.
    @Test("a request at normal volume belongs to another trigger and is ignored")
    func ignoresRequestAtAudibleVolume() {
        #expect(!SystemCaptionWindow.shouldOpen(subtitlesActive: false, volume: 0.4))
    }

    @Test("a running subtitle is left alone")
    func ignoresRequestWhileSubtitlesRun() {
        #expect(!SystemCaptionWindow.shouldOpen(subtitlesActive: true, volume: 0))
    }

    // MARK: - Closing

    @Test("the window closes as soon as the output is audible again")
    func closesWhenAudible() {
        let state = SystemCaptionWindow.State(streamIndex: 3)
        #expect(SystemCaptionWindow.shouldClose(state: state, volume: 0.2))
    }

    @Test("the window stays open while the output is still muted")
    func staysOpenWhileMuted() {
        let state = SystemCaptionWindow.State(streamIndex: 3)
        #expect(!SystemCaptionWindow.shouldClose(state: state, volume: 0))
        #expect(!SystemCaptionWindow.shouldClose(state: state, volume: 0.05))
    }

    @Test("no window, nothing to close")
    func nothingToCloseWithoutState() {
        #expect(!SystemCaptionWindow.shouldClose(state: nil, volume: 1))
    }

    // MARK: - Track resolution

    /// Device-observed: on a German device with English audio, iOS asked for the English rendition.
    /// The app's own subtitle language has to win over that.
    @Test("the subtitle language set in the app beats the language the system picked")
    func configuredSubtitleLanguageWins() {
        let streams = [stream(index: 1, lang: "de"), stream(index: 2, lang: "en")]
        #expect(SystemCaptionWindow.resolveTrack(
            streams: streams, requestedLanguage: "en",
            preferredSubtitleLanguage: "de", preferredLanguage: "de", audioLanguage: "en") == 1)
    }

    /// `preferredLanguage` is the app's effective audio language, which falls back to the device
    /// locale, so this is the "my language" case with nothing configured at all.
    @Test("without a configured subtitle language the app's own language wins")
    func appLanguageWinsWhenNothingConfigured() {
        let streams = [stream(index: 1, lang: "de"), stream(index: 2, lang: "en")]
        #expect(SystemCaptionWindow.resolveTrack(
            streams: streams, requestedLanguage: "en",
            preferredSubtitleLanguage: nil, preferredLanguage: "de", audioLanguage: "en") == 1)
    }

    @Test("with nothing in the configured languages the language being heard is used")
    func fallsBackToAudioLanguage() {
        let streams = [stream(index: 1, lang: "en"), stream(index: 2, lang: "fr")]
        #expect(SystemCaptionWindow.resolveTrack(
            streams: streams, requestedLanguage: "fr",
            preferredSubtitleLanguage: "de", preferredLanguage: "de", audioLanguage: "en") == 1)
    }

    @Test("the system's own pick is the last resort, not the first")
    func requestedLanguageIsTheLastResort() {
        let streams = [stream(index: 1, lang: "fr")]
        #expect(SystemCaptionWindow.resolveTrack(
            streams: streams, requestedLanguage: "fr",
            preferredSubtitleLanguage: "de", preferredLanguage: "de", audioLanguage: "en") == 1)
    }

    @Test("nothing matching means nothing is switched on")
    func resolvesToNothing() {
        let streams = [stream(index: 1, lang: "de")]
        #expect(SystemCaptionWindow.resolveTrack(
            streams: streams, requestedLanguage: "fr",
            preferredSubtitleLanguage: nil, preferredLanguage: "ja", audioLanguage: "ja") == nil)
    }

    /// Same live exception as the skip-back window: a broadcast subtitle stream states no language,
    /// so none of the four candidate languages can match it.
    @Test("on live an unlabelled track counts as the language being heard")
    func liveTakesTheUnlabelledTrack() {
        let streams = [stream(index: 1, codec: "dvb_teletext", lang: "und")]
        #expect(SystemCaptionWindow.resolveTrack(
            streams: streams, requestedLanguage: "en",
            preferredSubtitleLanguage: nil, preferredLanguage: "de", audioLanguage: "deu",
            unlabelledCountsAsHeard: true) == 1)
    }

    @Test("off live an unlabelled track is not taken")
    func vodLeavesUnlabelledTrackAlone() {
        let streams = [stream(index: 1, lang: "und")]
        #expect(SystemCaptionWindow.resolveTrack(
            streams: streams, requestedLanguage: "en",
            preferredSubtitleLanguage: nil, preferredLanguage: "de", audioLanguage: "deu") == nil)
    }

    @Test("a full track beats an SDH or forced one in the chosen language")
    func picksTheMostUsefulTrack() {
        let streams = [
            stream(index: 1, lang: "en", forced: true),
            stream(index: 2, lang: "en", title: "SDH"),
            stream(index: 3, lang: "en")
        ]
        #expect(SystemCaptionWindow.resolveTrack(
            streams: streams, requestedLanguage: nil,
            preferredSubtitleLanguage: "en", preferredLanguage: nil, audioLanguage: nil) == 3)
    }
}

/// The dark box behind and above our own subtitles: the system's captions, left on in full screen.
@MainActor
struct SystemCaptionGuardTests {
    /// Stands in for the player item: captions the system can switch on, and how often we switched them off.
    @MainActor
    private final class Item {
        var on = false
        var switchedOff = 0
        private var watcher: SystemCaptionGuard?

        init() {
            watcher = SystemCaptionGuard(pauses: [.milliseconds(5), .milliseconds(10)]) { [weak self] in
                await self?.switchOff()
            }
        }

        /// Our own change announces itself too, like the real item's.
        private func switchOff() {
            guard on else { return }
            on = false
            switchedOff += 1
            watcher?.captionsMayHaveChanged()
        }

        func systemSwitchesOn() { on = true; watcher?.captionsMayHaveChanged() }
        func settle() async throws {
            for _ in 0..<200 where on { try await Task.sleep(for: .milliseconds(10)) }
        }
    }

    @Test("captions the system switches on go off again")
    func switchesOff() async throws {
        let item = Item()
        item.systemSwitchesOn()
        try await item.settle()
        #expect(!item.on)
        #expect(item.switchedOff == 1)
    }

    /// The engine's own guard stands down after five requests within a second.
    @Test("it never gives up, however often the system insists")
    func neverGivesUp() async throws {
        let item = Item()
        for _ in 0..<40 {
            item.systemSwitchesOn()
            try await Task.sleep(for: .milliseconds(3))
        }
        try await item.settle()
        #expect(!item.on)
        item.systemSwitchesOn()
        try await item.settle()
        #expect(!item.on)
    }

    /// iPhone and iPad only, and the tests run on Apple TV, so these read the source.
    private func host() throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("Sodalite/Player/PlayerHostController.swift"), encoding: .utf8)
    }

    private func body(of start: String, in text: String) throws -> Substring {
        let from = try #require(text.range(of: start))
        let to = try #require(text.range(of: "\n    }\n", range: from.upperBound..<text.endIndex))
        return text[from.upperBound..<to.lowerBound]
    }

    @Test("coming back from picture in picture hides the copy and looks again")
    func afterPictureInPicture() throws {
        let sync = try body(of: "func syncNativeSubtitleRendering() {", in: host())
        #expect(sync.contains("viewModel.setNativeSubtitleRenditionVisible(false)"))
        #expect(sync.contains("systemCaptionGuard.captionsMayHaveChanged()"))
    }

    @Test("the system keeps drawing subtitles where the app cannot")
    func standsAside() throws {
        let text = try host()
        let drawn = try body(of: "private var systemDrawsSubtitles: Bool {", in: text)
        for place in ["pipActive", "externalPlaybackActive", "isExternalPlaybackActive", ".remoteBypass"] {
            #expect(drawn.contains(place))
        }
        let off = try body(of: "private func switchOffSystemCaptions() async {", in: text)
        #expect(off.components(separatedBy: "!systemDrawsSubtitles").count == 3)
    }
}
