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
}
