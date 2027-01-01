import SwiftUI

/// A place in the navigation shell: one of the app's own tabs, or a library the viewer pinned as a
/// tab of its own (tvOS and iPad). `AppTab` stays the closed set the settings, the sync payloads and the
/// optional-tab probes reason about; only the shell and its selection know about libraries.
enum ShellTab: Hashable, Sendable {
    case app(AppTab)
    case library(PinnedLibraryTab)
    /// Everything the server has, in one grid: the Apple TV top bar's Library, Movies and Shows.
    case browse(BrowseTab)
    /// The discovery service's own page (Apple TV).
    case discover

    // So the shells and their policies keep writing `.home` and `.settings`.
    static let home = ShellTab.app(.home)
    static let liveTV = ShellTab.app(.liveTV)
    static let music = ShellTab.app(.music)
    static let catalog = ShellTab.app(.catalog)
    static let search = ShellTab.app(.search)
    static let downloads = ShellTab.app(.downloads)
    static let settings = ShellTab.app(.settings)
    static let profiles = ShellTab.app(.profiles)

    /// The iPhone bar has no room for pins, and the Mac's sidebar is not the bar they were asked for.
    @MainActor
    static var supportsLibraryTabs: Bool {
        #if os(tvOS)
        true
        #elseif os(iOS)
        UIDevice.current.userInterfaceIdiom == .pad
        #else
        false
        #endif
    }

    var appTab: AppTab? {
        if case .app(let tab) = self { tab } else { nil }
    }

    var systemImage: String {
        switch self {
        case .app(let tab): tab.systemImage
        case .library(let library): library.systemImage
        case .browse(let browse): browse.systemImage
        case .discover: "sparkles"
        }
    }

    var title: Text {
        switch self {
        case .app(let tab): Text(tab.labelKey)
        case .library(let library): Text(verbatim: library.name)
        case .browse(let browse): Text(verbatim: browse.title)
        case .discover: Text("catalog.tab.discover")
        }
    }

    /// The Apple TV bar calls the Seerr catalog "Discover" while that is the only page of the kind.
    /// Beside the discovery service's page it goes by the name it has everywhere else.
    func title(besideDiscover: Bool) -> Text {
        besideDiscover && self == .catalog ? Text("tab.catalog") : title
    }
}

/// The Apple TV top bar's own browse tabs. Not `AppTab`s: that set is what every platform offers
/// and what the settings and the profile sync store, and these are one bar's way into the grid the
/// app already had.
enum BrowseTab: String, Hashable, Sendable, CaseIterable {
    case library
    case movies
    case shows

    /// Movies and Shows already had their word in every language.
    var title: String {
        switch self {
        case .library: String(localized: "tab.library")
        case .movies: String(localized: "detail.collection.filter.movies")
        case .shows: String(localized: "detail.collection.filter.shows")
        }
    }

    /// What the iPhone calls its full grid.
    var allTitle: String {
        switch self {
        case .library: title
        case .movies: String(localized: "browse.all.movies")
        case .shows: String(localized: "browse.all.shows")
        }
    }

    /// The line under Show All.
    var showAllDetail: LocalizedStringKey {
        switch self {
        case .library: "browse.showAll.library"
        case .movies: "browse.showAll.movies"
        case .shows: "browse.showAll.shows"
        }
    }

    var systemImage: String {
        switch self {
        case .library: "books.vertical"
        case .movies: "film"
        case .shows: "play.tv"
        }
    }

    var itemTypes: [ItemType] {
        switch self {
        case .library: [.movie, .series]
        case .movies: [.movie]
        case .shows: [.series]
        }
    }

    /// The tab that shows exactly these types, or nil for a grid of something else.
    init?(itemTypes: [ItemType]) {
        guard let tab = Self.allCases.first(where: { Set($0.itemTypes) == Set(itemTypes) }) else { return nil }
        self = tab
    }

    /// Movies and Shows ask exactly what Home's "All Movies" and "All Series" grids ask, so they
    /// share those grids' cache slot and remembered sort.
    var rowKey: String {
        switch self {
        case .library: "allTitles"
        case .movies: HomeRowType.allMovies.rawValue
        case .shows: HomeRowType.allSeries.rawValue
        }
    }
}

/// The order of the Apple TV top bar (DESIGN.md): Home, Search, Library, Movies, Shows, the
/// viewer's pinned libraries, Discover, then what only some servers have, and Settings last. One
/// place, because the bar and the settings list that reorders it have to start from the same order.
enum TopBarOrder {
    static func arrange(
        apps: [AppTab], browse: [BrowseTab] = [], pins: [ShellTab] = [], hasDiscover: Bool = false
    ) -> [ShellTab] {
        let leading: [AppTab] = [.home, .search]
        let trailing: [AppTab] = [.catalog, .liveTV, .music, .downloads, .settings, .profiles]
        return leading.filter(apps.contains).map(ShellTab.app)
            + browse.map(ShellTab.browse)
            + pins
            + (hasDiscover ? [.discover] : [])
            + trailing.filter(apps.contains).map(ShellTab.app)
    }
}

/// A library pinned as a tab. Name and type are kept with the pin, so the bar is complete on the
/// first frame instead of waiting for the library list; the settings screen refreshes them.
struct PinnedLibraryTab: Codable, Hashable, Sendable {
    let serverID: String?
    let libraryID: String
    var name: String
    var collectionType: String?

    init(library: JellyfinLibrary) {
        serverID = library.serverID
        libraryID = library.id
        name = library.name
        collectionType = library.collectionType
    }

    /// The same identity `JellyfinLibrary.originKey` gives the library.
    var originKey: String { "\(serverID ?? "")|\(libraryID)" }

    var library: JellyfinLibrary {
        JellyfinLibrary(id: libraryID, name: name, collectionType: collectionType, imageTags: nil, serverID: serverID)
    }

    var systemImage: String {
        switch library.libraryType {
        case .movies: "film"
        case .tvshows: "play.tv"
        case .homevideos: "video"
        case .boxsets: "square.stack"
        case .playlists: "list.bullet"
        default: "square.grid.2x2"
        }
    }
}

extension EnvironmentValues {
    /// The bar also shows the discovery service's page (see `ShellTab.title(besideDiscover:)`).
    @Entry var barHasDiscover = false
}
