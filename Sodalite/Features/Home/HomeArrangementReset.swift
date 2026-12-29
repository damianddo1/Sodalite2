import Foundation

/// Back to how Home and the tabs come: which rows and tabs there are and in what order, and nothing
/// that was chosen for another reason (the banner, the bar's style, pinned libraries, hidden shows).
@MainActor
enum HomeArrangementReset {
    static func home(scope: String) {
        HomeRowConfig.saveToStorage(
            HomeRowConfig.resetToDefault(current: HomeRowConfig.loadFromStorage(scope: scope)), scope: scope
        )
        HomeRowConfig.setMergeContinueWatchingNextUp(false, scope: scope)
        LibraryLayout.reset(scope: scope)
        HomeDiscoveryLayout().save(scope: scope)
    }

    static func tabs(_ appearance: AppearancePreferences) {
        appearance.setTabOrder([])
        appearance.setHiddenBarTabs([])
        appearance.setHiddenTabs([])
    }
}
