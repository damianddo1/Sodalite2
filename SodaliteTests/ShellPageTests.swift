import Testing
@testable import Sodalite

/// A tab switch has to cost only the two pages it concerns, and a first visit no more than a second.
@MainActor
struct ShellPageTests {

    private let tabs: [ShellTab] = [
        .home, .search, .browse(.library), .browse(.movies), .browse(.shows), .discover, .app(.catalog), .settings,
    ]

    @Test("one page is shown, and showing another takes the first away")
    func showsOne() {
        let pages = ShellPages()
        pages.show(.home)
        #expect(pages[.home].isShown)
        pages.show(.browse(.movies))
        #expect(pages[.browse(.movies)].isShown)
        #expect(!pages[.home].isShown)
    }

    @Test("a request to one page is not heard by another")
    func requestsStayApart() {
        let pages = ShellPages()
        let movies = pages[.browse(.movies)], shows = pages[.browse(.shows)]
        pages.requestTop(.browse(.shows))
        pages.requestFocus(.browse(.shows))
        #expect(shows.toTopRequests == 1 && shows.focusRequests == 1)
        #expect(movies.toTopRequests == 0 && movies.focusRequests == 0)
        #expect(pages[.browse(.shows)] === shows)
    }

    @Test("a page is whole once the viewer goes into it, not while the bar passes over it")
    func readiness() {
        #expect(ShellPageReadiness(isShown: false, isEntered: true) == .behind)
        #expect(ShellPageReadiness(isShown: true, isEntered: false) == .passing)
        #expect(ShellPageReadiness(isShown: true, isEntered: true) == .entered)
    }

    @Test("the main pages are built ahead, in the bar's order, and nothing else is")
    func preparation() {
        var built: Set<ShellTab> = [.home], order: [ShellTab] = []
        while let next = ShellPagePreparation.next(tabs: tabs, built: built) {
            order.append(next)
            built.insert(next)
        }
        #expect(order == [.search, .browse(.library), .browse(.movies), .browse(.shows), .discover, .app(.catalog), .settings])
    }
}
