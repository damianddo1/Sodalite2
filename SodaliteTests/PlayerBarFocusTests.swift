#if os(tvOS)
import Foundation
import Testing
@testable import Sodalite

/// The buttons of the Apple TV bar: where the focus goes, what each shows, and that nothing the old
/// row offered got lost on the way.
@MainActor
struct PlayerBarFocusTests {
    private typealias Focus = PlayerViewModel.ControlsFocus

    private func item(_ id: String, episode: Bool) throws -> JellyfinItem {
        let json = episode
            ? #"{"Id":"\#(id)","Name":"E","Type":"Episode","SeriesId":"s","SeriesName":"S","RunTimeTicks":18000000000}"#
            : #"{"Id":"\#(id)","Name":"M","Type":"Movie","RunTimeTicks":72000000000}"#
        return try JSONDecoder().decode(JellyfinItem.self, from: Data(json.utf8))
    }

    private func makeVM(episode: Bool = false,
                        service: RecordingPlaybackService = RecordingPlaybackService()) throws -> PlayerViewModel {
        PlayerViewModel(
            item: try item("m1", episode: episode), startFromBeginning: false, playbackService: service, userID: "u",
            preferences: PlaybackPreferences(store: UserDefaults(suiteName: "test.barfocus.\(UUID())")!))
    }

    @Test("The three menus stay at the right end, whatever arrives")
    func order() {
        let full = PlayerViewModel.barFocusOrder(hasSkippableSegment: true, hasNextEpisode: true,
                                                 hasSubtitles: true, hasAudio: true, hasMore: true)
        #expect(full == [.skipSegmentButton, .nextEpisodeButton, .subtitleButton, .audioButton, .moreButton])
        let film = PlayerViewModel.barFocusOrder(hasSkippableSegment: false, hasNextEpisode: false,
                                                 hasSubtitles: true, hasAudio: true, hasMore: true)
        #expect(Array(full.suffix(3)) == film)
    }

    @Test("Up goes to Subtitles first, then to the menu used last, never to Next Episode")
    func landing() {
        let order: [Focus] = [.skipSegmentButton, .nextEpisodeButton, .subtitleButton, .audioButton, .moreButton]
        #expect(PlayerViewModel.barLanding(in: order, last: .subtitleButton) == .subtitleButton)
        #expect(PlayerViewModel.barLanding(in: order, last: .moreButton) == .moreButton)
        #expect(PlayerViewModel.barLanding(in: [.nextEpisodeButton, .audioButton], last: .subtitleButton) == .audioButton)
        #expect(PlayerViewModel.barLanding(in: [], last: .subtitleButton) == nil)
    }

    @Test("The menu opened last is remembered; Next Episode is not a menu")
    func remembers() async throws {
        let vm = try makeVM()
        #expect(vm.lastMenuButton == .subtitleButton)
        vm.activateControl(.moreButton)
        #expect(vm.lastMenuButton == .moreButton)
        vm.activateControl(.nextEpisodeButton)
        #expect(vm.lastMenuButton == .moreButton)
    }

    @Test("Next Episode shows for an episode with a successor, and its arrival leaves the focus alone")
    func nextEpisode() throws {
        let vm = try makeVM(episode: true)
        #expect(!vm.barFocusOrder.contains(.nextEpisodeButton))
        vm.controlsFocus = .moreButton
        vm.nextEpisode = try item("e2", episode: true)
        #expect(vm.barFocusOrder.contains(.nextEpisodeButton))
        #expect(vm.controlsFocus == .moreButton)
    }

    @Test("A film has no Next Episode")
    func film() throws {
        let vm = try makeVM()
        vm.nextEpisode = try item("m2", episode: false)
        #expect(!vm.barFocusOrder.contains(.nextEpisodeButton))
    }

    @Test("Pressed twice, Next Episode moves on once")
    func pressedTwice() async throws {
        let vm = try makeVM(episode: true)
        vm.nextEpisode = try item("e2", episode: true)
        async let first: Void = vm.playNextEpisode()
        async let second: Void = vm.playNextEpisode()
        _ = await (first, second)
        #expect(vm.item.id == "e2")
        vm.stopPlayback()
    }

    @Test("The second press of a double one is not taken as a pause")
    func repeatedSelect() throws {
        let vm = try makeVM(episode: true)
        #expect(!vm.swallowsRepeatedSelect)
        vm.activateControl(.nextEpisodeButton)
        #expect(vm.swallowsRepeatedSelect)
    }

    @Test("Every control without a button is a row of More, and a hidden one stays hidden")
    func more() throws {
        let vm = try makeVM()
        vm.chapters = [
            ChapterInfo(startPositionTicks: 0, name: "A", imageTag: nil),
            ChapterInfo(startPositionTicks: 600_000_000, name: "B", imageTag: nil),
        ]
        #expect(vm.moreMenuRows == [.restartButton, .chapterButton, .qualityButton, .speedButton, .pictureButton])
        vm.preferences.playerControls.setVisible(false, .speed, in: .transport)
        #expect(vm.moreMenuRows == [.restartButton, .chapterButton, .qualityButton, .pictureButton])
        for control in PlayerControlGroup.transport.defaultControls {
            vm.preferences.playerControls.setVisible(false, control, in: .transport)
        }
        #expect(vm.barFocusOrder.isEmpty)
    }

    @Test("Back goes one step: the list, More, closed")
    func back() throws {
        let vm = try makeVM()
        vm.showControls = true
        vm.controlsFocus = .moreButton
        vm.activateControl(.moreButton)
        let speed = try #require(vm.moreMenuRows.firstIndex(of: .speedButton))
        vm.trackDropdown = .more(highlighted: speed)
        vm.confirmDropdownSelection()
        #expect(vm.trackDropdown == .speed(highlighted: vm.activeSpeedIndex))
        vm.stepBackInMenu()
        #expect(vm.trackDropdown == .more(highlighted: speed))
        vm.stepBackInMenu()
        #expect(vm.trackDropdown == .none)
        #expect(vm.showControls)
    }

    @Test("When Skip Intro goes away under the focus, the focus returns to the track")
    func skipLeaves() throws {
        let vm = try makeVM(episode: true)
        vm.controlsFocus = .skipSegmentButton
        vm.setActiveSkipSegment(nil)
        #expect(vm.controlsFocus == .progressBar)
    }
}
#endif
