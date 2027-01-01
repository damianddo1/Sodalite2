#if os(tvOS)
import Testing
import UIKit
@testable import Sodalite

/// Moving between the bar and its buttons must not wait for the thumb to let go.
@MainActor
struct TransportPressDownTests {
    private func acts(_ type: UIPress.PressType, quiet: Bool = true, buttons: Bool = false, timeline: Bool = false) -> Bool {
        TransportPressDown.acts(on: type, isQuiet: quiet, isOnButtons: buttons, isOnTimeline: timeline)
    }

    @Test("Up and Down act at once, everywhere in a film or episode")
    func vertical() {
        for type in [UIPress.PressType.upArrow, .downArrow] {
            #expect(acts(type))
            #expect(acts(type, buttons: true))
        }
    }

    @Test("Left and Right act at once on the buttons and in the menus above them, and on the timeline, where they skip")
    func horizontal() {
        for type in [UIPress.PressType.leftArrow, .rightArrow] {
            #expect(acts(type, buttons: true))
            #expect(acts(type, timeline: true))
            // An error, a prompt or a search has them: neither place.
            #expect(!acts(type))
        }
    }

    @Test("Live TV and every other button keep acting on the release")
    func others() {
        #expect(!acts(.upArrow, quiet: false))
        #expect(!acts(.leftArrow, quiet: false, buttons: true))
        #expect(!acts(.leftArrow, quiet: false, timeline: true))
        for type in [UIPress.PressType.select, .menu, .playPause] { #expect(!acts(type, buttons: true)) }
    }

    @Test("Select and Back act at once only for the menus")
    func menus() {
        for type in [UIPress.PressType.select, .menu] {
            #expect(TransportPressDown.acts(on: type, isQuiet: true, isOnButtons: true, isMenuPress: true))
            #expect(!TransportPressDown.acts(on: type, isQuiet: false, isOnButtons: true, isMenuPress: true))
        }
    }

    @Test("A held arrow waits, then runs, then runs faster")
    func repeats() {
        #expect(TransportPressDown.repeatDelay(after: 0) > TransportPressDown.repeatDelay(after: 1))
        #expect(TransportPressDown.repeatDelay(after: 1) > TransportPressDown.repeatDelay(after: 20))
    }

    @Test("A short swipe moves one row, a long one several, and a drifting thumb none")
    func swipes() {
        #expect([60, 130, -130, 330, 600].map { TransportPressDown.swipeSteps($0) } == [0, 1, -1, 1, 3])
    }
}
#endif
