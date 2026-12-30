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

    /// Apple TV only: iPhone and iPad ask from the title's page.
    static func isOffered(for title: RequestTitle?) -> Bool {
        #if os(tvOS)
        title != nil
        #else
        false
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

    #if os(tvOS)
    static func perform(_ entry: Entry, _ title: RequestTitle, _ dependencies: DependencyContainer) {
        guard let appState = dependencies.appState else { return }
        let request = TitleRequest(title, dependencies, appState)
        if entry == .remove { RequestDesk.confirmRemoval(request) } else { RequestDesk.ask(request, dependencies) }
    }

    static func menu(for title: RequestTitle, _ dependencies: DependencyContainer, open: @escaping () -> Void) -> UIMenu {
        var actions = [UIAction(
            title: String(localized: "detail.episode.showDetails"), image: UIImage(systemName: "info.circle")
        ) { _ in open() }]
        if let entry = entry(for: title, person: dependencies.appState?.activeSeerrUser, store: dependencies.requestStore) {
            actions.append(UIAction(
                title: String(localized: entry.title), image: UIImage(systemName: entry.symbol),
                attributes: entry == .remove ? .destructive : []
            ) { _ in perform(entry, title, dependencies) })
        }
        return UIMenu(children: actions)
    }
    #endif
}

extension View {
    /// The same menu on a card drawn by SwiftUI. Nil leaves the card without one.
    @ViewBuilder
    func requestContextMenu(for title: RequestTitle?, open: @escaping () -> Void) -> some View {
        #if os(tvOS)
        if let title { contextMenu { RequestMenuItems(title: title, open: open) } } else { self }
        #else
        self
        #endif
    }
}

#if os(tvOS)
private struct RequestMenuItems: View {
    let title: RequestTitle
    let open: () -> Void

    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies

    var body: some View {
        Button(action: open) { Label("detail.episode.showDetails", systemImage: "info.circle") }
        if let entry = RequestMenu.entry(for: title, person: appState.activeSeerrUser, store: dependencies.requestStore) {
            Button(role: entry == .remove ? .destructive : nil) {
                RequestMenu.perform(entry, title, dependencies)
            } label: {
                Label(String(localized: entry.title), systemImage: entry.symbol)
            }
        }
    }
}
#endif
