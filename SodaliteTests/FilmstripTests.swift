#if os(tvOS)
import CoreGraphics
import Foundation
import Testing
import UIKit
@testable import Sodalite

/// The strip of moments: which picture shows what, and where it stands.
@MainActor
struct FilmstripTests {

    private func seconds(_ slots: FilmstripSlots, _ offset: Int) -> Double? {
        slots.slots.first { $0.offset == offset }?.seconds
    }

    @Test("the pictures are one step apart, and the next press lands on the one to the right")
    func stepsApart() {
        var slots = FilmstripSlots()
        slots.show(100, back: 10, forward: 30, duration: 7200)
        #expect(seconds(slots, 0) == 100)
        #expect(seconds(slots, 1) == 130)
        #expect(seconds(slots, -1) == 90)
        #expect(slots.moments.first == 100)
        #expect(slots.moments.count == 7)
    }

    @Test("a step changes the moments and leaves every place where it is")
    func staysInPlace() {
        var slots = FilmstripSlots()
        slots.show(100, back: 10, forward: 10, duration: 7200)
        let places = slots.slots.map(\.offset)
        slots.show(110, back: 10, forward: 10, duration: 7200)
        #expect(seconds(slots, 0) == 110)
        #expect(seconds(slots, 1) == 120)
        slots.show(3000, back: 50, forward: 50, duration: 7200)
        #expect(seconds(slots, -1) == 2950)
        #expect(slots.slots.map(\.offset) == places)
    }

    @Test("past the beginning and the end there is nothing")
    func ends() {
        var slots = FilmstripSlots()
        slots.show(0, back: 10, forward: 10, duration: 7200)
        #expect(seconds(slots, -1) == nil)
        #expect(seconds(slots, 1) == 10)
        slots.show(7200, back: 10, forward: 10, duration: 7200)
        #expect(seconds(slots, 1) == nil)
        #expect(seconds(slots, 0) == 7200)
    }

    @Test("a wide film keeps its shape and its distance from the bar")
    func layout() {
        let normal = FilmstripLayout()
        #expect(normal.size == CGSize(width: 540, height: 304))
        #expect(abs(normal.x(offset: 1) - 960 - 494) < 1)
        #expect(abs(normal.x(offset: -2) - (960 - 494 - 424)) < 1)
        #expect(normal.centerY == 704)
        let wide = FilmstripLayout(aspect: 2.39)
        #expect(wide.size == CGSize(width: 540, height: 226))
        #expect(wide.centerY + wide.size.height / 2 == normal.centerY + normal.size.height / 2)
        #expect(FilmstripLayout(aspect: 4.0 / 3).size.height == 304)
        #expect(FilmstripLayout(aspect: .nan) == normal)
    }

    private func store(_ sheet: Data?) -> TrickplayTileStore {
        let info = TrickplayInfo(width: 32, height: 18, tileWidth: 10, tileHeight: 10,
                                 thumbnailCount: 100, interval: 10000, bandwidth: nil)
        let set = TrickplayTileSet(trickplay: ["s": ["32": info]], mediaSourceID: "s", targetWidth: 32)!
        return TrickplayTileStore(tileSet: set, tileURL: { URL(string: "https://jf.example/\($0)") },
                                  fetch: { _ in sheet })
    }

    private var sheet: Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 320, height: 180), format: format).pngData {
            UIColor.red.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 320, height: 180))
        }
    }

    @Test("server pictures are cut to size, and dropped once the strip has moved past them")
    func cutting() async {
        let tiles = store(sheet)
        #expect(!tiles.isReady(seconds: 50))
        let picture = await tiles.picture(seconds: 50) { true }
        #expect(picture?.width == 32)
        #expect(picture?.height == 18)
        #expect(tiles.isReady(seconds: 50))
        #expect(await tiles.picture(seconds: 60) { false } == nil)
        #expect(await store(nil).picture(seconds: 50) { true } == nil)
        #expect(tiles.pictureIndex(seconds: 59) == 5)
        #expect(tiles.pictureIndex(seconds: 99999) == 99)
    }

    @Test("a larger set is used only when it is larger and cut at the same moments")
    func largerSet() throws {
        func info(_ width: Int, interval: Int = 10000) -> TrickplayInfo {
            TrickplayInfo(width: width, height: width * 9 / 16, tileWidth: 10, tileHeight: 10,
                          thumbnailCount: 100, interval: interval, bandwidth: nil)
        }
        func larger(_ sets: [String: TrickplayInfo]) throws -> Int? {
            let small = try #require(TrickplayTileSet(trickplay: ["s": sets], mediaSourceID: "s", targetWidth: 320))
            return small.larger(in: ["s": sets], mediaSourceID: "s", targetWidth: 640)?.width
        }
        #expect(try larger(["320": info(320), "640": info(640)]) == 640)
        #expect(try larger(["320": info(320)]) == nil)
        #expect(try larger(["640": info(640)]) == nil)
        #expect(try larger(["320": info(320), "640": info(640, interval: 5000)]) == nil)
        #expect(TrickplayTileStore.sheetLimit(for: info(320)) == 3)
        #expect(TrickplayTileStore.sheetLimit(for: info(640)) == 1)
    }

    @Test("large pictures take the place of the small ones, and nothing lesser replaces them")
    func enlarging() async throws {
        let provider = ScrubPreviewProvider()
        provider.configure(serverTiles: store(sheet), largeTiles: store(sheet), enabled: true)
        let pictures = FilmstripPictures(provider: provider)
        pictures.want([50, 60, 40])
        try await Task.sleep(for: .milliseconds(500))
        #expect([4, 5, 6].allSatisfy { pictures.grade(for: $0) == .large })
        let large = try #require(pictures.picture(for: 5))
        pictures.keep(try #require(pictures.picture(for: 4)), as: 5)
        #expect(pictures.picture(for: 5) === large)
        pictures.keep(large, as: 5, grade: .film, seconds: 52)
        #expect(pictures.hasFrame(at: 52))
        #expect(!pictures.hasFrame(at: 57))
        pictures.clear()
        #expect(provider.largeTiles?.decodedSheetCount == 0)
    }

    @Test("the strip loads all its moments and keeps a bounded number of pictures")
    func loading() async throws {
        let provider = ScrubPreviewProvider()
        provider.configure(serverTiles: store(sheet), enabled: true)
        let pictures = FilmstripPictures(provider: provider)
        for start in stride(from: 0.0, to: 900, by: 70) {
            pictures.want((0..<7).map { start + Double($0) * 10 })
            try await Task.sleep(for: .milliseconds(60))
        }
        #expect((84...90).allSatisfy { pictures.picture(for: $0) != nil })
        #expect((0..<100).count { pictures.picture(for: $0) != nil } <= FilmstripPictures.limit)
        pictures.clear()
        #expect(pictures.picture(for: 90) == nil)
    }
}
#endif
