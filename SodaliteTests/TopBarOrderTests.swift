import Testing
@testable import Sodalite

/// DESIGN.md, "Top bar": Home, Search, Library, Movies, Shows, Discover, and Settings last.
struct TopBarOrderTests {

    @Test("the approved bar")
    func approvedOrder() {
        #expect(TopBarOrder.arrange(apps: AppTab.baseTabs, browse: BrowseTab.allCases)
                == [.home, .search, .browse(.library), .browse(.movies), .browse(.shows), .catalog, .settings])
    }

    @Test("what only some servers have stays between Discover and Settings")
    func optionalTabs() {
        let apps = AppTab.probedTabs(hasLiveTV: true, hasMusic: true) + [.profiles]
        #expect(TopBarOrder.arrange(apps: apps, browse: BrowseTab.allCases).suffix(5)
                == [.catalog, .liveTV, .music, .settings, .profiles])
    }

    @Test("a hidden tab stays hidden, and no tab is lost or doubled")
    func keepsTheSet() {
        let apps = AppTab.probedTabs(hasLiveTV: true, hasMusic: false).filter { $0 != .search }
        let bar = TopBarOrder.arrange(apps: apps)
        #expect(Set(bar) == Set(apps.map(ShellTab.app)))
        #expect(bar.count == apps.count)
    }

    @Test("the viewer's own order moves Search but never the bar's own tabs")
    func customOrder() {
        let bar = TopBarOrder.arrange(apps: AppTab.baseTabs, browse: BrowseTab.allCases)
        #expect(TabOrder.arrange(bar, by: ["catalog", "search"])
                == [.home, .catalog, .browse(.library), .browse(.movies), .browse(.shows), .search, .settings])
    }

    @Test("Movies and Shows share the grids Home's Show All opens")
    func sharedGrids() {
        #expect(BrowseTab.movies.rowKey == HomeRowType.allMovies.rawValue)
        #expect(BrowseTab.shows.rowKey == HomeRowType.allSeries.rawValue)
    }
}
