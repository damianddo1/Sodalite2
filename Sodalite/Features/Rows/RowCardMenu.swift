#if !os(macOS)
import UIKit

/// The hold menu of a movie, a show or an episode on Apple TV and iPhone, wherever its card stands.
@MainActor
enum RowCardMenu {
    /// What the page behind the card can do. Nil leaves the entry out.
    struct Ways {
        /// Opens the card, or for Go to Show its series.
        var open: (JellyfinItem) -> Void
        var play: ((JellyfinItem, _ fromBeginning: Bool) -> Void)?
        var hideShow: ((JellyfinItem) -> Void)?
        var removeHistory: ((JellyfinItem) -> Void)?
        /// A page that keeps its own word on what is watched and what is a favorite saves through it.
        var setPlayed: ((JellyfinItem, Bool) -> Void)?
        var setFavorite: ((JellyfinItem, Bool) -> Void)?
    }

    static func menu(for item: JellyfinItem, _ dependencies: DependencyContainer, ways: Ways) -> GlassMenu {
        let marks = item.userData, isPlayed = marks?.played ?? false, isFavorite = marks?.isFavorite ?? false
        let hasPosition = (marks?.playbackPositionTicks ?? 0) > 0
        // Watched on a series would mark every episode, and a menu has nowhere to ask.
        let isOneTitle = item.type == .movie || item.type == .episode

        var opens = [GlassMenu.Item("detail.episode.showDetails", "info.circle") { ways.open(item) }]
        if item.type == .episode, let show = item.show {
            opens.append(.init("contextMenu.goToShow", "tv") { ways.open(show) })
        }
        if let play = ways.play, PlayMediaItemAction.plays(item) {
            opens.append(.init(hasPosition ? "detail.resume" : "detail.play", "play.fill") { play(item, false) })
            if hasPosition, isOneTitle {
                opens.append(.init("contextMenu.playFromBeginning", "arrow.counterclockwise") { play(item, true) })
            }
        }

        // The viewer's own marks.
        var changes = [WatchlistStore.menuItem(for: item, dependencies)].compactMap { $0 }
        if isOneTitle {
            changes.append(.init(
                isPlayed ? "contextMenu.markUnwatched" : "contextMenu.markWatched",
                isPlayed ? "eye.slash" : "checkmark.circle"
            ) {
                if let setPlayed = ways.setPlayed { setPlayed(item, !isPlayed) } else {
                    MediaMarks.setPlayed(!isPlayed, item, dependencies)
                }
            })
        }
        changes.append(.init(
            isFavorite ? "contextMenu.unfavorite" : "contextMenu.favorite", isFavorite ? "heart.slash" : "heart"
        ) {
            if let setFavorite = ways.setFavorite { setFavorite(item, !isFavorite) } else {
                MediaMarks.setFavorite(!isFavorite, item, dependencies)
            }
        })
        if hasPosition, isOneTitle {
            changes.append(.init("contextMenu.removeFromContinueWatching", "xmark.circle") {
                MediaMarks.clearPosition(item, dependencies)
            })
        }
        if let hideShow = ways.hideShow, item.seriesId != nil {
            changes.append(.init("contextMenu.hideShow", "minus.circle") { hideShow(item) })
        }

        var removals: [GlassMenu.Item] = []
        if let removeHistory = ways.removeHistory, item.seriesId != nil {
            removals.append(.init("contextMenu.removeShowHistory", "trash", isDestructive: true) { removeHistory(item) })
        }
        let artwork = ArtworkDesk.menuItem(for: item, dependencies).map { [$0] } ?? []
        return GlassMenu(
            title: item.type == .episode ? item.seriesName ?? item.name : item.name,
            groups: [opens, changes, artwork, removals])
    }
}
#endif
