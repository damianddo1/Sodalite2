import Foundation
import Testing
@testable import Sodalite

@MainActor
struct MenuReturnTests {
    @Test("the bar takes the focus back from a scroll that is still running out")
    func holdsTheFocus() {
        #expect(MenuReturn.takesFocusBack(sinceMenu: 0.02))
        #expect(MenuReturn.takesFocusBack(sinceMenu: 0.05))
    }

    @Test("a move down a moment later is the viewer's own, and so is one without Menu before it")
    func letsTheViewerGo() {
        #expect(!MenuReturn.takesFocusBack(sinceMenu: MenuReturn.barHolds))
        #expect(!MenuReturn.takesFocusBack(sinceMenu: 5))
        #expect(!MenuReturn.takesFocusBack(sinceMenu: nil))
    }

    @Test("a page that did not get to its top asks again, but not for ever")
    func asksUntilItIsThere() {
        #expect(MenuReturn.asksAgain(isScrolled: true, barHasFocus: true, tries: 1))
        #expect(!MenuReturn.asksAgain(isScrolled: false, barHasFocus: true, tries: 1))
        #expect(!MenuReturn.asksAgain(isScrolled: true, barHasFocus: true, tries: MenuReturn.mostTries))
    }

    @Test("a page the viewer went back into is left where it is")
    func leavesTheViewerAlone() {
        #expect(!MenuReturn.asksAgain(isScrolled: true, barHasFocus: false, tries: 1))
    }

    @Test("a page reads its own scroll, not another tab's")
    func readsItsOwnTab() {
        let ride = ShellBarRide()
        let shows = ShellBarScroll(ride: ride, tab: .browse(.shows))
        let movies = ShellBarScroll(ride: ride, tab: .browse(.movies))
        shows.report(900)
        ride.barHasFocus = true
        #expect(shows.isScrolled && shows.barHasFocus)
        #expect(!movies.isScrolled)
        shows.report(0)
        #expect(!shows.isScrolled)
    }
}
