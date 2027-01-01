import Foundation
import AetherEngine

/// Sodalite#65, the iOS "Automatic Subtitles > Show when muted" behaviour answered with the app's
/// own subtitles instead of the system's caption box: playing muted switches subtitles on, raising
/// the volume switches them off again.
///
/// The three automatic-caption toggles (muted, skip back, language mismatch) have no read API, so
/// the trigger is what the system DOES with them: it selects a legible option in the player item,
/// which the engine reports as `SystemCaptionRequest`. That signal alone does not say which of the
/// three fired, and the app answers the other two itself (`SkipBackSubtitleWindow`, and the
/// preferred-subtitle settings at load), so the output volume at the moment of the request tells
/// them apart. Reading the volume is only ever used to recognise the mute trigger, never to decide
/// whether the user wants the behaviour: that decision stays with the system setting, which is what
/// makes the request arrive in the first place.
///
/// `PlayerViewModel` owns the wiring; this type owns the decisions so they stay unit-testable
/// without an engine, like `SkipBackSubtitleWindow` and `ForcedSubtitleFallback`.
enum SystemCaptionWindow {
    struct State: Equatable {
        /// The track this window switched on, so closing can never disable a different one.
        var streamIndex: Int
    }

    /// "Muted or very low" is the system's own wording for the trigger, so the band has to be a
    /// little wider than exactly zero.
    static let mutedVolumeCeiling: Float = 0.1

    /// An automatic-caption request opens a window only while the output is muted or very low, and
    /// only when nothing is on screen already: a subtitle the user (or an earlier automatic pick)
    /// chose stays untouched, and a request at normal volume belongs to one of the other two
    /// triggers, which the app answers elsewhere.
    static func shouldOpen(subtitlesActive: Bool, volume: Float) -> Bool {
        guard !subtitlesActive else { return false }
        return volume <= mutedVolumeCeiling
    }

    /// Closes as soon as the output is audible again. The system withdraws its own captions at the
    /// same point, but it cannot tell us so: the engine deselected its option when the request
    /// arrived, so there is no selection left to change back.
    static func shouldClose(state: State?, volume: Float) -> Bool {
        guard state != nil else { return false }
        return volume > mutedVolumeCeiling
    }

    /// The app's own settings decide the language, not the system's pick. iOS resolves the caption
    /// language against its own preferences, which on a German device with English audio still came
    /// out English (device-observed), and someone who set a subtitle language in this app means it
    /// here too. The system's language is kept as the last candidate rather than dropped, so a source
    /// that has nothing in the configured languages still shows what the system asked for.
    ///
    /// `preferredLanguage` is the app's effective audio language, which falls back to the device
    /// locale, so "my language" needs nothing configured to work.
    static func resolveTrack(streams: [MediaStream], requestedLanguage: String?,
                             preferredSubtitleLanguage: String?, preferredLanguage: String?,
                             audioLanguage: String?, unlabelledCountsAsHeard: Bool = false) -> Int? {
        let candidates = [preferredSubtitleLanguage, preferredLanguage, audioLanguage, requestedLanguage]
        for language in candidates.compactMap({ $0 }) {
            if let match = SkipBackSubtitleWindow.bestSubtitle(streams: streams, language: language) {
                return match
            }
        }
        // Same live exception as the skip-back window: a broadcast subtitle stream routinely states
        // no language, and four candidate languages match none of them.
        guard unlabelledCountsAsHeard else { return nil }
        return SkipBackSubtitleWindow.bestUnlabelledSubtitle(streams: streams)
    }
}

/// Keeps the system's own captions off for as long as the app draws the subtitles itself. The player
/// item carries a second copy of them for picture in picture and external screens; when iOS switches
/// that copy on in full screen, its dark box stands behind and above ours, whatever our background
/// setting says, because a style rule hides the copy's text but not the box.
///
/// The engine switches the copy off again too, but stops for good after a handful of requests within a
/// second (a few quick jumps back are enough) and after the first picture in picture. This looks again
/// a moment after every change instead, with growing pauses, so it neither gives up nor spins.
@MainActor
final class SystemCaptionGuard {
    /// The first look comes late enough for the engine to have answered, and reported, the request itself.
    nonisolated static let pauses: [Duration] = [.milliseconds(60), .milliseconds(140), .milliseconds(400), .seconds(1)]

    private let pauses: [Duration]
    /// Switches the system's captions off if they are on and not wanted.
    private let switchOff: () async -> Void
    private var round: Task<Void, Never>?
    private var changedDuringRound = false

    init(pauses: [Duration] = SystemCaptionGuard.pauses, switchOff: @escaping () async -> Void) {
        self.pauses = pauses
        self.switchOff = switchOff
    }

    deinit { round?.cancel() }

    /// Call on every change of the item's selection, and when the picture comes back into the app.
    func captionsMayHaveChanged() {
        guard round == nil else {
            changedDuringRound = true
            return
        }
        round = Task { [weak self, pauses] in
            repeat {
                self?.changedDuringRound = false
                for pause in pauses {
                    try? await Task.sleep(for: pause)
                    guard !Task.isCancelled, let switchOff = self?.switchOff else { return }
                    await switchOff()
                }
            } while self?.changedDuringRound == true
            self?.round = nil
        }
    }
}
