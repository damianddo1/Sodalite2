import SwiftUI

extension EnvironmentValues {
    /// Starts playback of an item from a card's context menu, where the screen can (Home opens the
    /// detail page with autoplay). Nil leaves Play out of the menu.
    @Entry var playMediaItem: PlayMediaItemAction?
    /// Takes a card's show out of Continue Watching and Next Up. Set only on those rows, where the
    /// entry means something.
    @Entry var dropSeries: DropSeriesAction?
    /// Asks to mark every episode of a card's show unwatched. The screen confirms first, a menu has
    /// nowhere to ask. Set on the same rows as `dropSeries`.
    @Entry var removeSeriesHistory: DropSeriesAction?
}

/// Always equal: its one publisher (Home) routes into state storage that outlives every render, so
/// a fresh closure per render changes nothing a reader needs to see.
struct PlayMediaItemAction: Equatable {
    let perform: (JellyfinItem, _ fromBeginning: Bool) -> Void

    func callAsFunction(_ item: JellyfinItem, fromBeginning: Bool = false) { perform(item, fromBeginning) }

    static func == (lhs: Self, rhs: Self) -> Bool { true }
}

/// Always equal, for the same reason as `PlayMediaItemAction`. Also carries Remove All History,
/// which takes the same card and is published by the same rows.
struct DropSeriesAction: Equatable {
    let perform: (JellyfinItem) -> Void

    func callAsFunction(_ item: JellyfinItem) { perform(item) }

    static func == (lhs: Self, rhs: Self) -> Bool { true }
}

extension View {
    /// A media card's hold (tvOS, iOS) or right-click (Mac) menu: open it, its show, play it, and the
    /// per-user marks the detail page offers. `open` takes the item to show, which for Go to Show is
    /// the card's series rather than the card. A card whose tap goes through `stableTap` must set
    /// `longPressOpensMenu`, or the press opens the card on its way into the menu (Sodalite#75).
    ///
    /// On tvOS the remote's Play button on the focused card starts the same playback as the menu's
    /// Play (Sodalite#196), the way the TV app, Netflix and Hulu answer it.
    func mediaContextMenu(for item: JellyfinItem, open: @escaping (JellyfinItem) -> Void) -> some View {
        #if os(tvOS)
        modifier(MediaHoldMenu(item: item, open: open))
            .modifier(PlayButtonStartsPlayback(item: item))
        #else
        contextMenu { MediaContextMenu(item: item, open: open) }
            .modifier(PlayButtonStartsPlayback(item: item))
        #endif
    }

    #if os(tvOS)
    /// The same for a card whose title may still be on its way. The card stays one view when it
    /// arrives, so it keeps the focus.
    func mediaContextMenu(forArriving item: JellyfinItem?, open: @escaping (JellyfinItem) -> Void) -> some View {
        modifier(MediaHoldMenu(item: item, open: open))
            .modifier(PlayButtonStartsArrivedPlayback(item: item))
    }
    #endif
}

extension PlayMediaItemAction {
    /// The card types whose Play goes straight to the player: a series plays its next episode.
    static func plays(_ item: JellyfinItem) -> Bool {
        item.type == .movie || item.type == .episode || item.type == .series
    }
}

/// Attached only where the screen publishes `playMediaItem` and the card can play, because a
/// handler here takes the press from the tab root's music toggle above it.
private struct PlayButtonStartsPlayback: ViewModifier {
    let item: JellyfinItem

    @Environment(\.dependencies) private var dependencies
    @Environment(\.playMediaItem) private var playMediaItem

    func body(content: Content) -> some View {
        if let playMediaItem, PlayMediaItemAction.plays(item) {
            content.onPlayPauseCommandCompat {
                // Background music keeps the button it already had.
                let music = dependencies.musicPlaybackCoordinator
                if music.currentItem != nil {
                    music.togglePlayPause()
                } else {
                    playMediaItem(item)
                }
            }
        } else {
            content
        }
    }
}

#if os(tvOS)
private struct PlayButtonStartsArrivedPlayback: ViewModifier {
    let item: JellyfinItem?

    @Environment(\.dependencies) private var dependencies
    @Environment(\.playMediaItem) private var playMediaItem

    func body(content: Content) -> some View {
        content.onPlayPauseCommand(perform: action)
    }

    private var action: (() -> Void)? {
        guard let item, let playMediaItem, PlayMediaItemAction.plays(item) else { return nil }
        return {
            let music = dependencies.musicPlaybackCoordinator
            if music.currentItem != nil { music.togglePlayPause() } else { playMediaItem(item) }
        }
    }
}
#endif

#if os(tvOS)
private struct MediaHoldMenu: ViewModifier {
    let item: JellyfinItem?
    let open: (JellyfinItem) -> Void

    @Environment(\.dependencies) private var dependencies
    @Environment(\.playMediaItem) private var playMediaItem
    @Environment(\.dropSeries) private var dropSeries
    @Environment(\.removeSeriesHistory) private var removeSeriesHistory

