#if os(tvOS)
import SwiftUI
import Testing
@testable import Sodalite

private func row(_ id: String, _ count: Int = 20) -> CardRow {
    CardRow(id: id, title: id, cards: (0..<count).map { RowCard(id: "\(id)-\($0)", title: "Title \($0)") })
}

/// Where Down and Up land, and what forgets it.
struct RowFocusMemoryTests {
    @Test func aRowNotVisitedYetStartsAtItsFirstCard() {
        var memory = RowFocusMemory()
        memory.selected("a-7", in: "a")
        #expect(memory.index(in: row("b")) == 0)
    }

    @Test func aVisitedRowKeepsItsPlace() {
        var memory = RowFocusMemory()
        memory.selected("a-7", in: "a")
        memory.selected("b-2", in: "b")
        #expect(memory.index(in: row("a")) == 7)
        #expect(memory.index(in: row("b")) == 2)
        #expect(memory.row == "b")
    }

    @Test func thePlaceFollowsTheCardAndNotItsNumber() {
        var memory = RowFocusMemory()
        memory.selected("a-7", in: "a")
        var changed = row("a")
        changed.cards.removeFirst(3)
        #expect(memory.index(in: changed) == 4)
        changed.cards.removeAll { $0.id == "a-7" }
        #expect(memory.index(in: changed) == 0)
    }

    @Test func whenACardLeavesItsNeighborTakesThePlace() {
        var memory = RowFocusMemory()
        memory.selected("a-7", in: "a")
        var changed = row("a")
        changed.cards.removeAll { $0.id == "a-7" }
        memory.follow(from: [row("a")], to: [changed])
        #expect(memory.index(in: changed) == 7 && changed.cards[7].id == "a-8")

        memory.selected("a-19", in: "a")
        var shorter = changed
        shorter.cards.removeLast()
        memory.follow(from: [changed], to: [shorter])
        #expect(memory.index(in: shorter) == shorter.cards.count - 1)
    }

    @Test func whenARowLeavesTheNextOneIsRemembered() {
        var memory = RowFocusMemory()
        memory.selected("b-3", in: "b")
        memory.follow(from: [row("a"), row("b"), row("c")], to: [row("a"), row("c")])
        #expect(memory.row == "c")
        memory.follow(from: [row("a"), row("c")], to: [row("a")])
        #expect(memory.row == "a")
    }

    @Test func aRowKnowsWhatLeftItAndWhatCame() {
        #expect(CardRowChange(from: ["a", "b", "c"], to: ["a", "c"])?.removed == [1])
        #expect(CardRowChange(from: ["a", "b"], to: ["a", "b", "c"])?.added == [2])
        let both = CardRowChange(from: ["a", "b", "c", "all"], to: ["a", "c", "d", "all"])
        #expect(both?.removed == [1] && both?.added == [2])
        #expect(CardRowChange(from: ["a", "b"], to: ["b", "a"]) == nil)
        #expect(CardRowChange(from: ["a", "b"], to: ["n", "a", "b"]) == nil)
        #expect(CardRowChange(from: ["a"], to: ["b"]) == nil)
    }

    @Test func forgettingStartsEveryRowOver() {
        var memory = RowFocusMemory()
        memory.selected("a-7", in: "a")
        memory.forget()
        #expect(memory.index(in: row("a")) == 0)
        #expect(memory.row == nil)
    }
}

struct RowsReturnTests {
    @Test func backScrollsFromNearbyAndJumpsFromFartherAway() {
        #expect(RowsReturn.way(from: 0) == .stay)
        #expect(RowsReturn.way(from: 300) == .scroll)
        #expect(RowsReturn.way(from: 2 * 1080) == .scroll)
        #expect(RowsReturn.way(from: 2 * 1080 + 1) == .jump)
    }

    @Test func theNextTwoRowsAreReadyAndARowKeepsItsPicturesForAWhile() {
        #expect(RowsReach.isNear(12, focused: 10))
        #expect(RowsReach.isNear(9, focused: 10))
        #expect(!RowsReach.isNear(14, focused: 10))
        for row in 0..<30 { #expect(!(RowsReach.isNear(row, focused: 10) && RowsReach.isFar(row, focused: 10))) }
        #expect(RowsReach.isFar(17, focused: 10))
    }
}

@MainActor
struct CardRowsControllerTests {
    private let style = CardPictures.Style(posterWidth: 220, scale: 1, theme: .default)

