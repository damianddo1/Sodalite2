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

#if os(tvOS)
/// The glow list: every card that can be selected, and the light it gives off. A new kind of card has to
/// be put on it, or the first test here fails.
struct GlowListTests {
    nonisolated enum Light: Equatable {
        /// Its artwork's, or the neutral one where that is missing or does not load.
        case artwork
        /// The neutral one, always.
        case neutral
        case none(String)
    }

    /// Cards SwiftUI draws, by the file with their focus ring.
    nonisolated static let cards: [String: Light] = [
        "Components/ArtworkTile.swift": .artwork,
        "Components/MediaCard.swift": .artwork,
        "Components/SeerrMediaCard.swift": .artwork,
        "Features/Catalog/CatalogProviderRow.swift": .artwork,
        "Features/Detail/CastCrewRow.swift": .artwork,
        "Features/Detail/EpisodeRowComponents.swift": .artwork,
        "Features/Home/UpcomingRow.swift": .artwork,
        "Features/Discovery/CalendarTile.swift": .artwork,
        "Features/Discovery/OutsideTitleRows.swift": .artwork,
        "Features/Discovery/ReleaseCalendarView.swift": .artwork,
        "Components/ShowAllCard.swift": .neutral,
        "Features/Discovery/HelpMePickView.swift": .neutral,
        "Features/Discovery/PageEntryTile.swift": .neutral,
        "Features/Detail/UpcomingEpisodes.swift": .neutral,
        "Components/MediaCastRow.swift": .none("round portraits on title pages; Search draws its own"),
        "Features/Catalog/CatalogCollectionView.swift": .none("a banner as wide as the page"),
        "Features/Catalog/SeerrEpisodeCard.swift": .none("episodes of a title that is not in the library"),
        "Features/Detail/TrailersAndExtrasRow.swift": .none("YouTube trailers, not on Apple TV; the server's are media cards"),
        "Features/Library/PlaceholderCard.swift": .none("stands in only until the card has loaded"),
        "Features/LiveTV/LiveProgramsView.swift": .none("Live TV has no light"),
        "Features/Settings/SettingsPages.swift": .none("a button, not a card"),
    ]

    /// Pages with a layer for the light. The native rows bring their own.
    nonisolated static let pages = [
        "Features/Detail/TitlePage.swift", "Features/Discovery/DiscoveryGridView.swift",
        "Features/Discovery/HelpMePickView.swift", "Features/Discovery/ReleaseCalendarView.swift",
        "Features/Library/FilteredGridView.swift", "Features/Rows/CardRowsPage.swift",
    ]

    @Test("every card with a focus ring is on the list")
    func listIsComplete() throws {
        let app = Self.app.standardizedFileURL.path + "/"
        let files = try #require(FileManager.default.enumerator(at: Self.app, includingPropertiesForKeys: nil))
        var ringed: Set<String> = []
        for case let file as URL in files where file.pathExtension == "swift" {
            guard try String(contentsOf: file, encoding: .utf8).contains("MediaFocusRing(") else { continue }
            ringed.insert(file.standardizedFileURL.path.replacingOccurrences(of: app, with: ""))
        }
        #expect(ringed == Set(Self.cards.keys))
    }

    @Test("a card gives off the light the list says", arguments: Self.cards.keys.sorted())
    func cardsAreLit(file: String) throws {
        let source = try Self.source(file)
        #expect(source.contains(".artworkLight(") == (Self.cards[file] == .artwork))
        #expect(source.contains(".neutralLight(") == (Self.cards[file] == .neutral))
    }

    @Test("a page that lights its cards has a layer for it", arguments: Self.pages)
    func pagesHaveALayer(file: String) throws {
        let source = try Self.source(file)
        #expect(source.contains(".artworkGlowLayer()"))
        #expect(source.contains(".environment(\\.artworkStage, "))
    }

    private static let app = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sodalite")

