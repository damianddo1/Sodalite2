import Foundation
import Testing
@testable import Sodalite

/// Home beside the discovery service's rows, and the top bar's own tabs: both arrangeable, both
/// exactly as before until someone arranges them.
@MainActor
struct HomeArrangementTests {

    private func config(_ type: HomeRowType, on: Bool = true, order: Int = 0) -> HomeRowConfig {
        HomeRowConfig(type: type, isEnabled: on, sortOrder: order)
    }

    @Test func untouchedKeepsOnlyContinueWatchingAndNextUpBesideTheService() {
        let layout = HomeDiscoveryLayout()
        #expect(layout.shows(config(.continueWatching)))
        #expect(layout.shows(config(.nextUp)))
        #expect(!layout.shows(config(.nextUp, on: false)))
        #expect(!layout.shows(config(.latestMovies)))
        #expect(layout.shows(shelf: "trending"))
        #expect(layout.arrange(["a", "b", "c"], key: { $0 }) == ["a", "b", "c"])
    }

    @Test func anAddedRowShowsOnlyWhileItIsOn() {
        let layout = HomeDiscoveryLayout(added: [HomeRowType.genres.rawValue])
        #expect(layout.shows(config(.genres)))
        #expect(!layout.shows(config(.genres, on: false)))
    }

    @Test func aNewServiceRowKeepsItsPlaceInAStoredOrder() {
        let layout = HomeDiscoveryLayout(order: ["service:b", "nextUp", "service:a"])
        #expect(layout.arrange(["nextUp", "service:a", "service:new", "service:b"], key: { $0 })
                == ["service:b", "nextUp", "service:new", "service:a"])
    }

    @Test func theLayoutIsStoredPerProfileAndLeavesNothingWhenReset() throws {
        let defaults = try #require(UserDefaults(suiteName: "HomeArrangementTests"))
        defer { defaults.removePersistentDomain(forName: "HomeArrangementTests") }
        let layout = HomeDiscoveryLayout(order: ["nextUp"], hidden: ["service:a"], added: ["genres"])
        layout.save(scope: "s:one", defaults: defaults)
        #expect(HomeDiscoveryLayout.load(scope: "s:one", defaults: defaults) == layout)
        #expect(HomeDiscoveryLayout.load(scope: "s:two", defaults: defaults) == HomeDiscoveryLayout())
        HomeDiscoveryLayout().save(scope: "s:one", defaults: defaults)
        #expect(defaults.data(forKey: "homeDiscoveryRows.s:one") == nil)
    }

    @Test func theBarsOwnTabsMoveAndHideAndSurviveTheSyncedRecord() throws {
        let defaults = try #require(UserDefaults(suiteName: "HomeArrangementTests.bar"))
        defer { defaults.removePersistentDomain(forName: "HomeArrangementTests.bar") }
        let store = AppearancePreferences(store: defaults)
        #expect(store.hiddenBarTabs.isEmpty)
        store.applySyncedHiddenTabs(["catalog", "podcasts"])
        store.setHiddenBarTabs(["browse:movies", "discover", "home"])
        #expect(store.hiddenBarTabs == ["browse:movies", "discover"])
        #expect(store.isShellTabHidden(ShellTab.browse(.movies)))
        #expect(!store.isShellTabHidden(ShellTab.browse(.shows)))
        #expect(store.syncedHiddenTabs == ["browse:movies", "catalog", "discover", "podcasts"])
        #expect(AppearancePreferences(store: defaults).hiddenBarTabs == ["browse:movies", "discover"])
        store.setHiddenBarTabs([])
        #expect(store.syncedHiddenTabs == ["catalog", "podcasts"])

        let bar = TopBarOrder.arrange(apps: [.home, .search, .settings], browse: BrowseTab.allCases, hasDiscover: true)
        #expect(TabOrder.arrange(bar, by: ["discover", "browse:library"]).map { TabOrder.key(for: $0) }
                == [nil, "search", "discover", "browse:movies", "browse:shows", "browse:library", nil])
    }

    @Test func theFocusStaysWhereTheSwitchedRowWas() {
        #expect(ArrangedFocus.neighbor(of: "b", in: ["a", "b", "c"]) == "c")
        #expect(ArrangedFocus.neighbor(of: "c", in: ["a", "b", "c"]) == "b")
        #expect(ArrangedFocus.neighbor(of: "a", in: ["a"]) == nil)
    }

    /// Back to how it came, and nothing beside the arrangement goes with it.
    @Test func resetTakesOnlyTheArrangement() throws {
        let scope = "reset-test:\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: scope))
        defer {
            defaults.removePersistentDomain(forName: scope)
            for key in ["homeRowConfigs", "homeMergeCWNextUp", "homeRewatchNextUp"] {
                UserDefaults.standard.removeObject(forKey: "\(key).\(scope)")
            }
        }
        var rows = HomeRowConfig.defaultConfig()
        rows[0].isEnabled = false
        HomeRowConfig.saveToStorage(rows, scope: scope)
        HomeRowConfig.setMergeContinueWatchingNextUp(true, scope: scope)
        HomeRowConfig.setEnableRewatchingNextUp(true, scope: scope)
        HomeDiscoveryLayout(hidden: ["service:a"]).save(scope: scope)
        HomeArrangementReset.home(scope: scope)
        #expect(HomeRowConfig.loadFromStorage(scope: scope) == HomeRowConfig.defaultConfig())
        #expect(!HomeRowConfig.mergeContinueWatchingNextUp(scope: scope))
        #expect(HomeRowConfig.enableRewatchingNextUp(scope: scope))
        #expect(HomeDiscoveryLayout.load(scope: scope) == HomeDiscoveryLayout())

        let appearance = AppearancePreferences(store: defaults)
        appearance.navigationStyle = .sidebar
        appearance.setTabOrder(["search"])
        appearance.setHiddenTabs([.catalog])
        appearance.setHiddenBarTabs(["discover"])
        HomeArrangementReset.tabs(appearance)
        #expect(appearance.tabOrder.isEmpty && appearance.syncedHiddenTabs.isEmpty)
        #expect(appearance.navigationStyle == .sidebar)
    }
}
