#if os(tvOS)
import SwiftUI
import Testing
@testable import Sodalite

private func item(_ json: String) throws -> JellyfinItem {
    try JSONDecoder().decode(JellyfinItem.self, from: Data(json.utf8))
}

private let started = """
    {"Id":"e1","Name":"Started","Type":"Episode","SeriesId":"s","SeriesName":"Harbor","ParentIndexNumber":2,
     "IndexNumber":4,"RunTimeTicks":36000000000,"ImageTags":{"Primary":"t"},
     "UserData":{"Played":false,"PlaybackPositionTicks":18000000000,"PlayedPercentage":50}}
    """
private let film = #"{"Id":"m1","Name":"Film","Type":"Movie","ProductionYear":1999,"ImageTags":{"Primary":"t"}}"#

/// What Home's cards show.
@MainActor
struct HomeCardMakerTests {
    private let maker: HomeCardMaker
    private let vm: HomeViewModel

    init() {
        let dependencies = DependencyContainer()
        vm = HomeViewModel(
            libraryService: HomeSourceRowTests.RecordingLibrary(),
            imageService: JellyfinImageService(baseURLProvider: { URL(string: "http://a.lan") }),
            userID: "u", serverID: "home-\(UUID().uuidString)")
        maker = HomeCardMaker(
            cards: RowCardMaker(dependencies: dependencies, userID: nil),
            rules: HomeRowRules(vm: vm, dependencies: dependencies, appState: AppState()),
            locale: Locale(identifier: "en"), showAllID: "all")
    }

    @Test func anEpisodeToContinueCarriesItsShowItsNumberAndTheTimeLeft() throws {
        let row = HomeRowData(type: .continueWatching, items: [try item(started), try item(film)])
        let cards = maker.row(row, id: row.id, hasMore: false).cards
        #expect(cards.map(\.kind) == [.wide, .wide])
        #expect(cards[0].title == "Harbor")
        #expect(cards[0].subtitle.contains("Started"))
        #expect(cards[0].progress?.fraction == 0.5)
        #expect(cards[0].progress?.remaining != nil)
        #expect(cards.allSatisfy { $0.hasMenu && $0.item != nil && !$0.pictures.isEmpty })
        #expect(cards[1].title == "Film")
        #expect(cards[1].subtitle == "1999")
        #expect(Set(cards.map(\.size)) == [maker.rules.continueWatchingSize(.continueWatching)?.cardSize])
    }

    /// "Larger cards" leaves the rows with a size setting of their own alone, marks included.
    @Test func onlyRowsWithoutTheirOwnSizeGrowWithTheOthers() throws {
        let style = CardPictures.Style(posterWidth: 220, scale: 1.25, theme: .default)
        func scale(_ type: HomeRowType) throws -> CGFloat? {
            let row = HomeRowData(type: type, items: [try item(started)])
            return maker.row(row, id: row.id, hasMore: false).cards.first.map { style.fitting($0).scale }
        }
        #expect(try scale(.continueWatching) == 1)
        #expect(try scale(.nextUp) == 1)
        #expect(try scale(.favoriteEpisodes) == 1.25)
    }

    @Test func showAllIsAsLargeAsItsRow() throws {
        let row = HomeRowData(type: .favoriteEpisodes, items: [try item(started)])
        let cards = maker.row(row, id: row.id, hasMore: true).cards
        #expect(cards.map(\.kind) == [.wide, .showAll])
        #expect(cards[1].size == cards[0].size)
    }

    /// Nothing on an announced episode can be played or marked, and its name stays hidden.
    @Test func anAnnouncedEpisodeShowsItsNumberAndNoMenu() throws {
        let day = Date().addingTimeInterval(3 * 86400).formatted(.iso8601)
        let soon = try item("""
            {"Id":"e2","Name":"The Ending","Type":"Episode","SeriesId":"s","SeriesName":"Harbor",
             "ParentIndexNumber":3,"IndexNumber":1,"PremiereDate":"\(day)"}
            """)
        let card = try #require(maker.row(HomeRowData(type: .upcoming, items: [soon]), id: "up", hasMore: false).cards.first)
        #expect(card.title == "Harbor")
        #expect(!card.subtitle.contains("Ending"))
        #expect(card.airs != nil)
        #expect(!card.hasMenu)
        #expect(HomeRowRules.opened(byUpcoming: soon)?.id == "s")
    }

