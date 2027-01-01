import SwiftUI

/// The hold menu of a title that is not in the library: open it, and ask for it or take that back. No
/// Play and no marks, there is nothing yet to play or mark.
@MainActor
enum RequestMenu {
    enum Entry {
        case request, moreSeasons, remove

        var title: String.LocalizationValue {
            switch self {
            case .request: "catalog.button.request"
            case .moreSeasons: "request.moreSeasons"
            case .remove: "request.remove"
            }
        }

        var symbol: String { self == .remove ? "xmark.circle" : "tray.and.arrow.down" }
    }

    /// Apple TV and iPhone: iPad and Mac ask from the title's page.
    static func isOffered(for title: RequestTitle?) -> Bool {
        #if os(tvOS)
        title != nil
        #else
        PhoneLayout.isOn && title != nil
        #endif
    }

    /// Nil where there is nothing this person could do, so the menu never offers what Seerr would refuse.
    static func entry(for title: RequestTitle, person: SeerrUser?, store: RequestStore) -> Entry? {
        guard let person else { return nil }
        let canAsk = person.canRequest(title.key.type)
        switch store.status(of: title) {
        case nil, .unknown, .deleted, .failed: return canAsk ? .request : nil
        case .partiallyAvailable: return canAsk && title.key.type == .tv ? .moreSeasons : nil
        case .pending, .processing: return person.canManageRequests || store.isMine(title.key) ? .remove : nil
        case .available: return nil
        }
    }

    #if !os(macOS)
    static func menu(for title: RequestTitle, _ dependencies: DependencyContainer, open: @escaping () -> Void) -> GlassMenu {
        let opens = [GlassMenu.Item("detail.episode.showDetails", "info.circle", run: open)]
        let watchlist = [WatchlistStore.menuItem(for: WatchlistTitle(title), dependencies)].compactMap { $0 }
        guard let entry = entry(
            for: title, person: dependencies.appState?.activeSeerrUser, store: dependencies.requestStore)
        else { return GlassMenu(title: title.name, groups: [opens, watchlist]) }
        let ask = GlassMenu.Item(entry.title, entry.symbol, isDestructive: entry == .remove) {
            perform(entry, title, dependencies)
        }
        return GlassMenu(title: title.name, groups: entry == .remove ? [opens, watchlist + [ask]] : [opens + [ask], watchlist])
    }

    static func perform(_ entry: Entry, _ title: RequestTitle, _ dependencies: DependencyContainer) {
        guard let appState = dependencies.appState else { return }
        let request = TitleRequest(title, dependencies, appState)
        if entry == .remove { RequestDesk.confirmRemoval(request) } else { RequestDesk.ask(request, dependencies) }
    }
    #endif
}

extension View {
    /// The same menu on a card drawn by SwiftUI. Nil leaves the card without one.
    @ViewBuilder
    func requestContextMenu(for title: RequestTitle?, open: @escaping () -> Void) -> some View {
        #if os(tvOS)
        if let title { modifier(RequestHoldMenu(title: title, open: open)) } else { self }
        #elseif os(iOS)
        if let title, RequestMenu.isOffered(for: title) { modifier(PhoneRequestMenu(title: title, open: open)) } else { self }
        #else
        self
        #endif
    }
}

#if os(tvOS)
private struct RequestHoldMenu: ViewModifier {
    let title: RequestTitle
    let open: () -> Void

    @Environment(\.dependencies) private var dependencies

    func body(content: Content) -> some View {
        content.holdMenu { RequestMenu.menu(for: title, dependencies, open: open) }
    }
}
#endif

#if os(iOS)
private struct PhoneRequestMenu: ViewModifier {
    let title: RequestTitle
    let open: () -> Void

    @Environment(\.dependencies) private var dependencies

    func body(content: Content) -> some View {
        content.contextMenu { PhoneMenu { RequestMenu.menu(for: title, dependencies, open: open) } }
    }
}
#endif
