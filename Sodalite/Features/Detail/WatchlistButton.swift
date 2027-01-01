import SwiftUI

/// Puts the title on the viewer's watchlist or takes it off. Nothing where the discovery service has none.
struct WatchlistButton: View {
    enum Style {
        /// One of the icons in a title page's bar.
        case bar
        /// Standing by itself, beside the button that asks for a title.
        case circle
    }

    let title: WatchlistTitle?
    var style = Style.bar
    let focus: FocusState<DetailAction?>.Binding

    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies

    var body: some View {
        let watchlist = dependencies.watchlist, identity = appState.cacheIdentity
        if let title, watchlist.isOffered(for: identity) {
            let isOn = watchlist.contains(title, for: identity)
            let words: LocalizedStringKey = isOn ? "watchlist.remove" : "watchlist.add"
            let symbol = isOn ? "bookmark.fill" : "bookmark"
            switch style {
            case .bar:
                GlassActionButton(title: words, systemImage: symbol) { watchlist.toggle(title, for: identity) }
                    .focused(focus, equals: .watchlist)
            case .circle:
                #if os(tvOS)
                Button { watchlist.toggle(title, for: identity) } label: { Image(systemName: symbol) }
                    .buttonStyle(HomeHeroButtonStyle(isCircle: true))
                    .focused(focus, equals: .watchlist)
                    .accessibilityLabel(Text(words))
                #endif
            }
        }
    }
}

#if !os(macOS)
extension WatchlistStore {
    /// The line for a hold menu, or nil where there is no watchlist or the title cannot be on one.
    static func menuItem(for title: WatchlistTitle?, _ dependencies: DependencyContainer) -> GlassMenu.Item? {
        let watchlist = dependencies.watchlist, identity = dependencies.appState?.cacheIdentity
        guard let title, watchlist.isOffered(for: identity) else { return nil }
        let isOn = watchlist.contains(title, for: identity)
        return GlassMenu.Item(isOn ? "watchlist.remove" : "watchlist.add", isOn ? "bookmark.slash" : "bookmark") {
            watchlist.set(!isOn, title, for: identity)
        }
    }

    static func menuItem(for item: JellyfinItem, _ dependencies: DependencyContainer) -> GlassMenu.Item? {
        let serverID = dependencies.appState?.cacheIdentity?.serverID
        return menuItem(for: serverID.flatMap { WatchlistTitle(item, serverID: $0) }, dependencies)
    }
}
#endif
