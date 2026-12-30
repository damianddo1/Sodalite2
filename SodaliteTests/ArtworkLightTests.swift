import CoreGraphics
import SwiftUI
import Testing
@testable import Sodalite

/// The colour rules of DESIGN.md, "Color from artwork".
struct ArtworkLightTests {

    /// A 24 x 36 poster whose rows are filled from `bands`: a colour and how many rows it takes.
    private func poster(_ bands: [(rgb: (UInt8, UInt8, UInt8), rows: Int)]) -> [UInt8] {
        bands.flatMap { band in
            [[UInt8]](repeating: [band.rgb.0, band.rgb.1, band.rgb.2, 255], count: band.rows * ArtworkLight.gridWidth)
                .flatMap { $0 }
        }
    }

    private func hue(_ tone: ArtworkLight.Tone) -> CGFloat {
        ArtworkLight.hsl(red: tone.red, green: tone.green, blue: tone.blue).hue * 360
    }

    @Test("the strongest hue leads and a clearly different one follows")
    func twoColours() {
        let light = ArtworkLight.read(rgbx: poster([((200, 40, 40), 24), ((40, 60, 200), 12)]))
        #expect(abs(hue(light.one) - 0) < 3 || abs(hue(light.one) - 360) < 3)
        #expect(abs(hue(light.two) - 232.5) < 3)
    }

    @Test("a neighbouring hue is not a second colour")
    func neighbouringHueIsIgnored() {
        // 5 and 25 degrees: next to each other in 20 degree groups.
        let light = ArtworkLight.read(rgbx: poster([((200, 53, 40), 24), ((200, 107, 40), 12)]))
        #expect(light.one == light.two)
    }

    @Test("a trace of another hue is not a second colour")
    func traceIsIgnored() {
        let light = ArtworkLight.read(rgbx: poster([((200, 40, 40), 33), ((40, 60, 200), 3)]))
        #expect(light.one == light.two)
    }

    @Test("a poster with almost no colour gives neutral light")
    func greyIsNeutral() {
        #expect(ArtworkLight.read(rgbx: poster([((120, 120, 120), 36)])) == .neutral)
        #expect(ArtworkLight.read(rgbx: poster([((0, 0, 0), 36)])) == .neutral)
    }

    @Test("every light is held where it glows on a dark page", arguments: [
        (UInt8(20), UInt8(40), UInt8(90)), (250, 240, 120), (90, 60, 50), (0, 255, 0),
    ])
    func toneIsClamped(rgb: (UInt8, UInt8, UInt8)) {
        let tone = ArtworkLight.read(rgbx: poster([(rgb, 36)])).one
        let read = ArtworkLight.hsl(red: tone.red, green: tone.green, blue: tone.blue)
        #expect(read.saturation >= 0.449 && read.saturation <= 0.951)
        #expect(read.lightness >= 0.579 && read.lightness <= 0.721)
    }
}

#if os(tvOS)
/// What the light may cost: how many screen-sized pictures there are, and that they are finished.
@MainActor
struct ArtworkCostTests {

    private func picture(width: Int, height: Int, _ gray: CGFloat) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(CGColor(srgbRed: gray, green: gray, blue: gray, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    private func select(_ card: UUID, on stage: ArtworkStage) {
        stage.select(card)
        stage.light(card, reading: ArtworkReading(light: .neutral, glow: picture(width: 4, height: 4, 1)),
                    source: ArtworkSource(), size: CGSize(width: 208, height: 312), frame: .zero)
    }

    @Test("one glow is lit and at most one more is fading")
    func glowsAreCapped() {
        let stage = ArtworkStage()
        for _ in 0..<12 {
            let card = UUID()
            select(card, on: stage)
            #expect(stage.glows.count <= 2)
            #expect(stage.glows.filter(\.isOn).map(\.id) == [card])
        }
    }

    @Test("a glow whose card is left at once is still taken away")
    func leftGlowGoes() {
        let stage = ArtworkStage()
        let card = UUID()
        select(card, on: stage)
        stage.deselect(card)
        stage.discard(card)
        #expect(stage.glows.isEmpty)
    }

    private func pixel(_ image: CGImage, x: Int, y: Int) -> [Int] {
        let data = image.dataProvider!.data! as Data
        let start = y * image.bytesPerRow + x * image.bitsPerPixel / 8
        return (0..<3).map { Int(data[data.startIndex + start + $0]) }
    }

    @Test("the page is one opaque picture, the art behind rows at 16 percent")
    func backdropIsFinished() throws {
        let art = picture(width: 192, height: 108, 1)
        let full = HomeBackdropPicture.make(source: art, light: .neutral, opens: true)
        let open = try #require(full.open), deep = try #require(full.deep)
        for image in [open, deep] {
            #expect(image.width == 1920 && image.height == 1080)
            #expect([.none, .noneSkipLast, .noneSkipFirst].contains(image.alphaInfo))
        }
        // Between the pools the ground alone differs: deep = ground + 16 % of the way to open.
        let bare = try #require(HomeBackdropPicture.make(source: nil, light: .neutral, opens: false).deep)
        for (x, y) in [(960, 200), (1200, 420), (700, 100), (1700, 300)] {
            for (channel, seen) in pixel(deep, x: x, y: y).enumerated() {
                let ground = Double(pixel(bare, x: x, y: y)[channel]), bright = Double(pixel(open, x: x, y: y)[channel])
                #expect(abs(Double(seen) - (ground + 0.16 * (bright - ground))) < 3)
            }
        }
    }

    @Test("a page of rows makes no picture it never shows")
    func rowsNeedOnePicture() {
        #expect(HomeBackdropPicture.make(source: nil, light: .neutral, opens: false).open == nil)
    }

    @Test("the clock is drawn once for each minute")
    func clockIsPrepared() throws {
        let clock = try #require(TopBarShadows.clock("9:41"))
        #expect(TopBarShadows.clock("9:41") === clock)
        #expect(TopBarShadows.clock("9:42") !== clock)
        #expect(TopBarShadows.avatar != nil)
    }

    @Test("the ring and the shadow come as stretchable pictures", arguments: [FocusRingPicture.Kind.ring, .shadow])
    func ringIsPrepared(kind: FocusRingPicture.Kind) throws {
        let ring = try #require(FocusRingPicture.picture(kind, radius: 18))
        #expect(ring.renderingMode == .alwaysTemplate)
        #expect(ring.capInsets.top > FocusRingPicture.margin + 18)
    }
}
#endif
