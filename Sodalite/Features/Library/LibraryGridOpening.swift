import Foundation

/// What a full library grid opens on.
struct LibraryGridOpening: Hashable {
    let tab: BrowseTab
    var genre: String?
    /// Only for this visit. What the viewer picked themselves stays remembered.
    var sort: LibrarySort?
    /// A Library row's own narrowing. It is what was asked for, so nothing remembered takes its place and
    /// what becomes of it is not remembered either.
    var filters: LibraryFilterSelection?
    var watch = WatchStatusFilter.all
    /// What the bar's Studio menu offers.
    var studios: [String] = []

    var isRemembered: Bool { filters == nil }
}

/// The filters of each grid, for as long as the app is open. Per person, through the sort's scope.
@MainActor
final class LibraryFilterMemory {
    struct Key: Hashable {
        let grid: LibrarySortScope
        let genre: String?
    }

    static let shared = LibraryFilterMemory()

    private var selections: [Key: LibraryFilterSelection] = [:]

    subscript(key: Key) -> LibraryFilterSelection? {
        get { selections[key] }
        set { selections[key] = newValue }
    }
}
