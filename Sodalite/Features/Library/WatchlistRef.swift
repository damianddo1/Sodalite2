import Foundation

/// The whole watchlist, as a page to open.
struct WatchlistRef: Identifiable, Hashable {
    let id = 0

    /// What is left of it once a type is chosen.
    static func entries(_ all: [DiscoveryEntry], of type: BrowseTab) -> [DiscoveryEntry] {
        switch type {
        case .library: all
        case .movies: all.filter { $0.item.type == .movie }
        case .shows: all.filter { $0.item.type == .series }
        }
    }
}
