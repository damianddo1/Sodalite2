import CoreGraphics
import Foundation
import Testing
@testable import Sodalite

@Suite("iPhone layout")
struct PhoneMetricsTests {
    @Test("the shape comes from the space, never from a phone's name", arguments: [
        (CGSize(width: 466, height: 678), PhoneMetrics.Shape.short), (CGSize(width: 951, height: 669), .openWide),
        (CGSize(width: 669, height: 951), .openTall), (CGSize(width: 440, height: 956), .tall),
        (CGSize(width: 375, height: 812), .tall), (CGSize(width: 956, height: 440), .short),
    ])
    func shape(size: CGSize, shape: PhoneMetrics.Shape) {
        #expect(PhoneMetrics(size: size).shape == shape)
    }

    @Test("cards have the drawn sizes")
    func cards() {
        let closed = PhoneMetrics(size: CGSize(width: 466, height: 678))
        #expect(closed.wide.width == 252 && closed.poster.width == 116 && closed.spacing == 12)
        #expect(closed.hero == 500 && closed.button == 39)
        let open = PhoneMetrics(size: CGSize(width: 951, height: 669))
        #expect(open.wide.width == 292 && open.poster.width == 142 && open.spacing == 16)
        let large = PhoneMetrics(size: CGSize(width: 440, height: 956))
        #expect(large.wide.width == 280 && large.poster.width == 126 && large.hero == 640)
    }

    @Test("on a narrow phone a wide card and the next one's edge still fit, and rows show under the banner")
    func narrow() {
        let small = PhoneMetrics(size: CGSize(width: 375, height: 667))
        #expect(small.margin + small.wide.width + small.spacing < 375)
        #expect(small.hero < 667 * 0.7)
    }

    @Test("open wide, the banner's words end before the fold")
    func fold() {
        let open = PhoneMetrics(size: CGSize(width: 951, height: 669))
        #expect(951 - open.heroTrailing <= 467)
        #expect(951 - open.heroTrailing - open.margin > 400)
    }

    @Test("the loader follows the screen")
    func loader() {
        #expect(NexusLoader.Style.splash.phoneMetrics(.short).side == 128)
        #expect(NexusLoader.Style.splash.phoneMetrics(.tall).side == 150)
        #expect(NexusLoader.Style.page.phoneMetrics(.tall).side == 118)
        #expect(NexusLoader.Style.player.phoneMetrics(.openWide).side == 140)
        #expect(NexusLoader.Style.section.phoneMetrics(.tall).side == 78)
        #expect(NexusLoader.Style.inline.phoneMetrics(.tall).isCrystalOnly)
        #expect(NexusLoader.Style.page.phoneMetrics(.tall).delay == 0.3)
    }
}

@Suite("iPhone light")
struct PhoneLightRuleTests {
    private let rows = [PhoneLightRule.Row(id: "a", middle: 200), .init(id: "b", middle: 420), .init(id: "c", middle: 640)]

    @Test("the row nearest the middle has the light")
    func nearest() {
        #expect(PhoneLightRule.row(nearest: 440, in: rows, holding: nil) == "b")
        #expect(PhoneLightRule.row(nearest: 600, in: rows, holding: nil) == "c")
        #expect(PhoneLightRule.row(nearest: 440, in: [], holding: "a") == nil)
    }

    @Test("a row keeps it until another is clearly nearer")
    func keeps() {
        // 135 from b and 85 from c, then 125 and 95.
        #expect(PhoneLightRule.row(nearest: 555, in: rows, holding: "b") == "c")
        #expect(PhoneLightRule.row(nearest: 545, in: rows, holding: "b") == "b")
        #expect(PhoneLightRule.row(nearest: 545, in: rows, holding: nil) == "c")
        #expect(PhoneLightRule.row(nearest: 545, in: rows, holding: "gone") == "c")
    }

    @Test("the first card with most of it in sight")
    func firstVisible() {
        func first(_ offset: CGFloat) -> Int {
            PhoneLightRule.firstVisible(offset: offset, card: 100, pitch: 112, count: 5)
        }
        #expect(first(0) == 0)
        #expect(first(40) == 0)
        #expect(first(41) == 1)
        #expect(first(152) == 1)
        #expect(first(-60) == 0)
        #expect(first(9000) == 4)
        #expect(PhoneLightRule.firstVisible(offset: 0, card: 100, pitch: 112, count: 0) == 0)
        // A poster behind its place in a Top 10 starts further in.
        #expect(PhoneLightRule.firstVisible(offset: 90, card: 100, pitch: 162, inset: 50, count: 5) == 0)
    }
}

@Suite("iPhone shell")
struct PhoneShellTests {
    @Test("four tabs, and no Discover for someone the catalog is hidden from")
    func tabs() {
        #expect(PhoneShell.tabs(hidesCatalog: false) == [.home, .discover, .browse(.library), .search])
        #expect(PhoneShell.tabs(hidesCatalog: true) == [.home, .browse(.library), .search])
    }

    @Test("what has no tab stays reachable, unless it is hidden or not there")
    func places() {
        let all = PhoneShell.places(
            available: [.home, .liveTV, .music], hasDownloads: true, hasDiscover: true, isHidden: { _ in false })
        #expect(all == [.liveTV, .music, .catalog, .downloads])
        let few = PhoneShell.places(
            available: [.home, .liveTV], hasDownloads: false, hasDiscover: false, isHidden: { $0 == .liveTV })
        #expect(few.isEmpty)
    }
}

@Suite("iPhone marks")
@MainActor
struct PhoneMarksTests {
    private func item() throws -> JellyfinItem {
        try JSONDecoder().decode(JellyfinItem.self, from: Data("""
            {"Id":"m1","Name":"Film","Type":"Movie","UserData":{"Played":false,"IsFavorite":false,
             "PlaybackPositionTicks":100,"PlayedPercentage":40}}
            """.utf8))
    }

    @Test("a mark shows at once, and the card's own word returns after a while")
    func shows() async throws {
        let marks = PhoneMarks(stays: .milliseconds(50)), item = try item()
        marks.set(item, { $0.isPlayed = true }) { true }
        let shown = item.marked(marks.mark(of: item))
        #expect(shown.userData?.played == true)
        #expect(shown.userData?.playbackPositionTicks == 0 && shown.userData?.playedPercentage == nil)
        #expect(shown.userData?.isFavorite == false)
        try await Task.sleep(for: .milliseconds(400))
        #expect(marks.mark(of: item) == nil)
    }

    @Test("a mark the server refused is taken back, and one made before it stays")
    func refused() async throws {
        let marks = PhoneMarks(stays: .seconds(30)), item = try item()
        marks.set(item, { $0.isFavorite = true }) { true }
        try await Task.sleep(for: .milliseconds(50))
        marks.set(item, { $0.isPlayed = true }) { false }
        #expect(marks.mark(of: item) == .init(isPlayed: true, isFavorite: true))
        try await Task.sleep(for: .milliseconds(200))
        #expect(marks.mark(of: item) == .init(isFavorite: true))
    }
}
