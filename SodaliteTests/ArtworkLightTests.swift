import CoreGraphics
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
