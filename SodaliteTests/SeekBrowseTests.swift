#if os(tvOS)
import Testing
import Foundation
@testable import Sodalite

/// Left and right on the Apple TV remote: one click jumps and plays on, rapid clicks, a hold or a
/// swipe pause on a thumbnail that waits for Select or Back.
@MainActor
struct SeekBrowseTests {

    private static let duration = 7200.0
    private static let start = 744.0  // 12:24, off any round mark on purpose

    private func makeVM(playing: Bool = true) throws -> PlayerViewModel {
        let item = try JSONDecoder().decode(JellyfinItem.self, from: Data(
            #"{"Id":"m1","Name":"Movie","Type":"Movie","RunTimeTicks":72000000000}"#.utf8))
        let vm = PlayerViewModel(
            item: item, startFromBeginning: false, playbackService: RecordingPlaybackService(), userID: "u",
            preferences: PlaybackPreferences(store: UserDefaults(suiteName: "test.seekbrowse.\(UUID())")!))
        vm.progress = Float(Self.start / Self.duration)
        vm.isPlaying = playing
        return vm
    }

    private func isAt(_ vm: PlayerViewModel, _ seconds: Double) -> Bool {
        abs(Double(vm.displayedProgress) * Self.duration - seconds) < 0.05
    }

    @Test("one click jumps 10 seconds and never opens the thumbnails")
    func singleClick() async throws {
        let vm = try makeVM()
        vm.remoteSeekClick(direction: 1)
        #expect(!vm.isSeekBrowsing)
        #expect(isAt(vm, Self.start + 10))
        // The seek is already on its way: nothing waits for a second click.
        #expect(!vm.isScrubbing)
        #expect(vm.skipCommitTask == nil)
        try await Task.sleep(for: .seconds(SeekBrowse.rapidClickWindow + 0.4))
        #expect(!vm.isScrubbing)
        #expect(!vm.isSeekBrowsing)
        #expect(isAt(vm, Self.start + 10))
    }

    @Test("turning the ring moves the thumbnail, stops at the beginning and answers at once on the way back")
    func ring() throws {
        let vm = try makeVM()
        vm.preferences.ringSensitivity = .low
        vm.remoteSeekSwipeBegan()
        #expect(vm.isSeekBrowsing)
        for _ in 0..<72 { vm.browse(byTurns: 1.0 / 36) }
        #expect(isAt(vm, Self.start + 720))
        vm.browse(byTurns: -100)
        #expect(isAt(vm, 0))
        vm.browse(byTurns: 0.5)
        #expect(isAt(vm, 180))
        vm.scrubPanEnded()
        #expect(vm.isSeekBrowsing)
    }

    @Test("a single skip leaves the hidden bar hidden and shows its mark, briefly")
    func quietSkip() async throws {
        let vm = try makeVM()
        vm.remoteSeekClick(direction: 1)
        #expect(!vm.showControls)
        #expect(vm.skipMark == SkipMark(seconds: 10, direction: 1, presses: 1, isShown: true))
        try await Task.sleep(for: .seconds(SeekBrowse.rapidClickWindow + 0.1))
        // A separate press adds up in the same mark; the other way starts again.
        vm.remoteSeekClick(direction: 1)
        #expect(vm.skipMark.seconds == 20)
        #expect(!vm.isSeekBrowsing)
        try await Task.sleep(for: .seconds(SeekBrowse.rapidClickWindow + 0.1))
        vm.remoteSeekClick(direction: -1)
        #expect(vm.skipMark.seconds == 10)
        #expect(vm.skipMark.direction == -1)
        try await Task.sleep(for: .seconds(1))
        #expect(!vm.skipMark.isShown)
        #expect(!vm.showControls)
    }

    @Test("a skip with the bar up leaves it up")
    func skipUnderTheBar() throws {
        let vm = try makeVM()
        vm.showControls = true
        vm.remoteSeekClick(direction: 1)
        #expect(vm.showControls)
        #expect(vm.skipMark.isShown)
        vm.cancelScrub()
    }

    @Test("the filmstrip takes the mark away and brings the bar")
    func browsingHidesTheMark() throws {
        let vm = try makeVM()
        vm.remoteSeekClick(direction: 1)
        vm.remoteSeekClick(direction: 1)
        #expect(!vm.skipMark.isShown)
        #expect(vm.showControls)
        vm.cancelScrub()
    }

    @Test("ten steps at once land where ten single ones do, also at the end")
    func stepsAtOnce() throws {
        let one = try makeVM(), all = try makeVM()
        for vm in [one, all] { vm.beginSeekBrowse() }
        for _ in 0..<10 { one.seekJumpByConfiguredInterval(direction: 1) }
        all.seekJumpByConfiguredInterval(direction: 1, steps: 10)
        #expect(isAt(one, Self.start + 100) && isAt(all, Self.start + 100))
        #expect(one.seekReadout == all.seekReadout)
        all.scrubProgress = Float(7175 / Self.duration)
        all.seekJumpByConfiguredInterval(direction: 1, steps: 10)
        #expect(isAt(all, Self.duration))
        one.cancelScrub(); all.cancelScrub()
    }

    @Test("a click after the first one has landed is another single jump")
    func slowClicks() async throws {
        let vm = try makeVM()
        vm.remoteSeekClick(direction: 1)
        try await Task.sleep(for: .seconds(SeekBrowse.rapidClickWindow + 0.4))
        vm.remoteSeekClick(direction: 1)
        #expect(!vm.isSeekBrowsing)
        #expect(isAt(vm, Self.start + 20))
        vm.cancelScrub()
    }

    @Test("rapid clicks open the thumbnails, count from the start and are not rounded")
    func rapidClicks() async throws {
        let vm = try makeVM()
        vm.remoteSeekClick(direction: 1)
        vm.remoteSeekClick(direction: 1)
        #expect(vm.isSeekBrowsing)
        #expect(vm.seekBrowse?.wasPlaying == true)
        #expect(abs((vm.seekBrowse?.originSeconds ?? 0) - Self.start) < 0.05)
        #expect(isAt(vm, Self.start + 20))
        #expect(vm.scrubTime.hasSuffix("12:44"))

        // No timer lands it, and a later click is still one step.
        try await Task.sleep(for: .seconds(SeekBrowse.rapidClickWindow + 0.4))
        #expect(vm.isSeekBrowsing)
        vm.remoteSeekClick(direction: -1)
        #expect(isAt(vm, Self.start + 10))
        vm.cancelScrub()
    }

    @Test("Back returns to where the first click was made")
    func cancelReturns() throws {
        let vm = try makeVM()
        for _ in 0..<5 { vm.remoteSeekClick(direction: 1) }
        #expect(isAt(vm, Self.start + 50))
        vm.cancelScrub()
        #expect(!vm.isScrubbing)
        #expect(!vm.isSeekBrowsing)
        #expect(isAt(vm, Self.start))
    }

    @Test("a hold goes on from the click it began with, and Back undoes both")
    func holdAfterItsClick() async throws {
        let vm = try makeVM()
        vm.remoteSeekClick(direction: 1)
        vm.remoteSeekHoldBegan(direction: 1)
        #expect(vm.isSeekBrowsing)
        #expect(vm.seekBrowse?.wasPlaying == true)
        #expect(abs((vm.seekBrowse?.originSeconds ?? 0) - Self.start) < 0.05)
        try await Task.sleep(for: .milliseconds(300))
        vm.remoteSeekHoldEnded()
        guard case .press(_, let count, _) = vm.seekReadout else {
            Issue.record("a hold must read as steps")
            return
        }
        #expect(isAt(vm, Self.start + Double(count) * 10))
        vm.cancelScrub()
        #expect(isAt(vm, Self.start))
    }

    @Test("a left skip and then a right one each use their own side's mark")
    func markSides() {
        let mark = SkipMark(seconds: 10, direction: 1, presses: 2, isShown: true)
        #expect(mark.on(side: 1) == mark)
        #expect(mark.on(side: -1) == SkipMark(seconds: 10, direction: -1, presses: 2, isShown: false))
    }

    @Test("Select lands on the thumbnail")
    func commitLands() throws {
        let vm = try makeVM()
        for _ in 0..<3 { vm.remoteSeekClick(direction: -1) }
        vm.commitScrub()
        #expect(!vm.isSeekBrowsing)
        #expect(isAt(vm, Self.start - 30))
    }

    @Test("a hold repeats whole 10-second steps, with no speed levels")
    func holdSteps() async throws {
        let vm = try makeVM()
        vm.remoteSeekHoldBegan(direction: 1)
        // Past the 1.5 s at which a scan would climb a stage.
        let began = ContinuousClock.now
        try await Task.sleep(for: .seconds(2))
        vm.remoteSeekHoldEnded()
        let held = began.duration(to: .now) / .seconds(1)
        #expect(vm.seekScan == nil)
        guard case .press(let seconds, let count, let direction) = vm.seekReadout else {
            Issue.record("a hold must read as steps, not as a rate")
            return
        }
        #expect(seconds == 10)
        #expect(direction == 1)
        #expect(count > 1)
        #expect(Double(count) <= held / SeekBrowse.holdStepInterval + 1)
        #expect(isAt(vm, Self.start + Double(count) * 10))
        vm.cancelScrub()
        #expect(isAt(vm, Self.start))
    }

    @Test("a hold speeds up after 3 seconds and again after 6")
    func holdPace() {
        #expect(SeekBrowse.holdSteps(heldSeconds: 0) == 1)
        #expect(SeekBrowse.holdSteps(heldSeconds: 2.9) == 1)
        #expect(SeekBrowse.holdSteps(heldSeconds: 3) == 5)
        #expect(SeekBrowse.holdSteps(heldSeconds: 5.9) == 5)
        #expect(SeekBrowse.holdSteps(heldSeconds: 6) == 10)
        #expect(SeekBrowse.holdSteps(heldSeconds: 60) == 10)
    }

    @Test("a long hold covers more ground, still in whole 10-second steps, and a new hold starts slow")
    func longHold() async throws {
        let vm = try makeVM()
        vm.remoteSeekHoldBegan(direction: 1)
        try await Task.sleep(for: .seconds(SeekBrowse.fastHoldDelay + 1.5))
        vm.remoteSeekHoldEnded()
        guard case .press(let seconds, let count, _) = vm.seekReadout else {
            Issue.record("a hold must read as steps, not as a rate")
            return
        }
        #expect(seconds == 10)
        #expect(isAt(vm, Self.start + Double(count) * 10))
        // More than the slow pace could have reached in the same time.
        #expect(Double(count) > (SeekBrowse.fastHoldDelay + 1.5) / SeekBrowse.holdStepInterval + 1)

        let reached = Double(vm.displayedProgress) * Self.duration
        vm.remoteSeekHoldBegan(direction: -1)
        try await Task.sleep(for: .milliseconds(50))
        vm.remoteSeekHoldEnded()
        let back = reached - Double(vm.displayedProgress) * Self.duration
        #expect(back > 5 && back < 25)
        vm.cancelScrub()
        #expect(isAt(vm, Self.start))
    }

    @Test("a hold stops at the beginning")
    func holdClamps() async throws {
        let vm = try makeVM()
        vm.progress = Float(15 / Self.duration)
        vm.remoteSeekHoldBegan(direction: -1)
        try await Task.sleep(for: .milliseconds(600))
        #expect(vm.displayedProgress == 0)
        #expect(vm.isSeekBrowsing)
        vm.remoteSeekHoldEnded()
        vm.remoteSeekClick(direction: 1)
        #expect(isAt(vm, 10))
        vm.cancelScrub()
    }

    @Test("a hold moves while it is down and stops where it is let go")
    func hold() async throws {
        let vm = try makeVM()
        vm.remoteSeekHoldBegan(direction: 1)
        #expect(vm.isSeekBrowsing)
        try await Task.sleep(for: .milliseconds(400))
        vm.remoteSeekHoldEnded()
        let reached = Double(vm.displayedProgress) * Self.duration
        #expect(reached > Self.start)
        try await Task.sleep(for: .milliseconds(200))
        #expect(isAt(vm, reached))
        vm.remoteSeekClick(direction: 1)
        #expect(isAt(vm, reached + 10))
        vm.cancelScrub()
        #expect(isAt(vm, Self.start))
    }

    @Test("a swipe moves on from the thumbnail already showing and does not time out")
    func swipe() throws {
        let vm = try makeVM()
        vm.remoteSeekClick(direction: 1)
        vm.remoteSeekClick(direction: 1)
        vm.controlsTimer = nil
        vm.remoteSeekSwipeBegan()
        vm.scrub(delta: 0)
        #expect(isAt(vm, Self.start + 20))
        vm.scrub(delta: 0.1)
        #expect(Double(vm.displayedProgress) * Self.duration > Self.start + 20)
        vm.scrubPanEnded()
        #expect(vm.controlsTimer == nil)
        #expect(vm.isSeekBrowsing)
        vm.cancelScrub()
    }

    @Test("steps stop at the beginning and the end")
    func clamps() throws {
        let vm = try makeVM()
        vm.progress = Float(5 / Self.duration)
        vm.remoteSeekClick(direction: -1)
        vm.remoteSeekClick(direction: -1)
        #expect(vm.displayedProgress == 0)
        vm.cancelScrub()
    }

    @Test("without thumbnails the time still follows")
    func noThumbnails() throws {
        let vm = try makeVM()
        vm.remoteSeekClick(direction: 1)
        vm.remoteSeekClick(direction: 1)
        #expect(vm.scrubPreview.previewImage == nil)
        #expect(vm.showControls)
        #expect(vm.scrubTime.hasSuffix("12:44"))
        vm.cancelScrub()
    }

    @Test("a paused title stays paused when browsing is thrown away")
    func pausedOrigin() throws {
        let vm = try makeVM(playing: false)
        vm.remoteSeekSwipeBegan()
        #expect(vm.seekBrowse?.wasPlaying == false)
        vm.cancelScrub()
    }

    @Test("a pre-roll cannot be browsed")
    func preroll() throws {
        let vm = try makeVM()
        vm.isPlayingPreroll = true
        vm.remoteSeekHoldBegan(direction: 1)
        vm.remoteSeekSwipeBegan()
        #expect(!vm.isSeekBrowsing)
        #expect(!vm.isScrubbing)
    }
}
#endif
