#if os(tvOS)
import Testing
import UIKit
@testable import Sodalite

/// Moving between the bar and its buttons must not wait for the thumb to let go.
@MainActor
struct TransportPressDownTests {
    private func acts(_ type: UIPress.PressType, quiet: Bool = true, buttons: Bool = false) -> Bool {
        TransportPressDown.acts(on: type, isQuiet: quiet, isOnButtons: buttons)
    }

    @Test("Up and Down act at once, everywhere in a film or episode")
    func vertical() {
        for type in [UIPress.PressType.upArrow, .downArrow] {
            #expect(acts(type))
            #expect(acts(type, buttons: true))
        }
    }

    @Test("Left and Right act at once on the buttons and in the menus above them, but wait on the timeline, where a hold browses")
    func horizontal() {
        for type in [UIPress.PressType.leftArrow, .rightArrow] {
            #expect(acts(type, buttons: true))
            #expect(!acts(type))
        }
    }

    @Test("Live TV and every other button keep acting on the release")
    func others() {
        #expect(!acts(.upArrow, quiet: false))
        #expect(!acts(.leftArrow, quiet: false, buttons: true))
        for type in [UIPress.PressType.select, .menu, .playPause] { #expect(!acts(type, buttons: true)) }
    }
}
#endif
