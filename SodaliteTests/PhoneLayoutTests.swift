import CoreGraphics
import Foundation
import SwiftUI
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

    @Test("a grid of posters fills the width with whole cards", arguments: [
        (CGSize(width: 440, height: 956), 3), (CGSize(width: 393, height: 852), 3), (CGSize(width: 375, height: 812), 3),
    ])
    func grid(size: CGSize, columns: Int) {
        let width = size.width - 40, (metrics, count) = PhoneMetrics(size: size).filling(width, isWide: false)
        let used = metrics.poster.width * CGFloat(count) + metrics.spacing * CGFloat(count - 1)
        #expect(count == columns && used <= width && width - used < CGFloat(count))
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

    /// Saves that come back when the test says so.
    @MainActor private final class Saves {
        private var waiting: [CheckedContinuation<Bool, Never>] = []
        var count: Int { waiting.count }
        func wait() async -> Bool { await withCheckedContinuation { waiting.append($0) } }
        func answer(_ index: Int, _ took: Bool) { waiting[index].resume(returning: took) }
    }

    private func until(_ isDone: () -> Bool) async throws {
        for _ in 0..<200 where !isDone() { try await Task.sleep(for: .milliseconds(5)) }
        #expect(isDone())
    }

    @Test("a refused mark is taken back, and what the server took before it still leaves in time")
    func refused() async throws {
        let marks = PhoneMarks(stays: .milliseconds(150)), item = try item()
        marks.set(item, { $0.isFavorite = true }) { true }
        try await Task.sleep(for: .milliseconds(30))
        marks.set(item, { $0.isPlayed = true }) { false }
        #expect(marks.mark(of: item) == .init(isPlayed: true, isFavorite: true))
        try await until { marks.mark(of: item) == .init(isFavorite: true) }
        try await until { marks.mark(of: item) == nil }
    }

    @Test("marked twice before the first save is done, and both refused: nothing stays")
    func refusedTwice() async throws {
        let marks = PhoneMarks(stays: .seconds(30)), item = try item(), saves = Saves()
        marks.set(item, { $0.isPlayed = true }) { await saves.wait() }
        marks.set(item, { $0.isPlayed = false }) { await saves.wait() }
        try await until { saves.count == 2 }
        saves.answer(1, false)
        saves.answer(0, false)
        try await until { marks.mark(of: item) == nil }
    }

    @Test("another profile sees no marks, not even from a save that comes back later")
    func cleared() async throws {
        let marks = PhoneMarks(stays: .seconds(30)), item = try item(), saves = Saves()
        marks.set(item, { $0.isPlayed = true }) { await saves.wait() }
        try await until { saves.count == 1 }
        marks.clear()
        #expect(marks.mark(of: item) == nil)
        // The next one marks the same title, and the old save answers in between.
        marks.set(item, { $0.isFavorite = true }) { await saves.wait() }
        try await until { saves.count == 2 }
        saves.answer(0, true)
        try await Task.sleep(for: .milliseconds(50))
        #expect(marks.mark(of: item) == .init(isFavorite: true))
        saves.answer(1, true)
        try await Task.sleep(for: .milliseconds(50))
        #expect(marks.mark(of: item) == .init(isFavorite: true))
    }

    @Test("made on a page that reads its titles once, a mark stays until that page closes")
    func heldByPage() async throws {
        let marks = PhoneMarks(stays: .milliseconds(40)), item = try item()
        var page: PhoneMarks.Page? = .init()
        marks.appeared(page!)
        marks.set(item, { $0.isPlayed = true }) { true }
        // Another page over it, or another tab, does not close it.
        marks.disappeared(page!)
        try await Task.sleep(for: .milliseconds(250))
        #expect(marks.mark(of: item) == .init(isPlayed: true))
        page = nil
        try await until { marks.mark(of: item) == nil }
    }

    @Test("a mark made where the page is not on screen does not wait for it")
    func notHeldElsewhere() async throws {
        let marks = PhoneMarks(stays: .milliseconds(40)), item = try item(), page = PhoneMarks.Page()
        marks.appeared(page)
        marks.disappeared(page)
        marks.set(item, { $0.isPlayed = true }) { true }
        try await until { marks.mark(of: item) == nil }
        withExtendedLifetime(page) {}
    }

    @Test("a new search lets the marks of the old one go")
    func reread() async throws {
        let marks = PhoneMarks(stays: .milliseconds(40)), item = try item(), page = PhoneMarks.Page()
        marks.appeared(page)
        marks.set(item, { $0.isFavorite = true }) { true }
        try await Task.sleep(for: .milliseconds(150))
        #expect(marks.mark(of: item) != nil)
        marks.reread(page)
        try await until { marks.mark(of: item) == nil }
    }

    @Test("what the title's own page says, and what was played since, goes into a held mark")
    func corrected() async throws {
        let marks = PhoneMarks(stays: .milliseconds(40)), item = try item(), page = PhoneMarks.Page()
        marks.appeared(page)
        marks.correct(item) { $0.isPlayed = true }
        #expect(marks.mark(of: item) == nil)
        marks.set(item, { $0.isPlayed = true }) { true }
        try await Task.sleep(for: .milliseconds(100))
        marks.correct(item) { $0.isPlayed = false }
        #expect(marks.mark(of: item)?.isPlayed == false)
        marks.played(item.id)
        #expect(marks.mark(of: item) == nil)
    }

    @Test("a collection saves through its page, which shows it and which Play asks")
    func collection() async throws {
        let item = try item(), service = DetailViewModelFavoriteTests.MockItemService()
        let vm = DetailViewModel(
            item: try JSONDecoder().decode(JellyfinItem.self, from: Data(#"{"Id":"c1","Name":"Set","Type":"BoxSet"}"#.utf8)),
            itemService: service, imageService: JellyfinImageService(baseURLProvider: { nil }), userID: "u1")
        #expect(vm.shown(item) == item)
        await vm.setEpisodePlayed(item, isPlayed: true)
        await vm.setEpisodeFavorite(item, isFavorite: true)
        #expect(vm.shown(item).userData?.played == true && vm.shown(item).userData?.isFavorite == true)
        #expect(CollectionPlaybackQueue.startIndex(playedFlags: [item, try other()].map { vm.isPlayed($0) }) == 1)

        // The menu goes the page's way, and offers the opposite once the mark is on.
        let container = DependencyContainer(keychainService: InMemoryKeychain(), httpClient: ProfileSwitchBoundaryTests.HookedHTTPClient())
        var said: [Bool] = []
        var ways = RowCardMenu.Ways(open: { _ in })
        ways.setPlayed = { _, isPlayed in said.append(isPlayed) }
        for title in [item, vm.shown(item)] {
            RowCardMenu.menu(for: title, container, ways: ways).groups.joined().first {
                guard case .symbol(let name) = $0.icon else { return false }
                return ["eye.slash", "checkmark.circle"].contains(name)
            }?.run()
        }
        #expect(said == [true, false])
    }

    private func other() throws -> JellyfinItem {
        try JSONDecoder().decode(JellyfinItem.self, from: Data(#"{"Id":"m2","Name":"Film 2","Type":"Movie"}"#.utf8))
    }

    @Test("a profile switch clears them")
    func switched() throws {
        let item = try item()
        let container = DependencyContainer(keychainService: InMemoryKeychain(), httpClient: ProfileSwitchBoundaryTests.HookedHTTPClient())
        PhoneMarks.shared.set(item, { $0.isPlayed = true }) { true }
        #expect(PhoneMarks.shared.mark(of: item) != nil)
        container.stopSessionScopedMusic()
        #expect(PhoneMarks.shared.mark(of: item) == nil)
    }
}

@Suite("iPhone title pages")
struct PhoneTitleLayoutTests {
    private let closed = CGSize(width: 466, height: 678), wide = CGSize(width: 951, height: 669)
    private let tall = CGSize(width: 669, height: 951), large = CGSize(width: 440, height: 956)

    @Test("the poster and the words beside it have the drawn sizes")
    func hero() {
        let onLarge = PhoneHeroMetrics(size: large, margin: 20, title: "Short")
        #expect(onLarge.top == 232 && onLarge.poster == CGSize(width: 150, height: 225) && !onLarge.isOpen)
        let onClosed = PhoneHeroMetrics(size: closed, margin: 20, title: "Short")
        #expect(onClosed.top == 196 && onClosed.poster == CGSize(width: 104, height: 156))
        let onWide = PhoneHeroMetrics(size: wide, margin: 30, title: "Short")
        #expect(onWide.isOpen && onWide.poster == CGSize(width: 366, height: 549))
        #expect(PhoneHeroMetrics(size: tall, margin: 30, title: "Short").poster == CGSize(width: 234, height: 351))
    }

    @Test("a very long title is set smaller, in every shape")
    func longTitle() {
        let long = String(repeating: "Long ", count: 12)
        for size in [closed, wide, tall, large] {
            #expect(PhoneHeroMetrics(size: size, margin: 20, title: long).name
                < PhoneHeroMetrics(size: size, margin: 20, title: "Short").name)
        }
    }

    @Test("open wide, nothing but the picture stands on the fold")
    func fold() {
        let half = wide.width / 2
        let title = PhoneHeroMetrics(size: wide, margin: 30, title: "Short"), person = PhonePersonMetrics(size: wide, margin: 30)
        #expect(30 + title.poster.width < half - 8 && title.words > half + 8)
        #expect(30 + person.photo.width < half - 8 && person.words > half + 8)
        #expect(PhoneSheetMetrics(size: wide).edges.leading > half + 8)
    }

    @Test("a person's photo is clear of the Back button where that is on the left")
    func person() {
        #expect(PhonePersonMetrics(size: tall, margin: 30).top >= 72)
        #expect(PhonePersonMetrics(size: large, margin: 20).photo == CGSize(width: 166, height: 249))
    }

    @Test("the request sheet's buttons and edges")
    func sheet() {
        #expect(PhoneSheetMetrics(size: closed).button == 41 && PhoneSheetMetrics(size: large).button == 50)
        #expect(PhoneSheetMetrics(size: tall).edges.leading == 85 && PhoneSheetMetrics(size: large).edges.leading == 8)
    }
}

@Suite("iPhone page that is opened, closed or turned")
struct PhonePageAnchorTests {
    private let before: [String: CGFloat] = ["seasons": 600, "cast": 1000, "similar": 1500]
    private let after: [String: CGFloat] = ["seasons": 640, "cast": 960, "similar": 1300]

    @Test("at the top there is nothing to hold on to")
    func top() {
        #expect(PhonePageAnchor.section(at: 0, in: before) == nil)
        #expect(PhonePageAnchor.section(at: 500, in: [:]) == nil)
    }

    @Test("the row under the top of the screen stays there")
    func row() throws {
        let resting = try #require(PhonePageAnchor.section(at: 1100, in: before))
        #expect(resting.id == "cast" && resting.distance == 100)
        #expect(PhonePageAnchor.offset(of: resting, in: after) == 1060)
    }

    @Test("with the title still in view, the first row keeps its distance")
    func partly() throws {
        let resting = try #require(PhonePageAnchor.section(at: 200, in: before))
        #expect(resting.id == "seasons" && resting.distance == -400)
        #expect(PhonePageAnchor.offset(of: resting, in: after) == 240)
    }

    @Test("a row's title comes back below the Back button")
    func bar() throws {
        let resting = try #require(PhonePageAnchor.section(at: 1000, in: before))
        #expect(PhonePageAnchor.offset(of: resting, in: after, bar: 60) == 900)
    }

    @Test("never above the page, and nothing for a row that is gone")
    func bounds() {
        #expect(PhonePageAnchor.offset(of: ("seasons", -900), in: after) == 0)
        #expect(PhonePageAnchor.offset(of: ("gone", 0), in: after) == nil)
    }
}

@Suite("iPhone: pictures loaded ahead")
struct PhonePicturePlanTests {
    private func row(_ name: String, _ count: Int = 20, first: Int = 0, top: CGFloat) -> PhonePicturePlan.Row {
        .init(pictures: (0..<count).map { URL(string: "https://example.com/\(name)\($0)") }, first: first, visible: 3, top: top)
    }

    private func names(_ rows: [PhonePicturePlan.Row], from offset: CGFloat = 0) -> [String] {
        PhonePicturePlan.pictures(rows, from: offset, height: 800).map(\.lastPathComponent)
    }

    @Test("every row gets what it shows first, the nearest one before the others")
    func order() {
        let all = names([row("low", top: 1400), row("near", top: 900)])
        #expect(all.prefix(8) == ["near0", "near1", "near2", "near3", "low0", "low1", "low2", "low3"])
        #expect(all.count == 22 && Set(all).count == 22)
    }

    @Test("cards on screen load their own pictures")
    func onScreen() {
        #expect(names([row("a", top: 400)]) == (3...10).map { "a\($0)" })
    }

    @Test("a row that was moved sideways goes on from there, and keeps a little behind it")
    func sideways() {
        #expect(names([row("a", first: 10, top: 400)]) == (13...19).map { "a\($0)" } + ["a9", "a8", "a7"])
    }

    @Test("short rows, empty rows and cards without a picture are no trouble")
    func edges() {
        #expect(names([row("a", 2, top: 900), row("b", 0, top: 900), row("c", 3, first: 9, top: 100)]) .contains("a1"))
        #expect(names([.init(pictures: [nil, URL(string: "https://example.com/x")], top: 900)]) == ["x"])
    }

    @Test("a row further down comes before one left behind")
    func behind() {
        #expect(names([row("past", top: 0), row("next", top: 2100)], from: 1200).first == "next0")
    }
}

@Suite("iPhone: one picture under several addresses")
struct PictureCopiesTests {
    private func url(_ text: String) -> URL { URL(string: text)! }

    @Test("size and tag make no other picture; the title, the kind and the crop do")
    func names() {
        let copies = PictureCopies()
        copies.keep(url("https://example.com/Items/1/Images/Primary?tag=a&maxWidth=640"))
        #expect(copies.url(for: url("https://example.com/Items/1/Images/Primary?tag=b"))?.query == "tag=a&maxWidth=640")
        #expect(copies.url(for: url("https://example.com/Items/2/Images/Primary")) == nil)
        #expect(copies.url(for: url("https://example.com/Items/1/Images/Logo")) == nil)
        #expect(copies.url(for: url("https://example.com/Items/1/Images/Primary#trimmed")) == nil)
        #expect(copies.url(for: url("https://other.example.com/Items/1/Images/Primary")) == nil)
        copies.removeAll()
        #expect(copies.url(for: url("https://example.com/Items/1/Images/Primary")) == nil)
    }

    @Test("a public picture is known by its own name in every size")
    func publicPictures() {
        let copies = PictureCopies()
        copies.keep(url("https://image.example.com/t/p/w500/abc.jpg"))
        #expect(copies.url(for: url("https://image.example.com/t/p/w1280/abc.jpg")) != nil)
        #expect(copies.url(for: url("https://image.example.com/t/p/w500/abd.jpg")) == nil)
    }
}

/// iPhone and iPad code is not part of the Apple TV tests, so these read it.
@Suite("iPhone VoiceOver")
struct PhoneVoiceOverTests {
    private func source(_ path: String) throws -> String {
        let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: repository.appendingPathComponent("Sodalite/\(path)"), encoding: .utf8)
    }

    @Test("A row drawn by hand is announced as one button")
    func handDrawnRowsAreButtons() throws {
        let text = try source("Components/StableTap.swift")
        let touch = try #require(text.range(of: "let tappable = tracked.onTapGesture"))
        let after = text[touch.upperBound...].prefix(500)
        #expect(after.contains(".accessibilityElement(children: .combine)"))
        #expect(after.contains(".accessibilityAddTraits(.isButton)"))
    }

    @Test("Backgrounds stay hidden on the page in front")
    func backgroundsStayHidden() throws {
        let text = try source("Features/Browse/Phone/PhoneBrowseTab.swift")
        #expect(text.contains(".accessibilityHidden(true, isEnabled: !isChosen)"))
        #expect(!text.contains(".accessibilityHidden(!isChosen)"))
    }

    @Test("Initials are not read before the name")
    func initialsAreSilent() throws {
        let text = try source("Components/ProfileAvatar.swift")
        let initials = try #require(text.range(of: "Text(name.profileInitials)"))
        #expect(text[initials.upperBound...].prefix(300).contains(".accessibilityHidden(true)"))
    }

    @Test("A sheet opened from Settings does not open Settings again")
    func settingsOpensOnce() throws {
        let stack = try source("Extensions/View+PlatformCompat.swift")
        #expect(stack.contains("PhoneSettingsOpening(isTabRoot: !isInsideStack)"))
        #expect(stack.contains(".environment(\\.isInsideStack, true)"))
        #expect(try source("Features/Settings/Phone/PhoneSettingsPage.swift").contains("if isTabRoot, let tab {"))
    }

    @Test("No language shows a text's internal key")
    func everyLanguageHasEveryText() throws {
        let catalog = try #require(try JSONSerialization.jsonObject(
            with: Data(source("Localizable.xcstrings").utf8)) as? [String: Any])
        let strings = try #require(catalog["strings"] as? [String: [String: Any]])
        let texts = strings.compactMapValues { $0["localizations"] as? [String: Any] }.filter { $0.value["en"] != nil }
        let languages = Set(texts.values.flatMap(\.keys))
        #expect(languages.count == 26)
        let missing = texts.filter { Set($0.value.keys) != languages }.keys.sorted()
        #expect(missing.isEmpty, "Run python3 Scripts/xcstrings_fill.py")
    }

    @Test("An iPad is not called a phone")
    func padWording() throws {
        let catalog = try #require(try JSONSerialization.jsonObject(
            with: Data(source("Localizable.xcstrings").utf8)) as? [String: Any])
        let strings = try #require(catalog["strings"] as? [String: [String: Any]])
        for key in ["phone.trouble.offline.body", "phone.trouble.server.body", "phone.trouble.localNetwork.body",
                    "phone.welcome.network", "settings.reset.detail.phone", "settings.appearance.nowPlayingPoster.subtitle"] {
            let phone = try #require(strings[key]?["localizations"] as? [String: [String: Any]])
            let pad = try #require(strings[key + ".ipad"]?["localizations"] as? [String: [String: Any]], "\(key)")
            #expect(Set(pad.keys) == Set(phone.keys), "\(key)")
            for (language, entry) in pad {
                let value = try #require((entry["stringUnit"] as? [String: String])?["value"])
                #expect(value.contains("iPad") && !value.lowercased().contains("phone"), "\(key) \(language)")
            }
        }
        #expect(try source("App/PhoneNotice.swift").contains("\"phone.trouble.server.body.ipad\""))
    }
}

