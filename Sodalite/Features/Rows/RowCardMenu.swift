#if os(tvOS)
import UIKit

/// The hold menu of a card in the native rows: `MediaContextMenu`, entry for entry.
@MainActor
enum RowCardMenu {
    /// What the page behind the card can do. Nil leaves the entry out.
    struct Ways {
        /// Opens the card, or for Go to Show its series.
        var open: (JellyfinItem) -> Void
        var play: ((JellyfinItem, _ fromBeginning: Bool) -> Void)?
        var hideShow: ((JellyfinItem) -> Void)?
        var removeHistory: ((JellyfinItem) -> Void)?
    }

    static func menu(for item: JellyfinItem, _ dependencies: DependencyContainer, ways: Ways) -> UIMenu {
        let marks = item.userData, isPlayed = marks?.played ?? false, isFavorite = marks?.isFavorite ?? false
        let hasPosition = (marks?.playbackPositionTicks ?? 0) > 0
        // Watched on a series would mark every episode, and a menu has nowhere to ask.
        let isOneTitle = item.type == .movie || item.type == .episode

        func action(
            _ title: String.LocalizationValue, _ symbol: String, isDestructive: Bool = false,
            _ run: @escaping () -> Void
        ) -> UIAction {
            UIAction(
                title: String(localized: title), image: UIImage(systemName: symbol),
                attributes: isDestructive ? .destructive : []
            ) { _ in run() }
        }

        var opens = [action("detail.episode.showDetails", "info.circle") { ways.open(item) }]
        if item.type == .episode, let show = item.show {
            opens.append(action("contextMenu.goToShow", "tv") { ways.open(show) })
        }
        if let play = ways.play, PlayMediaItemAction.plays(item) {
            opens.append(action(hasPosition ? "detail.resume" : "detail.play", "play.fill") { play(item, false) })
            if hasPosition, isOneTitle {
                opens.append(action("contextMenu.playFromBeginning", "arrow.counterclockwise") { play(item, true) })
            }
        }

        var changes: [UIAction] = []
        if isOneTitle {
            changes.append(action(
                isPlayed ? "contextMenu.markUnwatched" : "contextMenu.markWatched",
                isPlayed ? "eye.slash" : "checkmark.circle"
            ) { MediaMarks.setPlayed(!isPlayed, item, dependencies) })
        }
        changes.append(action(
            isFavorite ? "contextMenu.unfavorite" : "contextMenu.favorite", isFavorite ? "heart.slash" : "heart"
        ) { MediaMarks.setFavorite(!isFavorite, item, dependencies) })
        if hasPosition, isOneTitle {
            changes.append(action("contextMenu.removeFromContinueWatching", "xmark.circle") {
                MediaMarks.clearPosition(item, dependencies)
            })
        }
        if let hideShow = ways.hideShow, item.seriesId != nil {
            changes.append(action("contextMenu.hideShow", "minus.circle") { hideShow(item) })
        }
        if let removeHistory = ways.removeHistory, item.seriesId != nil {
            changes.append(action("contextMenu.removeShowHistory", "trash", isDestructive: true) { removeHistory(item) })
        }
        return UIMenu(children: opens + [UIMenu(options: .displayInline, children: changes)])
    }
}
#endif
