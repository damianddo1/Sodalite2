import SwiftUI

/// What Home's rows show and are called, whoever draws them.
@MainActor
struct HomeRowRules {
    let vm: HomeViewModel
    let dependencies: DependencyContainer
    let appState: AppState

    /// The size chosen for Continue Watching and Next Up on Apple TV; nil for every other row.
    func continueWatchingSize(_ type: HomeRowType) -> AppearancePreferences.ContinueWatchingSize? {
        #if os(tvOS)
        type == .continueWatching || type == .nextUp ? dependencies.appearancePreferences.continueWatchingSize : nil
        #else
        nil
        #endif
    }

    func image(_ type: HomeRowType) -> AppearancePreferences.ContinueWatchingImage {
        type.usesBackdrop ? dependencies.appearancePreferences.continueWatchingImage : .still
    }

    func picture(of item: JellyfinItem, in type: HomeRowType) -> URL? {
        vm.imageURL(
            for: item, rowType: type, cwImage: image(type), spoilerSafe: needsSpoilerSafeArtwork(item, in: type),
            width: pixels(type))
    }

    /// Tried where the show has no Thumb.
    func fallback(of item: JellyfinItem, in type: HomeRowType) -> URL? {
        guard image(type) == .thumb else { return nil }
        return vm.fallbackImageURL(
            for: item, cwImage: .thumb, spoilerSafe: needsSpoilerSafeArtwork(item, in: type), width: pixels(type))
    }

    private func pixels(_ type: HomeRowType) -> Int { continueWatchingSize(type)?.imageWidth ?? ImageWidth.wideCard }

    /// Sodalite#66. True for an item the veil would blur while the row is showing show-level art
    /// (Continue Watching on Backdrop or Thumb). Its chain then stays off the episode's own still,
    /// and the card shows the show art unblurred: a backdrop is marketing art, not a plot point.
    private func needsSpoilerSafeArtwork(_ item: JellyfinItem, in type: HomeRowType) -> Bool {
        guard image(type) != .still else { return false }
        return SpoilerReveal.isHidden(item, dependencies: dependencies, appState: appState, surface: .artwork)
    }

    /// The heading of a row that does not go by its type's title: the viewer's own, or a library's.
    func heading(of row: HomeRowData) -> String? {
        if let custom = vm.customTitle(forRow: row.id) { return custom }
        guard row.type == .libraryLatest else { return nil }
        let library = [row.libraryName ?? "", vm.serverLabel(forRow: row)].compactMap { $0 }.joined(separator: " · ")
        return row.isCollectionShelf
            ? library
            : String(format: String(localized: "home.libraryLatest.format", defaultValue: "Latest in %@"), library)
    }

    /// What a card of the Upcoming row opens: the episode has no page of its own yet, so its show.
    static func opened(byUpcoming item: JellyfinItem) -> JellyfinItem? { item.type == .movie ? item : item.show }

    /// Without those the library has nothing from. Until that has been counted, all of them.
    var providers: [CatalogProvider] {
        CatalogProviders.networks.filter { vm.providerItemCounts[$0.id].map { $0 > 0 } ?? true }
    }
}

extension JellyfinItem {
    /// An episode's show, as far as opening its page needs it.
    var show: JellyfinItem? {
        guard let seriesId else { return nil }
        var show = JellyfinItem(seriesStub: seriesId, name: seriesName ?? "")
        show.serverID = serverID
        return show
    }
}
