import CoreGraphics
import Foundation
import Testing
@testable import Sodalite

#if os(tvOS)
/// A glow comes up behind its card, never from the page's corner.
@MainActor
struct ArtworkStageTests {
    private let stage = ArtworkStage()
    private let card = UUID()
    private let size = CGSize(width: 430, height: 108)
    private let place = CGRect(x: 100, y: 200, width: 430, height: 108)

    private func reading() throws -> ArtworkReading {
        let context = try #require(CGContext(
            data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        return ArtworkReading(light: .neutral, glow: try #require(context.makeImage()))
    }

    @Test func aGlowReadEarlierWaitsForItsCardsPlace() throws {
        stage.select(card)
        stage.light(card, reading: try reading(), source: ArtworkSource(), size: size, frame: nil)
        #expect(stage.glows.isEmpty)
        stage.move(card, to: place)
        #expect(stage.glows.map(\.center) == [CGPoint(x: 315, y: 254)])
        #expect(stage.glows.first?.isOn == true)
    }

    @Test func aCardLeftBeforeItHadAPlaceGetsNoGlow() throws {
        stage.select(card)
        stage.light(card, reading: try reading(), source: ArtworkSource(), size: size, frame: nil)
        stage.deselect(card)
        stage.move(card, to: place)
        #expect(stage.glows.isEmpty)
    }

    @Test func theGlowBeforeStaysOnUntilTheNextHasItsPlace() throws {
        let next = UUID()
        stage.select(card)
        stage.light(card, reading: try reading(), source: ArtworkSource(), size: size, frame: place)
        stage.select(next)
        stage.light(next, reading: try reading(), source: ArtworkSource(), size: size, frame: nil)
        #expect(stage.glows.map(\.id) == [card])
        stage.move(next, to: place.offsetBy(dx: 460, dy: 0))
        #expect(stage.glows.map(\.isOn) == [false, true])
    }
}
#endif
