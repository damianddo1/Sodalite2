#if os(tvOS)
import SwiftUI
import Testing
@testable import Sodalite

/// Lists that go around, and where the small menus stand.
@MainActor
struct MenuLoopTests {
    @Test func aNewPressGoesAroundAndAHeldOneStops() {
        #expect(MenuLoop.next(3, by: 1, count: 4, isNewPress: true) == 0)
        #expect(MenuLoop.next(0, by: -1, count: 4, isNewPress: true) == 3)
        #expect(MenuLoop.next(3, by: 1, count: 4, isNewPress: false) == 3)
        #expect(MenuLoop.next(0, by: -1, count: 4, isNewPress: false) == 0)
        #expect(MenuLoop.next(1, by: 1, count: 4, isNewPress: false) == 2)
        #expect(MenuLoop.next(0, by: 1, count: 1, isNewPress: true) == 0)
        #expect(MenuLoop.next(0, by: 1, count: 0, isNewPress: true) == 0)
    }

    @Test func theEngineKeepsEveryStepButTheOnePastTheEnd() {
        #expect(MenuLoop.target(of: 1, by: 1, count: 4, sinceMove: 1) == nil)
        #expect(MenuLoop.target(of: 3, by: 1, count: 4, sinceMove: 1) == 0)
        // The same press has only just brought the focus to the end.
        #expect(MenuLoop.target(of: 3, by: 1, count: 4, sinceMove: 0.01) == nil)
        #expect(MenuLoop.target(of: 0, by: 1, count: 1, sinceMove: 1) == nil)
    }

    @Test func theBarGoesAroundThroughTheProfilePicture() {
        let tabs: [ShellTab] = [.home, .search, .settings]
        func target(_ focus: TopBarFocus?, _ step: Int, _ since: TimeInterval = 1) -> TopBarFocus? {
            TopBarRing.target(of: focus, by: step, tabs: tabs, sinceMove: since)
        }
        #expect(target(.item(.home), -1) == .profile)
        #expect(target(.item(.settings), 1) == .profile)
        #expect(target(.profile, 1) == .item(.home))
        #expect(target(.item(.search), 1) == nil)
        #expect(target(.item(.settings), 1, 0.01) == nil)
        #expect(target(nil, 1) == nil)
    }

    @Test func aHeldRightDoesNotReachTheProfilePicture() {
        let reach = TopBarReach()
        reach.pressed(.rightArrow, on: .item(.search), last: .settings)
        #expect(!reach.isOpen)
        reach.released()
        #expect(reach.isOpen)
        reach.pressed(.rightArrow, on: .item(.settings), last: .settings)
        #expect(reach.isOpen)
    }

    @Test func aMenuStandsBesideItsCardAndNeverOffTheScreen() {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080), size = CGSize(width: 480, height: 560)
        let left = CGRect(x: 90, y: 400, width: 260, height: 390), right = CGRect(x: 1560, y: 700, width: 260, height: 390)
        #expect(GlassMenuLayout.frame(size, at: .beside(left), on: screen).minX == left.maxX + GlassMenuLayout.gap)
        #expect(GlassMenuLayout.frame(size, at: .beside(right), on: screen).maxX == right.minX - GlassMenuLayout.gap)
        let wide = CGRect(x: 60, y: 200, width: 1800, height: 300), tall = CGSize(width: 480, height: 3000)
        for place in [GlassMenu.Place.beside(left), .beside(right), .beside(wide), .below(left), .above(left), .below(right)] {
            for size in [size, tall] {
                #expect(screen.contains(GlassMenuLayout.frame(size, at: place, on: screen)))
            }
        }
    }

    @Test func aMenuOpensOnWhatIsChecked() {
        func item(_ name: String, _ on: Bool = false) -> GlassMenu.Item { .init(name, symbol: "star", isChecked: on) {} }
        #expect(GlassMenu(title: "", groups: [[item("a"), item("b", true)], [], [item("c")]]).start == 1)
        #expect(GlassMenu(title: "", groups: [[item("a")], [], [item("c")]]).groups.count == 2)
    }

    @Test func aProfileKeepsItsColours() {
        #expect(ProfileTone(userID: "one") == ProfileTone(userID: "one"))
        #expect(Set((0..<40).map { "\(ProfileTone(userID: "user\($0)").light.one)" }).count > 3)
    }
}
#endif