    private func page(_ rows: [CardRow], scale: CGFloat = 1) -> (CardRowsController, UIWindow) {
        let page = CardRowsController(
            stage: ArtworkStage(), actions: .init(auth: { ImageAuth(bases: []) }, barHasFocus: { true }))
        page.insets = UIEdgeInsets(top: 157, left: 80, bottom: 60, right: 80)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        window.rootViewController = page
        window.isHidden = false
        page.set(header: AnyView(Color.clear.frame(height: 136)), status: nil)
        page.set(
            rows: rows, metrics: .tv(scale: scale, shellPaysLeading: false),
            style: CardPictures.Style(posterWidth: 220, scale: scale, theme: .default))
        page.view.layoutIfNeeded()
        return (page, window)
    }

    private func views(_ page: CardRowsController) -> [CardRowView] {
        page.children.first?.view.superview?.subviews.compactMap { $0 as? CardRowView } ?? []
    }

    /// Discover while the service has stopped answering.
    @Test func withoutAHeaderTheFirstRowStandsAtTheTop() {
        let (page, window) = page([row("row0")])
        defer { window.isHidden = true }
        page.set(header: AnyView(EmptyView()), status: nil)
        page.view.setNeedsLayout()
        page.view.layoutIfNeeded()
        #expect(views(page).first?.frame.minY == 24)
    }

    /// The message that the server is out of reach fills the space it is given.
    @Test func whatStandsInTheRowsPlaceIsOnScreen() throws {
        let (page, window) = page([])
        defer { window.isHidden = true }
        let message = Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity).frame(minHeight: 500)
        page.set(header: AnyView(Color.clear.frame(height: 136)), status: AnyView(message))
        page.view.setNeedsLayout()
        page.view.layoutIfNeeded()
        let status = try #require(page.children.last?.view)
        #expect(!status.isHidden)
        #expect(status.frame.height == 500)
    }

    @Test func aPageOpensWithItsFirstScreenAndNothingBelowIt() {
        let (page, window) = page((0..<40).map { row("row\($0)") })
        let ready = views(page).filter(\.isReady)
        #expect(views(page).count == 40)
        #expect(ready.map(\.row.id) == ["row0", "row1"])
        // The cards on screen, not the whole row.
        #expect(ready[0].cards.visibleCells.count < 12)
        window.isHidden = true
    }

    @Test func theNextRowsGetReadyOnceNothingMoves() async throws {
        let (page, window) = page((0..<40).map { row("row\($0)") })
        for _ in 0..<40 where views(page).filter(\.isReady).count < 4 { try await Task.sleep(for: .milliseconds(100)) }
        #expect(views(page).filter(\.isReady).map(\.row.id) == ["row0", "row1", "row2", "row3"])
        window.isHidden = true
    }

