#if os(tvOS)
import Foundation
import Testing
import UIKit
@testable import Sodalite

/// The Apple TV's next episode screen: when it is up, what it says, and a countdown that can wait.
@MainActor
struct NextUpTests {

    private func item(_ json: String) throws -> JellyfinItem {
        try JSONDecoder().decode(JellyfinItem.self, from: Data(json.utf8))
    }

    private var next: JellyfinItem {
        get throws {
            try item(#"{"Id":"e2","Name":"Second","Type":"Episode","SeriesName":"Harbor","SeriesId":"s","ParentIndexNumber":5,"IndexNumber":2,"RunTimeTicks":26400000000,"PremiereDate":"2026-03-04T00:00:00.0000000Z","CommunityRating":8.25,"Overview":"A ferry."}"#)
        }
    }

    private func makeVM() throws -> PlayerViewModel {
        let store = PlaybackPreferences(store: UserDefaults(suiteName: "test.nextup.\(UUID())")!)
        store.autoplayNextEpisode = true
        store.autoplayCountdown = true
        let vm = PlayerViewModel(
            item: try item(#"{"Id":"e1","Name":"First","Type":"Episode","SeriesName":"Harbor","SeriesId":"s","RunTimeTicks":26400000000}"#),
            startFromBeginning: false, playbackService: RecordingPlaybackService(), userID: "u", preferences: store)
        vm.nextEpisode = try next
        return vm
    }

    @Test("it takes over from the plain bar, and waits for a menu, the buttons and the filmstrip")
    func visibility() throws {
        let vm = try makeVM()
        #expect(!vm.isNextUpVisible)
        vm.showNextEpisodeOverlay = true
        #expect(vm.isNextUpVisible)
        vm.showControls = true
        #expect(vm.isNextUpVisible)
        vm.controlsFocus = .subtitleButton
        #expect(!vm.isNextUpVisible)
        vm.hideControls()
        #expect(vm.isNextUpVisible)
        vm.trackDropdown = .menu(PlayerMenu(page: .subtitles))
        #expect(!vm.isNextUpVisible)
        vm.trackDropdown = .none
        vm.isScrubbing = true
        #expect(!vm.isNextUpVisible)
        vm.isScrubbing = false
        vm.nextEpisode = nil
        #expect(!vm.isNextUpVisible)
    }

    @Test("Back clears the screen for the rest of the credits and keeps the advance")
    func back() throws {
        let vm = try makeVM()
        vm.showNextEpisodeOverlay = true
        vm.startNextEpisodeCountdown(from: 10)
        #expect(vm.nextEpisodeRun?.total == 10)
        vm.cancelNextEpisode()
        #expect(!vm.isNextUpVisible)
        #expect(vm.nextEpisodeRun == nil)
        #expect(vm.nextEpisodeOverlayDismissed)
        #expect(!vm.nextEpisodeCancelled)
    }

    @Test("a pause holds the countdown where it is, and it goes on from there")
    func pausing() async throws {
        let vm = try makeVM()
        vm.startNextEpisodeCountdown(from: 30)
        try await Task.sleep(for: .milliseconds(1200))
        #expect(vm.nextEpisodeCountdown == 29)
        vm.holdNextEpisodeCountdown()
        let held = try #require(vm.nextEpisodeRun?.held)
        try await Task.sleep(for: .milliseconds(1500))
        #expect(vm.nextEpisodeCountdown == 29)
        #expect(vm.nextEpisodeRun?.left() == held)
        // Still there, so the clock does not start another one.
        #expect(vm.nextEpisodeTimer != nil)
        vm.resumeNextEpisodeCountdown()
        #expect(vm.nextEpisodeRun?.held == nil)
        try await Task.sleep(for: .milliseconds(1000))
        #expect(vm.nextEpisodeCountdown == 28)
        vm.resetNextEpisodeOverlayState()
        #expect(vm.nextEpisodeTimer == nil)
        #expect(vm.nextEpisodeRun == nil)
    }

    @Test("the fill runs from empty to full over the countdown")
    func fraction() {
        let start = ContinuousClock.now
        var run = NextEpisodeRun(seconds: 10, now: start)
        #expect(run.fraction(at: start) == 0)
        #expect(abs(run.fraction(at: start + .seconds(4)) - 0.4) < 0.001)
        run.hold(at: start + .seconds(4))
        #expect(abs(run.fraction(at: start + .seconds(9)) - 0.4) < 0.001)
        run.resume(at: start + .seconds(20))
        #expect(abs(run.fraction(at: start + .seconds(23)) - 0.7) < 0.001)
        #expect(run.fraction(at: start + .seconds(60)) == 1)
    }

    @Test("the words, with what is missing or hidden left out")
    func lines() throws {
        let locale = Locale(identifier: "en_US")
        let all = NextUpLines(item: try next, spoilerPolicy: .disabled, locale: locale)
        #expect(all.show == "Harbor")
        #expect(all.title == "Second")
        #expect(all.overview == "A ferry.")
        #expect(all.facts?.contains("Mar 4, 2026") == true)
        #expect(all.facts?.contains("★ 8.") == true)
        var policy = SpoilerPolicy.disabled
        policy.enabled = true
        policy.hideEpisodes = true
        policy.hideEpisodeTitles = true
        let veiled = NextUpLines(item: try next, spoilerPolicy: policy, locale: locale)
        #expect(veiled.overview == nil)
        #expect(veiled.title == nil)
        #expect(veiled.show == "Harbor")
        let film = NextUpLines(item: try item(#"{"Id":"m","Name":"Film","Type":"Movie"}"#), spoilerPolicy: .disabled)
        #expect(film.show == "Film")
        #expect(film.place == nil && film.title == nil && film.facts == nil && film.overview == nil)
    }

    @Test("the corner pictures leave the video open")
    func art() throws {
        let backdrop = NextUpArt.backdrop(of: nil)
        #expect(backdrop.size == NextUpArt.screen)
        let corners = try #require(NextUpArt.corners(of: backdrop).cgImage)
        func alpha(_ x: Int, _ y: Int) -> UInt8 {
            var pixel = [UInt8](repeating: 0, count: 4)
            let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                    space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(corners, in: CGRect(x: -x, y: y - corners.height + 1, width: corners.width, height: corners.height))
            return pixel[3]
        }
        #expect(alpha(corners.width / 2, corners.height / 2) == 0)
        #expect(alpha(1, 1) == 255)
        #expect(alpha(10, 10) == 255)
    }

    @Test("the video goes exactly where the pictures expect it")
    func placement() {
        let full = CGRect(origin: CGPoint(x: -960, y: -540), size: NextUpArt.screen)
        let small = full.applying(NextUpStage.transform).offsetBy(dx: 960, dy: 540)
        #expect(abs(small.minX - NextUpArt.video.minX) < 1 && abs(small.minY - NextUpArt.video.minY) < 1)
        #expect(abs(small.width - NextUpArt.video.width) < 1 && abs(small.height - NextUpArt.video.height) < 1)
    }
}
#endif