    func body(content: Content) -> some View {
        content.holdMenu {
            guard let item else { return nil }
            var ways = RowCardMenu.Ways(open: open)
            if let playMediaItem { ways.play = { playMediaItem($0, fromBeginning: $1) } }
            if let dropSeries { ways.hideShow = { dropSeries($0) } }
            if let removeSeriesHistory { ways.removeHistory = { removeSeriesHistory($0) } }
            return RowCardMenu.menu(for: item, dependencies, ways: ways)
        }
    }
}
#else
private struct MediaContextMenu: View {
    let item: JellyfinItem
    let open: (JellyfinItem) -> Void

    @Environment(\.dependencies) private var dependencies
    @Environment(\.playMediaItem) private var playMediaItem
    @Environment(\.dropSeries) private var dropSeries
    @Environment(\.removeSeriesHistory) private var removeSeriesHistory

    private var isPlayed: Bool { item.userData?.played ?? false }
    private var isFavorite: Bool { item.userData?.isFavorite ?? false }
    private var hasPosition: Bool { (item.userData?.playbackPositionTicks ?? 0) > 0 }

    /// Watched on a series cascades to every episode, which the detail page asks before doing; a
    /// menu item has nowhere to ask, so it is offered only where one click means one title.
    private var offersWatched: Bool { item.type == .movie || item.type == .episode }

    var body: some View {
        Button("detail.episode.showDetails", systemImage: "info.circle") { open(item) }

        if item.type == .episode, let seriesID = item.seriesId {
            Button("contextMenu.goToShow", systemImage: "tv") {
                var series = JellyfinItem(seriesStub: seriesID, name: item.seriesName ?? "")
                series.serverID = item.serverID
                open(series)
            }
        }

        if let playMediaItem, PlayMediaItemAction.plays(item) {
            Button(hasPosition ? "detail.resume" : "detail.play", systemImage: "play.fill") {
                playMediaItem(item)
            }
            if hasPosition, offersWatched {
                Button("contextMenu.playFromBeginning", systemImage: "arrow.counterclockwise") {
                    playMediaItem(item, fromBeginning: true)
                }
            }
        }

        Divider()

        if offersWatched {
            Button(
                isPlayed ? "contextMenu.markUnwatched" : "contextMenu.markWatched",
                systemImage: isPlayed ? "eye.slash" : "checkmark.circle"
            ) {
                setPlayed(!isPlayed)
            }
        }

        Button(
            isFavorite ? "contextMenu.unfavorite" : "contextMenu.favorite",
            systemImage: isFavorite ? "heart.slash" : "heart"
        ) {
            setFavorite(!isFavorite)
        }

        if hasPosition, offersWatched {
            Button("contextMenu.removeFromContinueWatching", systemImage: "xmark.circle") {
                clearPosition()
            }
        }

        if let dropSeries, item.seriesId != nil {
            Button("contextMenu.hideShow", systemImage: "minus.circle") { dropSeries(item) }
        }

        if let removeSeriesHistory, item.seriesId != nil {
            Button("contextMenu.removeShowHistory", systemImage: "trash", role: .destructive) {
                removeSeriesHistory(item)
            }
        }
    }

    private func setPlayed(_ played: Bool) { MediaMarks.setPlayed(played, item, dependencies) }
    private func setFavorite(_ favorite: Bool) { MediaMarks.setFavorite(favorite, item, dependencies) }
    private func clearPosition() { MediaMarks.clearPosition(item, dependencies) }
}
#endif

/// Same calls and the same refresh signals as the detail page's buttons, against the server
/// the card came from, so a combined Home's secondary title is marked where it lives.
@MainActor
enum MediaMarks {
    static func setPlayed(_ played: Bool, _ item: JellyfinItem, _ dependencies: DependencyContainer) {
        send(item, dependencies, .homePlayedDidChange, shows: {
            $0.isPlayed = played
            $0.hasNoPosition = false
        }) {
            try await $0.setPlayed(userID: $1, itemID: item.id, isPlayed: played)
        }
    }

    static func setFavorite(_ favorite: Bool, _ item: JellyfinItem, _ dependencies: DependencyContainer) {
        send(item, dependencies, .homeFavoritesDidChange, shows: { $0.isFavorite = favorite }) {
            try await $0.setFavorite(userID: $1, itemID: item.id, isFavorite: favorite)
        }
    }

    static func clearPosition(_ item: JellyfinItem, _ dependencies: DependencyContainer) {
        send(item, dependencies, .homePlayedDidChange, shows: { $0.hasNoPosition = true }) {
            try await $0.clearPlaybackPosition(userID: $1, itemID: item.id)
        }
    }

    private static func send(
        _ item: JellyfinItem, _ dependencies: DependencyContainer, _ changed: Notification.Name,
        shows: @escaping (inout PhoneMarks.Mark) -> Void,
        _ call: @escaping (JellyfinItemServiceProtocol, _ userID: String) async throws -> Void
    ) {
        let session = dependencies.sessionRegistry.session(for: item)
        func perform() async -> Bool {
            var took = true
            do { try await call(session.itemService, session.userID) } catch { took = false }
            NotificationCenter.default.post(name: changed, object: nil)
            return took
        }
        if PhoneLayout.isOn {
            PhoneMarks.shared.set(item, shows, send: perform)
        } else {
            Task { _ = await perform() }
        }
    }
}