    /// A Top 10's cards are of different widths, and still stand one spacing apart.
    @Test(arguments: [1, 1.3] as [CGFloat])
    func cardsStandOneSpacingApart(scale: CGFloat) throws {
        var ranked = row("top", 6)
        for index in ranked.cards.indices { ranked.cards[index].kind = .ranked(index + 1) }
        let (page, window) = page([ranked], scale: scale)
        let view = try #require(views(page).first)
        let frames = (0..<3).compactMap { view.cell(at: $0)?.frame }
        #expect(frames.count == 3)
        for (left, right) in zip(frames, frames.dropFirst()) { #expect(abs(right.minX - left.maxX - 30) < 1) }
        window.isHidden = true
    }

    @Test func aRowIsEnteredAtItsFirstCard() throws {
        let (page, window) = page([row("a"), row("b")])
        let view = try #require(views(page).first)
        #expect(view.indexPathForPreferredFocusedView(in: view.cards)?.item == 0)
        window.isHidden = true
    }

    /// Asked for once: the first press has to be enough, from any distance.
    @Test(arguments: [900, 9000] as [CGFloat])
    func backEndsAtTheTopWithTheRowsAtTheirStart(from distance: CGFloat) async throws {
        let (page, window) = page((0..<40).map { row("row\($0)") })
        let scroll = try #require(page.view.subviews.compactMap { $0 as? FocusPage }.first)
        let first = try #require(views(page).first).cards
        let start = first.contentOffset
        first.contentOffset.x += 800
        scroll.contentOffset.y = distance
        page.returnToTop()
        for _ in 0..<30 where scroll.contentOffset.y != 0 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(scroll.contentOffset.y == 0)
        #expect(first.contentOffset == start)
        window.isHidden = true
    }

    /// A watched mark arriving changes the one card, never the row's place.
    @Test func newContentsKeepTheRowWhereItIs() throws {
        let rows = [row("a"), row("b")]
        let (page, window) = page(rows)
        let view = try #require(views(page).first)
        view.cards.contentOffset.x += 500
        let place = view.cards.contentOffset
        var changed = rows
        changed[0].cards[3].isPlayed = true
        page.set(rows: changed, metrics: .tv(scale: 1, shellPaysLeading: false), style: style)
        #expect(views(page).first === view)
        #expect(view.row == changed[0])
        #expect(view.cards.contentOffset == place)
        window.isHidden = true
    }
}

/// Every kind of card with artwork hands it over, which is what lights the page up behind it.
@MainActor
struct RowCardLightTests {
    private let maker = RowCardMaker(dependencies: DependencyContainer(), userID: nil)

    private func discoveryRow(_ style: String) throws -> DiscoveryRow {
        try JSONDecoder().decode(DiscoveryRow.self, from: Data("""
        {"id":"r","title":"Row","style":"\(style)","total":50,
         "items":[{"key":"movie:1","type":"movie","title":"One","owned":false,"tmdbId":1,"status":"available",
                   "images":{"source":"tmdb","poster":"/a.jpg","backdrop":"/b.jpg"}}],
         "tiles":[]}
        """.utf8))
    }

    /// Shows and genre pages: their genre tiles, and the picture a show has before its poster is there.
    @Test func tilesAndShowsAreDrawnAsWhatTheyAre() throws {
        let row = try JSONDecoder().decode(DiscoveryRow.self, from: Data("""
        {"id":"genres","title":"Genres","style":"tiles","total":1,"items":[],
         "tiles":[{"genre":"Drama","title":"Drama","total":3}]}
        """.utf8))
        let shelf = DiscoveryShelf(id: "genres", row: row, items: [], serverID: "s")
        let tiles = maker.row(shelf, row, showAllID: "all").cards
        #expect(tiles.map(\.kind) == [.tile])
        #expect(tiles.first?.title == "Drama")

        let show = try JSONDecoder().decode(DiscoveryRow.self, from: Data("""
        {"id":"r","title":"Row","style":"poster","total":1,"tiles":[],
         "items":[{"key":"tv:1","type":"series","title":"One","owned":false,"tmdbId":1,"status":"available"}]}
        """.utf8))
        let shows = DiscoveryShelf(id: "r", row: show, items: show.items, serverID: "s")
        #expect(maker.row(shows, show, showAllID: "all").cards.map(\.symbol) == ["tv"])
    }

