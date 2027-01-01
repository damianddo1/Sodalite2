#if os(iOS)
import SwiftUI

enum PhoneTitleLogo {
    /// Nil where the title has no logo or the viewer wants names.
    @MainActor
    static func url(for item: JellyfinItem, _ dependencies: DependencyContainer) -> URL? {
        guard dependencies.appearancePreferences.showContentLogos, let tag = item.imageTags?.logo else { return nil }
        return dependencies.jellyfinImageService.imageURL(
            itemID: item.id, serverID: item.serverID, imageType: .logo, tag: tag, maxWidth: 1000, maxHeight: 400)
    }
}

extension PhoneIcon {
    /// Nil where the discovery service has no watchlist.
    @MainActor
    static func watchlist(_ title: WatchlistTitle?, _ dependencies: DependencyContainer) -> PhoneIcon? {
        let watchlist = dependencies.watchlist, identity = dependencies.appState?.cacheIdentity
        guard let title, watchlist.isOffered(for: identity) else { return nil }
        let isOn = watchlist.contains(title, for: identity)
        return PhoneIcon(
            id: "watchlist", symbol: isOn ? "bookmark.fill" : "bookmark",
            label: isOn ? "watchlist.remove" : "watchlist.add", isOn: isOn
        ) { watchlist.toggle(title, for: identity) }
    }

    static func favorite(_ isOn: Bool, _ action: @escaping () -> Void) -> PhoneIcon {
        PhoneIcon(
            id: "favorite", symbol: isOn ? "heart.fill" : "heart",
            label: isOn ? "detail.unfavorite" : "detail.favorite", isOn: isOn, action: action)
    }

    static func watched(_ isOn: Bool, _ action: @escaping () -> Void) -> PhoneIcon {
        PhoneIcon(
            id: "watched", symbol: isOn ? "checkmark.circle.fill" : "checkmark.circle",
            label: isOn ? "detail.markUnwatched" : "detail.markWatched", isOn: isOn, action: action)
    }

    static func tracks(_ action: @escaping () -> Void) -> PhoneIcon {
        PhoneIcon(id: "tracks", symbol: "captions.bubble", label: "detail.tracks.button", action: action)
    }
}

/// Download, and what can be done with one that has begun.
struct PhoneDownloadItems: View {
    let item: JellyfinItem
    let sourceID: String?
    @Binding var target: DownloadTarget?
    @Environment(\.dependencies) private var dependencies

    var body: some View {
        if let manager = dependencies.downloadManager {
            let state = DownloadButtonState.from(
                dependencies.downloadStore.item(item.id), liveProgress: manager.liveProgress[item.id])
            if state == .available {
                Button("downloads.action.download", systemImage: state.systemImage) { target = .item(item, sourceID: sourceID) }
            } else {
                Menu(LocalizedStringKey(state.titleKey), systemImage: state.systemImage) {
                    DownloadMenuActions(itemID: item.id, state: state, manager: manager)
                }
            }
        }
    }
}

struct PhoneTraktItem: View {
    let item: JellyfinItem
    @Environment(\.dependencies) private var dependencies

    var body: some View {
        let trakt = dependencies.trakt
        if trakt.isConnected {
            let isOn = trakt.isOnWatchlist(item)
            Button(isOn ? "trakt.watchlist.remove" : "trakt.watchlist.add", systemImage: isOn ? "bookmark.fill" : "bookmark") {
                Task {
                    do { try await trakt.setOnWatchlist(item, !isOn) } catch {
                        RequestDesk.say(verbatim: ErrorText.user(for: error))
                    }
                }
            }
        }
    }
}

/// What only some accounts may do.
struct PhoneAdminItems: View {
    let artwork: JellyfinItem?
    let canDelete: Bool
    let delete: () -> Void
    @Environment(\.dependencies) private var dependencies

    var body: some View {
        if let artwork, ArtworkDesk.isOffered(for: artwork, dependencies) {
            Section {
                Button("artwork.change", systemImage: "photo") { ArtworkDesk.open(artwork, dependencies) }
            }
        }
        if canDelete {
            Section { Button("detail.delete.button", systemImage: "trash", role: .destructive, action: delete) }
        }
    }
}
#endif
