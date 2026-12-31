import SwiftUI

/// A page the iPhone's bar has no tab for. Settings leads to it.
enum PhonePlace: String, Identifiable {
    case liveTV, music, downloads, catalog

    var id: Self { self }
    var tab: AppTab {
        switch self {
        case .liveTV: .liveTV
        case .music: .music
        case .downloads: .downloads
        case .catalog: .catalog
        }
    }

    init?(_ tab: AppTab) {
        switch tab {
        case .liveTV: self = .liveTV
        case .music: self = .music
        case .downloads: self = .downloads
        case .catalog: self = .catalog
        default: return nil
        }
    }
}

/// The ways in that Settings shows on the iPhone, and what a tap on one does.
struct PhonePlaces {
    let places: [PhonePlace]
    let open: (PhonePlace) -> Void
}

extension EnvironmentValues {
    @Entry var phonePlaces: PhonePlaces?
}

enum PhoneShell {
    /// Discover is the discovery service's page, or the catalog where there is no such service. A viewer
    /// the catalog is hidden from gets neither.
    static func tabs(hidesCatalog: Bool) -> [ShellTab] {
        [.home] + (hidesCatalog ? [] : [.discover]) + [.browse(.library), .search]
    }

    static func places(available: [AppTab], hasDownloads: Bool, hasDiscover: Bool, isHidden: (AppTab) -> Bool) -> [PhonePlace] {
        var places: [PhonePlace] = []
        if available.contains(.liveTV) { places.append(.liveTV) }
        if available.contains(.music) { places.append(.music) }
        // Otherwise it is the Discover tab itself.
        if hasDiscover { places.append(.catalog) }
        if hasDownloads { places.append(.downloads) }
        return places.filter { !isHidden($0.tab) }
    }
}

#if os(iOS)
/// The profile's picture in the upper right corner, under the clock where a folding phone keeps that at
/// the side. It opens Settings.
struct PhoneAvatarButton: View {
    let name: String
    let url: URL?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ProfileAvatar(
                name: name, url: url, diameter: 34, font: AppType.font(size: 13, weight: 700),
                fill: AnyShapeStyle(LinearGradient(
                    colors: [Color.Theme.nexusAmber, RGBColor(hex: NexusPalette.ember).color],
                    startPoint: .topLeading, endPoint: .bottomTrailing)),
                textStyle: AnyShapeStyle(Color.Theme.nexusInk))
                .frame(width: PhoneMetrics.touch, height: PhoneMetrics.touch)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("tab.settings"))
    }

    /// Where its touch area starts, from the top and the right of the screen.
    static func place(on screen: CGSize, insets: EdgeInsets) -> CGSize {
        switch PhoneMetrics.shape(of: screen) {
        case .tall: return CGSize(width: 16, height: max(insets.top - 4, 20))
        case .openTall: return CGSize(width: 22, height: max(insets.top, 46))
        case .short, .openWide:
            // In the column of the clock and the signal, below both.
            // A phone on its side keeps both edges clear instead.
            let isAside = insets.trailing > 60 && insets.leading < 20
            guard isAside else { return CGSize(width: insets.trailing + 12, height: max(insets.top, 8)) }
            return CGSize(width: 26, height: PhoneMetrics.shape(of: screen) == .short ? 158 : 106)
        }
    }
}

/// Everything the server has, until the Library page for the iPhone is made.
struct PhoneLibraryPage: View {
    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies

    var body: some View {
        let sources = dependencies.homeSources(activeUserID: appState.activeUser?.id ?? "")
        let tab = BrowseTab.library
        ThemeNavigationStack {
            FilteredGridView(
                title: tab.title,
                query: ItemQuery(
                    includeItemTypes: tab.itemTypes, sortBy: "SortName", sortOrder: "Ascending", limit: 50,
                    fields: JellyfinEndpoint.homeRowFields),
                cacheScope: HomeViewModel.feedIdentity(sources: sources, active: appState.cacheIdentity).map {
                    FilterCacheScope(key: FilterCacheKey.Home.row(tab.rowKey), identity: $0)
                },
                sortScope: appState.profileKey.map { LibrarySortScope.homeRow(tab.rowKey, scope: $0.storageScope) },
                sources: sources.count > 1 ? sources : nil,
                isTabRoot: true)
        }
    }
}
#endif
