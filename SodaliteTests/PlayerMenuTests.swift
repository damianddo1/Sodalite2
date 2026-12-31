#if os(tvOS)
import Foundation
import Testing
@testable import Sodalite

/// The menus of the Apple TV bar: what they list, how the focus moves, and that nothing the old
/// player offered got lost on the way.
@MainActor
struct PlayerMenuTests {
    private func item(_ id: String, episode: Int? = nil) throws -> JellyfinItem {
        let json = episode.map {
            #"{"Id":"\#(id)","Name":"E\#($0)","Type":"Episode","SeriesId":"s","SeriesName":"S","IndexNumber":\#($0),"RunTimeTicks":18000000000}"#
        } ?? #"{"Id":"\#(id)","Name":"M","Type":"Movie","RunTimeTicks":72000000000}"#
        return try JSONDecoder().decode(JellyfinItem.self, from: Data(json.utf8))
    }

    private func stream(_ index: Int, _ language: String, title: String? = nil, codec: String = "subrip",
                        external: Bool = false) throws -> MediaStream {
        let name = title.map { #","Title":"\#($0)""# } ?? ""
        let json = #"{"Index":\#(index),"Type":"Subtitle","Codec":"\#(codec)","Language":"\#(language)","IsExternal":\#(external)\#(name)}"#
        return try JSONDecoder().decode(MediaStream.self, from: Data(json.utf8))
    }

    private func makeVM(episode: Bool = false) throws -> PlayerViewModel {
        let vm = PlayerViewModel(
            item: try item("e2", episode: episode ? 2 : nil), startFromBeginning: false,
            playbackService: RecordingPlaybackService(), userID: "u",
            preferences: PlaybackPreferences(store: UserDefaults(suiteName: "test.menu.\(UUID())")!))
        vm.chapters = [
            ChapterInfo(startPositionTicks: 0, name: "A", imageTag: nil),
            ChapterInfo(startPositionTicks: 600_000_000, name: "B", imageTag: nil),
        ]
        if episode { vm.seasonEpisodes = try (1...8).map { (n: Int) in try item("e\(n)", episode: n) } }
        vm.showControls = true
        return vm
    }

    private func focused(_ vm: PlayerViewModel) -> PlayerMenuRow? {
        vm.menu?.row.map { vm.menuRows[$0] }
    }

    @Test("Every control of the old row has a place")
    func reachable() throws {
        let vm = try makeVM(episode: true)
        #expect(vm.menuTabs == [.episodes, .chapters, .video, .info])
        #expect(vm.menuRows(on: .more(.video)) == [.quality, .speed, .zoom, .startOver])
        #expect(vm.menuRows(on: .more(.info)) == [.technical])
        #expect(vm.menuRows(on: .more(.episodes)).count == 8)
        #expect(vm.menuRows(on: .subtitles).prefix(3) == [.style, .searchOnline, .subtitlesOff])
        #expect(vm.menuRows(on: .sound).compactMap(\.audioSetting).count == 4)
    }

    @Test("What the viewer hid in Settings stays hidden")
    func hidden() throws {
        let vm = try makeVM(episode: true)
        for control in [PlayerControl.episodes, .speed, .restart] {
            vm.preferences.playerControls.setVisible(false, control, in: .transport)
        }
        #expect(vm.menuTabs == [.chapters, .video, .info])
        #expect(vm.menuRows(on: .more(.video)) == [.quality, .zoom])
        vm.preferences.playerControls.setVisible(false, .quality, in: .transport)
        vm.preferences.playerControls.setVisible(false, .picture, in: .transport)
        #expect(vm.menuTabs == [.chapters, .info])
    }

    @Test("More opens on the episode that plays; a film's More on its chapter")
    func opens() throws {
        let show = try makeVM(episode: true)
        show.activateControl(.moreButton)
        #expect(show.menu == PlayerMenu(page: .more(.episodes), row: 1))
        let film = try makeVM()
        film.activateControl(.moreButton)
        #expect(film.menu == PlayerMenu(page: .more(.chapters), row: 0))
    }

    @Test("Left and right change tabs, up from the first row reaches them, down returns to the content")
    func tabs() throws {
        let vm = try makeVM(episode: true)
        vm.activateControl(.moreButton)
        vm.stepInMenu(by: 1)
        #expect(vm.menu == PlayerMenu(page: .more(.chapters), row: nil))
        vm.stepInMenu(by: 1)
        vm.moveInMenu(by: 1)
        #expect(focused(vm) == .quality)
        vm.moveInMenu(by: -1)
        #expect(vm.menu == PlayerMenu(page: .more(.video), row: nil))
        vm.stepInMenu(by: 1)
        vm.stepInMenu(by: 1)
        #expect(vm.menu?.page == .more(.info))
    }

    @Test("A new press goes around, over the tabs under More, and a held one stops at the end")
    func loops() throws {
        let vm = try makeVM()
        vm.openMenu(.more(.video))
        let last = vm.menuRows.count - 1
        vm.moveInMenu(by: -1, isNewPress: true)
        #expect(vm.menu?.row == nil)
        vm.moveInMenu(by: -1, isNewPress: true)
        #expect(vm.menu?.row == last)
        vm.moveInMenu(by: 1)
        #expect(vm.menu?.row == last)
        vm.moveInMenu(by: 1, isNewPress: true)
        #expect(vm.menu == PlayerMenu(page: .more(.video), row: nil))
        vm.openMenu(.subtitles)
        let end = vm.menuRows.count - 1
        vm.moveInMenu(by: -100)
        vm.moveInMenu(by: -1)
        #expect(vm.menu?.row == 0)
        vm.moveInMenu(by: -1, isNewPress: true)
        #expect(vm.menu?.row == end)
        vm.moveInMenu(by: 1, isNewPress: true)
        #expect(vm.menu?.row == 0)
    }

    @Test("In Video, left and right change the value and never leave the tab")
    func values() throws {
        let vm = try makeVM()
        vm.openMenu(.more(.video))
        vm.moveInMenu(by: 1)
        #expect(focused(vm) == .speed)
        vm.stepInMenu(by: 1)
        #expect(vm.activeSpeedIndex == 3)
        for _ in 0..<9 { vm.stepInMenu(by: -1) }
        #expect(vm.activeSpeedIndex == 0)
        vm.moveInMenu(by: 1)
        vm.confirmDropdownSelection()
        #expect(vm.pictureMode == .fill)
        vm.moveInMenu(by: 1)
        vm.stepInMenu(by: 1)
        #expect(vm.menu?.page == .more(.video))
    }

    @Test("Back goes one step at a time: page, list, closed, bar")
    func back() throws {
        let vm = try makeVM()
        vm.subtitleStreams = [try stream(2, "eng"), try stream(3, "spa")]
        vm.controlsFocus = .subtitleButton
        vm.activateControl(.subtitleButton)
        vm.openMenu(.secondSubtitle)
        vm.stepBackInMenu()
        #expect(focused(vm) == .secondSubtitle)
        vm.stepBackInMenu()
        #expect(focused(vm) == .style)
        vm.stepBackInMenu()
        #expect(!vm.isDropdownOpen)
        #expect(vm.showControls)
        vm.openMenu(.quality)
        vm.stepBackInMenu()
        #expect(focused(vm) == .quality)
        vm.openMenu(.sound)
        vm.stepBackInMenu()
        #expect(vm.menu?.page == .audio)
    }

    @Test("A long list starts with the track that is on, then the viewer's languages; a short one is left alone")
    func order() throws {
        let languages = ["ara", "chi", "dan", "eng", "fre", "ger", "spa", "eng"]
        let streams = try languages.enumerated().map { try stream($0.offset, $0.element) }
        #expect(PlayerViewModel.menuOrder(of: streams, active: 6, preferred: ["eng"]) == [6, 3, 7, 0, 1, 2, 4, 5])
        #expect(PlayerViewModel.menuOrder(of: Array(streams.prefix(5)), active: 4, preferred: ["eng"]) == [0, 1, 2, 3, 4])
    }

    @Test("Picking a subtitle leaves the list as it stands")
    func stable() throws {
        let vm = try makeVM()
        vm.subtitleStreams = try (0..<12).map { try stream($0, "fre") }
        vm.activeSubtitleIndex = 9
        vm.openMenu(.subtitles)
        #expect(focused(vm) == .subtitle(9))
        let before = vm.menuRows
        vm.activeSubtitleIndex = 4
        #expect(vm.menuRows == before)
    }

    @Test("The options sit above the languages, two presses from where the menu opens, and moving down reaches the last")
    func longList() throws {
        let vm = try makeVM()
        vm.subtitleStreams = try (0..<40).map { try stream($0, "fre") }
        vm.openMenu(.subtitles)
        #expect(focused(vm) == .subtitlesOff)
        vm.moveInMenu(by: -2)
        #expect(focused(vm) == .style)
        vm.moveInMenu(by: 100)
        #expect(focused(vm) == .subtitle(39))
    }

    @Test("An arrow shows only where a value can still go")
    func ends() throws {
        let vm = try makeVM()
        func leads(_ row: PlayerMenuRow) -> [Bool] { [vm.canChange(row, by: -1), vm.canChange(row, by: 1)] }
        vm.preferences.subtitleBackground = type(of: vm.preferences.subtitleBackground).allCases.first!
        #expect(leads(.background) == [false, true])
        vm.preferences.subtitleBackground = type(of: vm.preferences.subtitleBackground).allCases.last!
        #expect(leads(.background) == [true, false])
        vm.selectSpeed(index: 0)
        #expect(leads(.speed) == [false, true])
        vm.selectSpeed(index: 2)
        #expect(leads(.speed) == [true, true])
        vm.preferences.audioDelayMilliseconds = AudioDelay.limit
        #expect(leads(.audioDelay) == [true, false])
    }

    @Test("Moving inside a menu leaves everything that only asks whether one is open alone")
    func quiet() throws {
        let vm = try makeVM()
        vm.subtitleStreams = try (0..<5).map { try stream($0, "fre") }
        vm.openMenu(.subtitles)
        let changed = Flag()
        withObservationTracking { _ = (vm.isDropdownOpen, vm.menuClearance) } onChange: { changed.isSet = true }
        vm.moveInMenu(by: 1)
        #expect(!changed.isSet)
        vm.hideControls()
        #expect(changed.isSet)
        #expect(!vm.isDropdownOpen)
    }

    nonisolated private final class Flag: @unchecked Sendable { var isSet = false }

    @Test("Only a downloaded subtitle can be deleted by holding Select")
    func delete() throws {
        let vm = try makeVM()
        vm.subtitleStreams = [try stream(2, "eng"), try stream(7, "eng", external: true)]
        vm.openMenu(.subtitles)
        #expect(vm.deletableMenuSubtitle == nil)
        vm.moveInMenu(by: 1)
        #expect(vm.deletableMenuSubtitle == nil)
        vm.moveInMenu(by: 1)
        #expect(vm.deletableMenuSubtitle == 7)
        vm.openMenu(.audio)
        #expect(vm.deletableMenuSubtitle == nil)
    }

    @Test("A picture-based subtitle offers only what can change it")
    func bitmap() throws {
        let vm = try makeVM()
        vm.subtitleStreams = [try stream(2, "eng", codec: "pgssub")]
        #expect(vm.menuRows(on: .style).contains(.size))
        vm.activeSubtitleIndex = 2
        #expect(vm.menuRows(on: .style).first == .position)
        #expect(!vm.menuRows(on: .style).contains(.size))
    }

    @Test("The language and the rest of a track's name come apart, and the language is said once")
    func names() throws {
        let plain = TrackDisplayFormatter.subtitleParts(for: try stream(1, "eng"))
        #expect(plain.name == "English" && plain.detail == nil)
        let sdh = TrackDisplayFormatter.subtitleParts(for: try stream(1, "eng", title: "English (SDH)"))
        #expect(sdh.name == "English" && sdh.detail == "SDH")
    }

    @Test("Subtitles make room for the menu only while it is open")
    func clearance() throws {
        let vm = try makeVM()
        #expect(vm.menuClearance == 0)
        vm.openMenu(.subtitles)
        #expect(vm.menuClearance == 680)
        vm.openMenu(.more(.video))
        #expect(vm.menuClearance == 760)
        vm.stepBackInMenu()
        #expect(vm.menuClearance == 0)
    }

    @Test("A wide film is still 4K")
    func resolution() {
        #expect(PlayerMenuInfo.resolution(3840 * 9 / 16) == "4K")
        #expect(PlayerMenuInfo.resolution(1080) == "1080p")
        #expect(PlayerMenuInfo.resolution(0) == nil)
    }
}
#endif
