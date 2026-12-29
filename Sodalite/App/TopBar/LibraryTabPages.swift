#if os(tvOS) || os(iOS)
import SwiftUI

// Views of their own rather than functions of `TabRootView`: that one is redrawn by every step along
// the top bar, and a grid made there read its saved list back off the disk each time. These are only
// redrawn when their tab, or the profile behind it, changes.

#if os(tvOS)
/// Library, Movies and Shows: the grid behind Home's "Show All" cards, as a tab of its own, over
/// every combined server the way that grid is.
struct BrowseTabPage: View {
    let tab: BrowseTab

    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies

    var body: some View {
        let userID = appState.activeUser?.id ?? ""
        let sources = dependencies.homeSources(activeUserID: userID)
        return ThemeNavigationStack {
            FilteredGridView(
                title: tab.title,
                query: ItemQuery(
                    includeItemTypes: tab.itemTypes,
                    sortBy: "SortName",
                    sortOrder: "Ascending",
                    limit: 50,
                    fields: JellyfinEndpoint.homeRowFields
                ),
                cacheScope: HomeViewModel.feedIdentity(sources: sources, active: appState.cacheIdentity).map {
                    FilterCacheScope(key: FilterCacheKey.Home.row(tab.rowKey), identity: $0)
                },
                sortScope: appState.profileKey.map { LibrarySortScope.homeRow(tab.rowKey, scope: $0.storageScope) },
                sources: sources.count > 1 ? sources : nil,
                isTabRoot: true,
                showsWatchFilter: false
            )
        }
    }
}
#endif

/// The grid a My Media tile opens, as the root of its own tab.
struct PinnedLibraryTabPage: View {
    let pin: PinnedLibraryTab

    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies

    var body: some View {
        let library = pin.library
        let session = dependencies.sessionRegistry.session(forServerID: pin.serverID)
        let grouping = HomeRowConfig.collectionGrouping(scope: appState.profileKey?.storageScope ?? "")
        let identity = session.isActive
            ? appState.cacheIdentity ?? CacheIdentity(serverID: "", userID: "")
            : CacheIdentity(serverID: session.server?.id ?? "", userID: session.userID)
        return ThemeNavigationStack {
            FilteredGridView(
                title: pin.name,
                query: MyMediaLibraries.gridQuery(for: library, grouping: grouping),
                cacheScope: FilterCacheScope(
                    key: FilterCacheKey.Home.library(id: pin.libraryID, grouping: grouping),
                    identity: identity
                ),
                sortScope: appState.profileKey.map {
                    LibrarySortScope.library(id: pin.libraryID, scope: $0.storageScope)
                },
                hidesAudioPlaylists: MyMediaLibraries.hidesAudioPlaylists(library.libraryType),
                isTabRoot: true
            )
        }
        .environment(\.serverSession, session.isActive ? nil : session)
    }
}
#endif
