import AetherEngine
import Foundation

/// The autoplay countdown as one span of time, so what draws it can move without a break and a pause
/// can hold it anywhere.
struct NextEpisodeRun: Equatable {
    let total: Double
    var endsAt: ContinuousClock.Instant
    /// What was left when it was paused.
    var held: Duration?

    init(seconds: Int, now: ContinuousClock.Instant = .now) {
        total = Double(seconds)
        endsAt = now + .seconds(seconds)
    }

    func left(at now: ContinuousClock.Instant = .now) -> Duration { max(.zero, held ?? now.duration(to: endsAt)) }

    /// 0 at the start, 1 when it is time.
    func fraction(at now: ContinuousClock.Instant = .now) -> Double {
        total > 0 ? min(1, max(0, 1 - left(at: now) / .seconds(1) / total)) : 1
    }

    mutating func hold(at now: ContinuousClock.Instant = .now) {
        if held == nil { held = left(at: now) }
    }

    mutating func resume(at now: ContinuousClock.Instant = .now) {
        guard let held else { return }
        endsAt = now + held
        self.held = nil
    }
}

/// Apple TV: the credits shrink into a corner of the next episode's picture.
extension PlayerViewModel {

    /// Whether the next episode screen is up. It takes the place of the card at the same moment, and
    /// waits while someone is in a menu, among the buttons or browsing.
    var isNextUpVisible: Bool {
        isQuietTransport && showNextEpisodeOverlay && nextEpisode != nil && errorMessage == nil
            && !isDropdownOpen && !isScrubbing && !showStatsOverlay
            && !subtitleSearchVisible && !isSubtitleDeletePromptVisible && !player.pictureInPictureActive
            && !(showControls && controlsFocus != .progressBar)
    }

    /// Counts down to `nextEpisodeRun`'s end, then starts the next episode.
    func runNextEpisodeCountdown() {
        nextEpisodeTimer?.cancel()
        // [weak self]: the engine outlives the VM, the countdown timer must not.
        nextEpisodeTimer = Task { [weak self] in
            while !Task.isCancelled {
                guard let run = self?.nextEpisodeRun else { return }
                if run.held != nil {
                    // Parked, not gone: a missing timer would let the clock start a new countdown.
                    try? await Task.sleep(for: .seconds(3600))
                    continue
                }
                let left = run.left()
                let whole = Int((left / .seconds(1)).rounded(.up))
                if self?.nextEpisodeCountdown != whole { self?.nextEpisodeCountdown = whole }
                guard left > .zero else { break }
                try? await Task.sleep(until: run.endsAt - .seconds(whole - 1), clock: .continuous)
            }
            guard !Task.isCancelled, self != nil else { return }
            LogTap.shared.note("[NextEp] countdown_fired")
            // New task: calling playNextEpisode() directly would let a nextEpisodeTimer cancel propagate into player.load (CancellationError).
            Task { @MainActor [weak self] in
                await self?.advanceAfterCountdown()
            }
        }
    }

    /// A paused film holds the countdown with it (Apple TV; the other players let it run on).
    func holdNextEpisodeCountdown() {
        guard isQuietTransport, nextEpisodeTimer != nil, var run = nextEpisodeRun, run.held == nil else { return }
        run.hold()
        nextEpisodeRun = run
        runNextEpisodeCountdown()
    }

    func resumeNextEpisodeCountdown() {
        guard nextEpisodeTimer != nil, var run = nextEpisodeRun, run.held != nil else { return }
        run.resume()
        nextEpisodeRun = run
        runNextEpisodeCountdown()
    }
}
