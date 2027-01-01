import CoreGraphics
import SwiftUI
import Testing
@testable import Sodalite

@Suite("iPad layout")
nonisolated struct PadLayoutTests {
    private static let mini = CGSize(width: 744, height: 1133), eleven = CGSize(width: 834, height: 1194)
    private static let thirteen = CGSize(width: 1032, height: 1376)
    private static let upright = [mini, eleven, thirteen]
    private static let all = upright + upright.map(turned)

    private static func turned(_ size: CGSize) -> CGSize { CGSize(width: size.height, height: size.width) }

    @Test("an iPad has shapes of its own, and its smaller windows are phones", arguments: [
        (mini, PhoneMetrics.Shape.padTall), (turned(mini), .padWide), (eleven, .padTall), (turned(thirteen), .padWide),
        (CGSize(width: 795, height: 834), .padTall), (CGSize(width: 597, height: 834), .short),
        (CGSize(width: 398, height: 834), .tall), (CGSize(width: 375, height: 560), .short),
    ])
    func shape(size: CGSize, shape: PhoneMetrics.Shape) {
        #expect(PhoneMetrics(size: size, isPad: true).shape == shape)
    }

    @Test("no phone ever gets an iPad's shape", arguments: all + [CGSize(width: 951, height: 669), CGSize(width: 669, height: 951)])
    func phones(size: CGSize) {
        #expect(!PhoneMetrics(size: size, isPad: false).isPad)
    }

    @Test("an open folding phone keeps every measurement")
    func folding() {
        let wide = PhoneMetrics(size: CGSize(width: 951, height: 669), isPad: false)
        #expect(wide.margin == 30 && wide.spacing == 16 && wide.wide == CGSize(width: 292, height: 164))
        #expect(wide.poster == CGSize(width: 142, height: 213) && wide.hero == 480 && wide.art == 669)
        #expect(wide.heroTrailing == 496 && wide.titleSize == 46 && wide.button == 48 && wide.bottom == 36)
        let tall = PhoneMetrics(size: CGSize(width: 669, height: 951), isPad: false)
        #expect(tall.margin == 30 && tall.poster.width == 140 && tall.hero == 640 && tall.art == 700)
        #expect(tall.heroTrailing == 220 && tall.bottom == 24)
        #expect(PhoneHeroMetrics(size: CGSize(width: 951, height: 669), margin: 30, title: "A", isPad: false).story == 2)
    }

    @Test("cards are larger than on an open folding phone, grow with the screen, and turning changes only how many there are")
    func cards() {
        let sizes = Self.upright.map { PhoneMetrics(size: $0, isPad: true).poster.width }
        #expect(sizes == sizes.sorted() && sizes[0] > 142 && sizes[2] > sizes[0])
        for size in Self.upright {
            let up = PhoneMetrics(size: size, isPad: true), side = PhoneMetrics(size: Self.turned(size), isPad: true)
            #expect(up.poster == side.poster && up.wide == side.wide)
        }
    }

    @Test("sideways, the first row stays in view under a banner taller than an open folding phone's in share")
    func banner() {
        for size in Self.upright.map(Self.turned) {
            let metrics = PhoneMetrics(size: size, isPad: true)
            // The row's title and the room above its cards take about 56.
            #expect(metrics.hero + 56 + metrics.wide.height <= size.height)
            #expect(size.width - metrics.margin - metrics.heroTrailing <= PhoneMetrics.padWords)
        }
        for size in Self.upright { #expect(PhoneMetrics(size: size, isPad: true).hero > 640) }
    }

    @Test("the words begin right after the poster, which ends on the page", arguments: all)
    func title(size: CGSize) {
        let hero = PhoneHeroMetrics(size: size, margin: 40, title: "Short", isPad: true)
        #expect(hero.isOpen && hero.words - 40 - hero.poster.width <= 40)
        #expect(hero.top + hero.poster.height <= (hero.height ?? 0) + 1)
        #expect(hero.poster.width > 234 && size.width - hero.words - 40 > 350)
        let person = PhonePersonMetrics(size: size, margin: 40, isPad: true)
        #expect(person.words - 40 - person.photo.width <= 40)
    }

    @Test("sheets stand in the middle at a comfortable width", arguments: all)
    func sheet(size: CGSize) {
        let edges = PhoneSheetMetrics(size: size, isPad: true).edges
        #expect(edges.leading == edges.trailing && size.width - 2 * edges.leading <= 561)
    }

    @Test("a grid holds five to eight posters, and a phone as many as before", arguments: all)
    func grid(size: CGSize) {
        let metrics = PhoneMetrics(size: size, isPad: true), width = size.width - 2 * metrics.margin
        let count = PhoneGridPlan.columns(width: width, poster: metrics.poster.width, spacing: metrics.spacing, shape: metrics.shape)
        #expect((5...8).contains(count))
        #expect(metrics.splitsSettings)
    }

    @Test("phones keep their grids and their Settings")
    func phoneGrids() {
        func columns(_ width: CGFloat, _ height: CGFloat) -> Int {
            let metrics = PhoneMetrics(size: CGSize(width: width, height: height), isPad: false)
            return PhoneGridPlan.columns(width: width - 2 * metrics.margin, poster: metrics.poster.width,
                                         spacing: metrics.spacing, shape: metrics.shape)
        }
        #expect(columns(440, 956) == 3 && columns(669, 951) == 4 && columns(951, 669) == 6)
        #expect(!PhoneMetrics(size: CGSize(width: 669, height: 951), isPad: false).splitsSettings)
        #expect(PhoneMetrics(size: CGSize(width: 951, height: 669), isPad: false).splitsSettings)
    }

    @Test("a page under the tabs never starts lower than they end")
    func top() {
        #expect(PhoneMetrics.padTop(EdgeInsets(top: 86, leading: 0, bottom: 0, trailing: 0), window: 24) == 86)
        #expect(PhoneMetrics.padTop(EdgeInsets(top: 146, leading: 0, bottom: 0, trailing: 0), window: 24) == 86)
    }

    @Test("a small window's own buttons move the grid's filters along with Back, and nothing moves without them")
    func windowButtons() {
        func bar(_ buttons: CGFloat) -> PhoneGridMetrics {
            PhoneGridMetrics(size: CGSize(width: 431, height: 907), insets: EdgeInsets(top: 86, leading: 0, bottom: 84, trailing: 0),
                             window: 32, margin: 22, buttons: buttons)
        }
        #expect(bar(0).bar.minX == 70)
        #expect(bar(73).bar.minX == 143)
        #expect(bar(73).bar.maxX == bar(0).bar.maxX)
        #expect(bar(73).title == bar(0).title && bar(73).strip == bar(0).strip)
    }

    @Test("a page's own bar makes room for a window's buttons only where it stands beside them")
    func besideWindowButtons() {
        func x(_ width: CGFloat, top: CGFloat, buttons: CGFloat, isPad: Bool = true) -> CGFloat {
            let metrics = PhoneMetrics(size: CGSize(width: width, height: 907), isPad: isPad)
            return PhoneMetrics.leading(metrics, insets: EdgeInsets(top: top, leading: 0, bottom: 84, trailing: 0),
                                        window: 32, buttons: buttons) - metrics.margin
        }
        #expect(x(431, top: 32, buttons: 73) > 0 && x(668, top: 32, buttons: 73) > 0)
        #expect(x(870, top: 86, buttons: 73) == 0)
        #expect(x(440, top: 62, buttons: 0, isPad: false) == 0 && x(669, top: 32, buttons: 0, isPad: false) == 0)
    }
}
