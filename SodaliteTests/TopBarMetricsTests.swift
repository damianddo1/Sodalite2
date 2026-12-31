import CoreGraphics
import Foundation
import Testing
@testable import Sodalite

/// The top bar stands where the system bar stood, so every page keeps the layout it was built
/// against. These are the numbers measured off the system bar in the tvOS 26 simulator.
struct TopBarMetricsTests {
    @Test func aTabRootStartsWhereItStartedUnderTheSystemBar() {
        #expect(TopBarMetrics.systemSafeTop + TopBarMetrics.contentInset == 157)
        #expect(TopBarMetrics.barTop == 46)
        #expect(TopBarMetrics.barHeight == 68)
    }

    @Test func theScrollCarriesTheBarFullyOffScreen() {
        #expect(TopBarMetrics.travel >= TopBarMetrics.barTop + TopBarMetrics.barHeight)
    }

    #if os(tvOS)
    @Test func theStillOfAPageCoversTheScreenInTwoPieces() {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let pieces = PageDissolve.pieces(of: screen, around: CGRect(x: 380, y: 46, width: 1160, height: 67.5))
        #expect(pieces == [CGRect(x: 0, y: 0, width: 1920, height: 114), CGRect(x: 0, y: 114, width: 1920, height: 966)])
        // Over a page that hides the bar there is nothing to leave out.
        #expect(PageDissolve.pieces(of: screen, around: .null) == [screen])
    }
    #endif
}
