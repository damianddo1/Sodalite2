#if os(tvOS) || os(iOS)
import SwiftUI

// Views of their own rather than functions of `TabRootView`: that one is redrawn by every step along
// the top bar, and a grid made there read its saved list back off the disk each time. These are only
// redrawn when their tab, or the profile behind it, changes.

#if os(tvOS)
/// Library is the grid itself. Movies and Shows open on their rows, with the grid behind Show All.
struct BrowseTabPage: View {
    let tab: BrowseTab

    var body: some View {
        ThemeNavigationStack {
            switch tab {
            case .library: LibraryGridPage(ref: LibraryGridRef(tab: .library), isTabRoot: true)
            case .movies: BrowsePage(kind: .movies)
            case .shows: BrowsePage(kind: .shows)
            }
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