    @Test(arguments: ["poster", "ranked"])
    func titlesCarryTheirArtworkAndSeeAllHasNone(style: String) throws {
        let row = try discoveryRow(style)
        let shelf = DiscoveryShelf(id: "r", row: row, items: row.items, serverID: "s")
        let cards = maker.row(shelf, row, showAllID: "all").cards
        #expect(cards.map(\.id) == ["movie:1", "all"])
        #expect(cards[0].pictures.count == 1)
        #expect(cards[0].backdrop != nil)
        #expect(cards[0].mark != nil)
        #expect(!cards[0].hasMenu)
        #expect(cards[0].kind == (style == "ranked" ? .ranked(1) : .poster))
        #expect(cards[1].kind == .showAll)
        #expect(cards[1].pictures.isEmpty)
    }
}

/// Catalog's and Search's rows.
@MainActor
struct CatalogAndSearchRowsTests {
    private func media(_ id: Int, _ type: SeerrMediaType = .movie, status: SeerrMediaStatus? = nil) throws -> SeerrMedia {
        let info = status.map { #","mediaInfo":{"id":1,"status":\#($0.rawValue)}"# } ?? ""
        let json = #"{"id":\#(id),"mediaType":"\#(type.rawValue)","title":"Film \#(id)","releaseDate":"1999-03-31","posterPath":"/p.jpg"\#(info)}"#
        return try JSONDecoder().decode(SeerrMedia.self, from: Data(json.utf8))
    }

    @Test func aTitleSaysHowFarItsRequestIs() throws {
        let card = RowCardMaker.media(try media(1, status: .available), id: "movie-1", asked: RequestStore())
        #expect(card.status == .available && card.title == "Film 1" && card.subtitle == "1999" && card.symbol == "film")
        #expect(!card.hasMenu && card.pictures.count == 1)
        #expect(RowCardMaker.media(try media(2), id: "x", asked: RequestStore()).status == nil)
        #expect(RowCardMaker.media(try media(2, status: .unknown), id: "x", asked: RequestStore()).status == nil)
    }

    @Test func aStreamerWithoutANumberOfItsOwnShowsItsSeriesOnly() {
        for provider in CatalogProviders.networks {
            switch CatalogFilter.network(provider) {
            case .streamingService(let id, let name, _):
                #expect(id == provider.tmdbWatchProviderID && name == provider.name)
            case .tvNetwork(let id, _): #expect(id == provider.id && provider.tmdbWatchProviderID == nil)
            default: Issue.record("a network leads to a network")
            }
        }
    }

    @Test func aRowOnlyGrowsWhenWhatItHadStays() {
        let old = row("a", 20)
        #expect(old.onlyGrows(into: row("a", 40)) && old.onlyGrows(into: old))
        #expect(!old.onlyGrows(into: row("a", 19)) && !old.onlyGrows(into: row("b", 40)))
        var changed = row("a", 40)
        changed.cards[3].title = "Other"
        #expect(!old.onlyGrows(into: changed))
    }

    @Test func searchKeepsItsOrderAndLeavesOutWhatIsEmpty() throws {
        let dependencies = DependencyContainer()
        var results = SearchResults()
        results.outside = [.catalog(try media(7))]
        results.people = [SearchPerson(name: "Mira Holm", role: "Film 1", tmdbID: 5), SearchPerson(name: "Jo")]
        let rows = SearchRows(results: results, cards: RowCardMaker(dependencies: dependencies, userID: nil)).rows
        #expect(rows.map { SearchRows.group($0.id) } == [.people, .outside])
        #expect(rows[0].cards.map(\.kind) == ["Mira Holm", "Jo"].map { .person(initials: $0.profileInitials) })
        #expect(rows[1].heading == .quiet && rows[1].cards.map(\.id) == ["catalog-movie-7"])
        #expect(SearchRows.group("elsewhere") == nil)
    }

    @Test func anEmbeddedPageIsAsTallAsItsRows() throws {
        let metrics = CardRowsMetrics.embedded(scale: 1, shellPaysLeading: false)
        let person = RowCard(id: "p", kind: .person(initials: "A"), title: "A", subtitle: "B")
        let rows = [row("a"), CardRow(id: "people", title: "People", cards: [person])]
        let page = CardRowsController(
            stage: nil, actions: .init(auth: { ImageAuth(bases: []) }), manner: .init(isEmbedded: true))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        window.rootViewController = page
        window.isHidden = false
        page.set(header: AnyView(EmptyView()), status: nil)
        page.set(rows: rows, metrics: metrics, style: .init(posterWidth: 220, scale: 1, theme: .default))
        page.view.layoutIfNeeded()
        let views = page.view.subviews.flatMap(\.subviews).compactMap { $0 as? CardRowView }
        #expect(views.count == 2 && views.first?.frame.minY == 0)
        #expect(views.last?.frame.maxY == CardRowsController.height(of: rows, metrics: metrics))
    }
}
#endif