    @Test func tilesAreDrawnAsWhatTheyAre() throws {
        let library = JellyfinLibrary(id: "l", name: "Films", collectionType: "movies", imageTags: nil)
        let libraries = try #require(maker.row(.libraries([library])))
        #expect(libraries.cards.map(\.symbol) == ["film"])
        #expect(libraries.cards.first?.kind.isTile == true)
        let tags = HomeTagRowData(type: .genres, tags: [TagCardData(id: "d", name: "Drama", backdropURL: nil)])
        #expect(maker.row(.tags(tags))?.cards.map(\.kind) == [.tile])

        let all = try #require(maker.row(.discoverProviders)).cards
        let first = try #require(CatalogProviders.networks.first)
        vm.providerItemCounts = [first.id: 0]
        #expect(maker.row(.discoverProviders)?.cards.count == all.count - 1)
    }

    /// A row is found again by its section when a card in it is pressed.
    @Test func everyRowKeepsItsSectionsName() throws {
        let sections: [HomeSection] = [
            .tags(HomeTagRowData(type: .genres, tags: [])), .discoverProviders, .libraries([]),
            .trakt(TraktHomeRowData(type: .traktLists, id: "list-1", listName: "Mine", entries: [])),
        ]
        #expect(sections.map { maker.row($0)?.id } == sections.map(\.id))
    }
}

@MainActor
struct RowCardMenuTests {
    private func groups(_ json: String, _ ways: RowCardMenu.Ways) throws -> [[String]] {
        RowCardMenu.menu(for: try item(json), DependencyContainer(), ways: ways).groups.map { $0.map(\.title) }
    }

    @Test func anEpisodeToContinueOffersAllThatHomeCan() throws {
        let ways = RowCardMenu.Ways(open: { _ in }, play: { _, _ in }, hideShow: { _ in }, removeHistory: { _ in })
        #expect(try groups(started, ways) == [
            [
                String(localized: "detail.episode.showDetails"), String(localized: "contextMenu.goToShow"),
                String(localized: "detail.resume"), String(localized: "contextMenu.playFromBeginning"),
            ],
            [
                String(localized: "contextMenu.markWatched"), String(localized: "contextMenu.favorite"),
                String(localized: "contextMenu.removeFromContinueWatching"), String(localized: "contextMenu.hideShow"),
            ],
            [String(localized: "contextMenu.removeShowHistory")],
        ])
        let menu = RowCardMenu.menu(for: try item(started), DependencyContainer(), ways: ways)
        #expect(menu.items.filter(\.isDestructive).map(\.title) == [String(localized: "contextMenu.removeShowHistory")])
    }

    @Test func aPageThatCannotPlayLeavesThatOut() throws {
        #expect(try groups(film, .init(open: { _ in })) == [
            [String(localized: "detail.episode.showDetails")],
            [String(localized: "contextMenu.markWatched"), String(localized: "contextMenu.favorite")],
        ])
    }

    /// Beside its card, on whichever side has room, and all of it on the screen.
    @Test func theMenuStandsBesideTheCard() {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080), size = CGSize(width: 480, height: 700)
        func frame(_ card: CGRect) -> CGRect { GlassMenuLayout.frame(size, at: .beside(card), on: screen) }
        let left = CGRect(x: 80, y: 300, width: 220, height: 330)
        #expect(frame(left).minX > left.maxX)
        let right = CGRect(x: 1500, y: 700, width: 220, height: 330)
        #expect(frame(right).maxX < right.minX)
        for card in [left, right, CGRect(x: 60, y: -40, width: 1800, height: 200), CGRect(x: 1800, y: 1000, width: 220, height: 330)] {
            #expect(screen.contains(frame(card)))
        }
    }
}

@MainActor
struct HomeRowsControllerTests {
    /// Both the focus engine and the page scroll when the focus goes up into the banner.
    @Test func thePageNeverGoesPastItsTop() throws {
        let page = CardRowsController(stage: ArtworkStage(), actions: .init(auth: { ImageAuth(bases: []) }))
        page.insets = UIEdgeInsets(top: 157, left: 80, bottom: 60, right: 80)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        defer { window.isHidden = true }
        window.rootViewController = page
        window.isHidden = false
        page.set(header: AnyView(Color.clear.frame(height: 640)), status: nil)
        let cards = (0..<9).map { RowCard(id: "\($0)", kind: .wide, size: CGSize(width: 460, height: 259)) }
        page.set(
            rows: [CardRow(id: "a", title: "A", cards: cards)], metrics: .home(scale: 1, shellPaysLeading: false),
            style: CardPictures.Style(posterWidth: 220, scale: 1, theme: .default))
        page.view.layoutIfNeeded()
        let scroll = try #require(page.view.subviews.compactMap { $0 as? FocusPage }.first)
        let row = try #require(scroll.subviews.first?.subviews.compactMap { $0 as? CardRowView }.first)
        #expect(row.frame.minY == CGFloat(728))
        // Its words are on the picture, so nothing is kept free under it.
        #expect(row.cards.frame.height == CGFloat(315))
        scroll.contentOffset.y = -250
        #expect(scroll.contentOffset.y == 0)
    }
}
#endif
