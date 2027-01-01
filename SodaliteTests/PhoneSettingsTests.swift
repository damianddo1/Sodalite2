import Foundation
import SwiftUI
import Testing
@testable import Sodalite

@Suite("iPhone settings", .serialized)
@MainActor
struct PhoneSettingsTests {
    private func preferences(_ name: String) -> (PlaybackPreferences, UserDefaults) {
        let suite = "phoneSettings.\(name)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return (PlaybackPreferences(store: defaults, scope: "s:a", device: DevicePreferences(store: defaults)), defaults)
    }

    @Test("rows between two headings share a card, a heading stands alone")
    func parts() {
        #expect(PhoneSettingsParts.parts([]) == [])
        #expect(PhoneSettingsParts.parts([false, false]) == [0..<2])
        #expect(PhoneSettingsParts.parts([true, false, false, true, false]) == [0..<1, 1..<3, 3..<4, 4..<5])
        #expect(PhoneSettingsParts.parts([true, true, false]) == [0..<1, 1..<2, 2..<3])
    }

    @Test("a dragged row lands where it was let go")
    func drag() {
        for (from, to) in [(0, 3), (3, 0), (1, 4), (2, 2)] {
            var system = Array(0..<4), mine = system
            system.move(fromOffsets: [from], toOffset: to)
            let row = mine.remove(at: from)
            mine.insert(row, at: PhoneArrange.target(from: from, to: to))
            #expect(mine == system)
        }
    }

    @Test("a link on the list replaces the page, a link on a page opens one more")
    func path() {
        let path = PhoneSettingsPath()
        #expect(path.beside == .playback)
        path.open(.general, at: 0)
        path.open(.about, at: 1)
        #expect(path.pages == [.general, .about])
        path.open(.appearance, at: 0)
        #expect(path.pages == [.appearance] && path.beside == .appearance)
        path.back(to: 0)
        #expect(path.pages.isEmpty && path.last[0] == .appearance)
    }

    @Test("Open Sideways is the player's rotation lock, and brings its button back")
    func sideways() {
        let (preferences, _) = preferences("sideways")
        preferences.opensSideways = false
        #expect(!preferences.playerRotationLocked && !preferences.opensSideways)
        preferences.playerControls.setVisible(false, .rotationLock, in: .topBar)
        preferences.opensSideways = true
        #expect(preferences.playerRotationLocked && preferences.opensSideways)
        #expect(preferences.playerControls.isVisible(.rotationLock, in: .topBar))
    }

    @Test("Picture in Picture is on until it is switched off, and the choice is kept")
    func pictureInPicture() {
        let (first, defaults) = preferences("pip")
        #expect(first.startsPictureInPicture)
        first.startsPictureInPicture = false
        let again = PlaybackPreferences(store: defaults, scope: "s:b", device: DevicePreferences(store: defaults))
        #expect(!again.startsPictureInPicture)
    }
}
