import CoreGraphics
import Testing
@testable import Sodalite

/// How the iPhone's full grid finds a line again after the phone was opened, closed or turned.
struct PhoneGridPlanTests {
    private let closed = PhoneGridPlan(columns: 3, top: 160, card: 220, spacing: 16, covered: 60)
    private let open = PhoneGridPlan(columns: 6, top: 170, card: 260, spacing: 20, covered: 70)

    @Test("a line is found again where it was put", arguments: [0, 3, 27, 299])
    func sameLine(index: Int) {
        #expect(closed.first(at: closed.offset(of: index), of: 300) == index / 3 * 3)
        #expect(open.first(at: open.offset(of: index), of: 300) == index / 6 * 6)
    }

    @Test("a card stays in the first line when there are more beside it")
    func otherShape() {
        let index = closed.first(at: closed.offset(of: 45), of: 300)
        let line = open.first(at: open.offset(of: index), of: 300)
        #expect((line..<line + 6).contains(45))
    }

    @Test("nothing is asked for past the ends")
    func ends() {
        #expect(closed.first(at: -200, of: 10) == 0)
        #expect(closed.first(at: 90_000, of: 10) == 9)
        #expect(closed.first(at: 500, of: 0) == 0)
    }

    @Test("three beside each other, four and six on an open phone")
    func columns() {
        #expect(PhoneGridPlan.columns(width: 390, poster: 126, spacing: 12, shape: .tall) == 3)
        #expect(PhoneGridPlan.columns(width: 338, poster: 116, spacing: 12, shape: .short) == 3)
        #expect(PhoneGridPlan.columns(width: 599, poster: 140, spacing: 16, shape: .openTall) == 4)
        #expect(PhoneGridPlan.columns(width: 801, poster: 142, spacing: 16, shape: .openWide) == 6)
    }
}