    private static func source(_ file: String) throws -> String {
        try String(contentsOf: app.appendingPathComponent(file), encoding: .utf8)
    }
}

/// The light of a card that has no artwork, or whose artwork does not come.
@MainActor
struct NeutralLightTests {
    private let card = CGSize(width: 208, height: 312)

    /// How much light there is, from 0 to 1, `x` and `y` points from the middle of the card.
    private func strength(_ image: CGImage, x: CGFloat, y: CGFloat) throws -> CGFloat {
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let context = try #require(CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let column = width / 2 + Int(x / 8), line = height / 2 + Int(y / 8)
        return CGFloat(pixels[(line * width + column) * 4 + 3]) / 255
    }

    @Test("it shines around the card, not through it, and ends before its edge")
    func shinesAround() throws {
        let glow = try #require(ArtworkGlow.glow(of: nil, card: card, light: .neutral))
        #expect(try strength(glow, x: 0, y: 0) == 0)
        // Nor where the card reaches once it is selected.
        #expect(try strength(glow, x: 104, y: 0) == 0)
        #expect(try strength(glow, x: 0, y: 164) == 0)
        let near = try strength(glow, x: 124, y: 0), far = try strength(glow, x: 244, y: 0)
        #expect(near > far && far > 0)
        #expect(try strength(glow, x: 104 + ArtworkGlow.reach - 16, y: 0) < 0.02)
    }

    @Test("it leaves room for the card as large as it gets", arguments: [150, 208, 270, 430, 640] as [CGFloat])
    func roomForTheLift(width: CGFloat) {
        #expect(abs(ArtworkGlow.selectedScale(width: width) - FocusResponse.card.lifted(width: width).scale) < 0.001)
    }

    @Test("a portrait's light is round")
    func roundIsRound() throws {
        let size = CGSize(width: 200, height: 200)
        let round = try #require(ArtworkGlow.glow(of: nil, card: size, light: .neutral, isRound: true))
        let square = try #require(ArtworkGlow.glow(of: nil, card: size, light: .neutral))
        #expect(try strength(round, x: 128, y: 128) < strength(square, x: 128, y: 128))
    }

    @Test("a card without artwork has it, and the next one of its size has it at once")
    func withoutArtwork() async throws {
        let size = CGSize(width: 211, height: 317)
        #expect(ArtworkReadings.known([], card: size) == nil)
        let reading = try #require(await ArtworkReadings.light(of: [], card: size))
        #expect(reading.light == .neutral && reading.glow != nil)
        #expect(ArtworkReadings.known([], card: size)?.glow === reading.glow)
    }

    @Test("a card whose artwork does not come has it too")
    func failedArtwork() async throws {
        let missing = try #require(URL(string: "http://a.lan/missing.jpg"))
        let reading = try #require(await ArtworkReadings.light(of: [missing], card: card))
        #expect(reading.light == .neutral && reading.glow != nil)
        // Not remembered as that picture's: it may still come.
        #expect(ArtworkReadings.known([missing], card: card) == nil)
    }

    @Test("a card that was left gets none")
    func leftCard() async {
        let task = Task { await ArtworkReadings.light(of: [], card: CGSize(width: 97, height: 89)) }
        task.cancel()
        #expect(await task.value == nil)
    }

    @Test("a tile without artwork leaves nothing behind the rows")
    func tileClearsThePage() {
        let stage = ArtworkStage(), title = UUID(), tile = UUID()
        stage.select(title)
        stage.light(title, reading: ArtworkReading(light: .neutral, glow: nil),
                    source: ArtworkSource(URL(string: "http://a.lan/a.jpg")), size: card, frame: .zero)
        #expect(stage.selection != nil)
        stage.deselect(title)
        stage.select(tile)
        stage.light(tile, reading: ArtworkReading(light: .neutral, glow: nil), source: ArtworkSource(), size: card, frame: .zero)
        #expect(stage.selection == nil)
    }
}
#endif
