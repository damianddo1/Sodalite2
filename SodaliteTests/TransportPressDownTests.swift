#if os(tvOS)
import Testing
import UIKit
@testable import Sodalite

/// Moving between the bar and its buttons must not wait for the thumb to let go.
@MainActor
struct TransportPressDownTests {
    private func acts(_ type: UIPress.PressType, quiet: Bool = true, buttons: Bool = false, menu: Bool = false) -> Bool {
        TransportPressDown.acts(on: type, isQuiet: quiet, isOnButtons: buttons, isMenuOpen: menu)
    }

    @Test("Up and Down act at once, everywhere in a film or episode")
    func vertical() {
        for type in [UIPress.PressType.upArrow, .downArrow] {
            #expect(acts(type))
            #expect(acts(type, buttons: true))
            #expect(acts(type, buttons: true, menu: true))
        }
    }

    @Test("Left and Right act at once on the buttons, but wait on the timeline and in a menu, where a hold means more")
    func horizontal() {
        for type in [UIPress.PressType.leftArrow, .rightArrow] {
            #expect(acts(type, buttons: true))
            #expect(!acts(type))
            #expect(!acts(type, buttons: true, menu: true))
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
