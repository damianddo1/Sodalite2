#if os(iOS)
import SwiftUI

/// A full page of the discovery service's titles on the iPhone.
struct PhoneEntriesPage<Bar: View>: View {
    let title: String
    let count: Int?
    let entries: [DiscoveryEntry]
    var status: AnyView?
    var foot: AnyView?
    var appeared: (Int) -> Void = { _ in }
    let select: (DiscoveryEntry) -> Void
    @ViewBuilder let bar: Bar

    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies

    var body: some View {
        let maker = RowCardMaker(dependencies: dependencies, userID: appState.activeUser?.id)
        let artwork = DiscoveryArtwork(images: dependencies.jellyfinImageService)
        let policy = dependencies.spoilerPolicy(userID: appState.activeUser?.id)
        let entry = { (index: Int) in entries.indices.contains(index) ? entries[index] : nil }
        PhoneGridPage(
            title: title, count: count, cells: status == nil ? entries.count : 0,
            card: { entry($0).map { maker.entry($0, artwork: artwork, policy: policy) } },
            open: { if let entry = entry($0) { select(entry) } },
            menu: { index, card in
                guard let entry = entry(index) else { return nil }
                if let title = card.request { return RequestMenu.menu(for: title, dependencies) { select(entry) } }
                return card.item.map { RowCardMenu.menu(for: $0, dependencies, ways: .init(open: { _ in select(entry) })) }
            },
            appeared: appeared, status: status, foot: foot
        ) { bar }
        .enrichesPosterBadges(entries.filter(\.item.isInLibrary).map(\.card))
    }
}

extension PhoneEntriesPage where Bar == EmptyView {
    init(
        title: String, count: Int?, entries: [DiscoveryEntry], status: AnyView?, foot: AnyView?,
        appeared: @escaping (Int) -> Void, select: @escaping (DiscoveryEntry) -> Void
    ) {
        self.init(
            title: title, count: count, entries: entries, status: status, foot: foot, appeared: appeared, select: select
        ) { EmptyView() }
    }
}

/// The whole watchlist, newest first, with the choice between films and shows.
struct PhoneWatchlistPage: View {
    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @Environment(\.dismiss) private var dismiss
    @Environment(\.phoneBrowse) private var phoneBrowse
    @State private var type = BrowseTab.library
    @State private var selected: DiscoveryEntry?

    var body: some View {
        let entries = WatchlistRef.entries(dependencies.watchlist.shelf(for: appState.cacheIdentity)?.entries ?? [], of: type)
        PhoneEntriesPage(
            title: String(localized: "watchlist.title"), count: entries.count, entries: entries,
            status: entries.isEmpty ? empty : nil,
            select: { selected = $0 }
        ) {
            PhoneGridBar { PhoneBarMenu(control: choice) }
        }
        .detailDestination(item: $selected) { DiscoveryDestination(entry: $0) }
        // What is added again on a title's page comes back while that one covers this.
        .onChange(of: selected == nil, initial: true) { _, isInFront in
            dependencies.watchlist.hold(isInFront, by: "list")
        }
        .onDisappear { dependencies.watchlist.hold(false, by: "list") }
        .task { await dependencies.watchlist.fillIn() }
        .onReceive(NotificationCenter.default.publisher(for: .homePlayedDidChange)) { _ in noteChange() }
        .onReceive(NotificationCenter.default.publisher(for: .homeFavoritesDidChange)) { _ in noteChange() }
        .onReceive(NotificationCenter.default.publisher(for: .playbackProgressDidChange)) { _ in noteChange() }
    }

    private var empty: AnyView {
        guard type == .library else { return AnyView(Text("search.empty.noResults").phoneText(.body).opacity(0.76)) }
        return AnyView(PhoneEmpty(
            symbol: "bookmark", title: "phone.empty.watchlist.title", detail: "phone.empty.watchlist.body",
            button: "phone.empty.browseMovies"
        ) {
            dismiss()
            phoneBrowse?(.movies)
        })
    }

    private func noteChange() { dependencies.watchlist.marksDidChange() }

    private var choice: LibraryFilterChoices.Control {
        let all = String(localized: "library.bar.allTypes")
        return .init(id: "type", title: type == .library ? all : type.title, isSet: type != .library) {
            GlassMenu(title: String(localized: "library.bar.type"), groups: [
                BrowseTab.allCases.map { value in
                    GlassMenu.Item(value == .library ? all : value.title, icon: .none, isChecked: value == type) { type = value }
                },
            ])
        }
    }
}
#endif
