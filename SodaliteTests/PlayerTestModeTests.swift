import Foundation
import Testing
@testable import Sodalite

/// A scripted test must not leave a trace in anybody's watch history.
struct PlayerTestModeTests {
    @Test func everythingThatRecordsAPlaybackIsRefused() {
        let writes: [(HTTPMethod, String)] = [
            (.post, "/Sessions/Playing"), (.post, "/Sessions/Playing/Progress"), (.post, "/Sessions/Playing/Stopped"),
            (.post, "/Users/u/PlayedItems/i"), (.delete, "/Users/u/PlayedItems/i"), (.post, "/UserItems/i/UserData"),
            (.post, "/scrobble/start"), (.post, "/sync/history"), (.delete, "/Items/i"), (.put, "/anything"),
        ]
        for (method, path) in writes { #expect(PlayerTestMode.refuses(method: method, path: path), "\(path)") }
    }

    @Test func readingAndPlayingStillWork() {
        #expect(!PlayerTestMode.refuses(method: .get, path: "/Users/u/Items"))
        #expect(!PlayerTestMode.refuses(method: .post, path: "/Items/i/PlaybackInfo"))
        #expect(!PlayerTestMode.refuses(method: .delete, path: "/Videos/ActiveEncodings"))
    }

    @Test func anOrdinaryLaunchIsNotATest() {
        #expect(!PlayerTestMode.isOn)
    }
}

#if os(tvOS)
struct ClockGapTrackerTests {
    /// Feeds readings 20 ms apart and returns the gaps found.
    private func gaps(_ steps: [Double], rate: Double = 1, seeking: Bool = false) -> [Double] {
        var tracker = ClockGapTracker(), host = 0.0, clock = 0.0, found: [Double] = []
        _ = tracker.add(host: host, clock: clock, rate: rate, seeking: seeking)
        for step in steps {
            host += 0.02
            clock += step
            if let gap = tracker.add(host: host, clock: clock, rate: rate, seeking: seeking).finishedGap { found.append(gap) }
        }
        return found
    }

    @Test func aRunningClockHasNoGap() {
        #expect(gaps(Array(repeating: 0.02, count: 50)).isEmpty)
        #expect(gaps(Array(repeating: 0.03, count: 50), rate: 1.5).isEmpty)
    }

    @Test func aStandingClockIsOneGapOfItsLength() {
        let found = gaps(Array(repeating: 0.02, count: 5) + Array(repeating: 0, count: 10) + [0.02])
        #expect(found.count == 1)
        #expect(abs((found.first ?? 0) - 0.2) < 0.001)
    }

    @Test func aPauseAndASeekAreNotGaps() {
        #expect(gaps(Array(repeating: 0, count: 10) + [0.02], rate: 0).isEmpty)
        #expect(gaps(Array(repeating: 0, count: 10) + [0.02], seeking: true).isEmpty)
    }
}

struct PlayerTestLookupTests {
    @Test func readsMoviesAndEpisodes() {
        let found = PlayerTestLookup.wanted(in: ["app", "-playerTestFind", "movie|A: B|2024;episode|C|1|2;nonsense"])
        #expect(found == [.movie(title: "A: B", year: 2024), .episode(show: "C", season: 1, number: 2)])
        #expect(PlayerTestLookup.wanted(in: ["app"]).isEmpty)
    }
}
#endif