@Suite("iPhone banner swipe")
struct PhoneBannerSwipeTests {
    @Test("The banner's swipe leaves up and down to the page")
    func beginsOnlySideways() throws {
        let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(
            contentsOf: repository.appendingPathComponent("Sodalite/Features/Home/Phone/PhoneHero.swift"), encoding: .utf8)
        #expect(!text.contains("DragGesture("))
        #expect(text.contains("func gestureRecognizerShouldBegin"))
        #expect(text.contains("return abs(way.x) > abs(way.y)"))
    }
}

@Suite("Clock column of a folding phone")
struct PhoneClockColumnTests {
    private let closed = CGSize(width: 466, height: 678), open = CGSize(width: 951, height: 669)

    /// What iOS 27.3 reported on the iPhone Duo, camera included.
    @Test("The column ends where the system says, with and without something in the island")
    func follows() {
        let camera = CGRect(x: 399, y: 29, width: 37, height: 37)
        for end: CGFloat in [174, 245.3, 258.7] {
            let column = CGRect(x: 382, y: 0, width: 84, height: end)
            #expect(PhoneClockColumn.end(in: [camera, column], screen: closed, rail: 84) == end)
        }
        for end: CGFloat in [124, 208] {
            let column = CGRect(x: 867, y: 0, width: 84, height: end)
            #expect(PhoneClockColumn.end(in: [column], screen: open, rail: 84) == end)
        }
    }

    @Test("Nothing else is taken for the column")
    func ignoresTheRest() {
        // The camera alone, the column on its side while the phone turns, and one on the left.
        let others = [CGRect(x: 399, y: 29, width: 37, height: 37), CGRect(x: 777, y: 382, width: 174, height: 84),
                      CGRect(x: 0, y: 0, width: 84, height: 174)]
        #expect(PhoneClockColumn.end(in: others, screen: closed, rail: 84) == nil)
        #expect(PhoneClockColumn.end(in: others, screen: open, rail: 84) == nil)
        #expect(PhoneClockColumn.end(in: [], screen: closed, rail: 84) == nil)
    }

    @Test("Without an answer the picture clears the tallest column")
    func fallback() {
        #expect(PhoneClockColumn.tallest(isClosed: true) >= 258)
        #expect(PhoneClockColumn.tallest(isClosed: false) >= 208)
    }
}
