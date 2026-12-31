#if os(tvOS)
import AetherEngine
import Foundation
import Testing
@testable import Sodalite

/// Play/Pause on Apple TV: it never brings the bar up, and a paused title can be seen whole.
@MainActor
struct QuietTransportTests {

    private func makeVM(playing: Bool = true) throws -> PlayerViewModel {
        let item = try JSONDecoder().decode(JellyfinItem.self, from: Data(
            #"{"Id":"m1","Name":"Movie","Type":"Movie","RunTimeTicks":72000000000}"#.utf8))
        let vm = PlayerViewModel(
            item: item, startFromBeginning: false, playbackService: RecordingPlaybackService(), userID: "u",
            preferences: PlaybackPreferences(store: UserDefaults(suiteName: "test.quiet.\(UUID())")!))
        vm.isPlaying = playing
        return vm
    }

    private func makeLiveVM() -> PlayerViewModel {
        let channel = JellyfinChannel(id: "c1", name: "c1", channelNumber: nil, imageTags: nil,
                                      currentProgram: nil, userData: nil)
        return PlayerViewModel(
            item: JellyfinItem(liveChannel: channel, program: nil), startFromBeginning: true,
            playbackService: RecordingPlaybackService(), userID: "u",
            preferences: PlaybackPreferences(store: UserDefaults(suiteName: "test.quiet.\(UUID())")!),
            isLiveSession: true, liveChannel: channel)
    }

    @Test("Play/Pause leaves a hidden bar hidden and a showing one showing", arguments: [false, true])
    func playPauseLeavesTheBar(showing: Bool) throws {
        let vm = try makeVM()
        vm.showControls = showing
        vm.togglePlayPause()
        #expect(vm.showControls == showing)
        vm.isPlaying = false
        vm.togglePlayPause()
        #expect(vm.showControls == showing)
    }

    @Test("Select on a hidden bar pauses and brings it up")
    func selectRaises() throws {
        let vm = try makeVM()
        vm.togglePlayPause(raisesControls: true)
        #expect(vm.showControls)
    }

    @Test("Live TV keeps its own behavior")
    func liveStillRaises() {
        let vm = makeLiveVM()
        #expect(!vm.isQuietTransport)
        vm.togglePlayPause()
        #expect(vm.showControls)
        #expect(TransportAutoHide.raisesTransport(errorVisible: false, inputLocked: false))
        #expect(!TransportAutoHide.hides(isPlaying: false))
    }

    @Test("A pause from outside the app does not raise the bar")
    func outsidePause() {
        #expect(!TransportAutoHide.raisesTransport(errorVisible: false, inputLocked: false, quiet: true))
    }

    private func fire(_ vm: PlayerViewModel) async throws {
        vm.scheduleControlsHide(after: .milliseconds(20))
        try await Task.sleep(for: .milliseconds(300))
    }

    @Test("The bar leaves while paused")
    func hidesWhilePaused() async throws {
        let vm = try makeVM(playing: false)
        vm.showControls = true
        try await fire(vm)
        #expect(!vm.showControls)
    }

    @Test("It stays while a menu is open or thumbnails are showing, playing or not", arguments: [false, true])
    func staysWhileBusy(playing: Bool) async throws {
        let vm = try makeVM(playing: playing)
        vm.showControls = true
        vm.trackDropdown = .speed(highlighted: 0)
        try await fire(vm)
        #expect(vm.showControls)
        #expect(vm.trackDropdown == .speed(highlighted: 0))

        vm.trackDropdown = .none
        vm.isScrubbing = true
        try await fire(vm)
        #expect(vm.showControls)

        vm.isScrubbing = false
        try await fire(vm)
        #expect(!vm.showControls)
    }
}
#endif
