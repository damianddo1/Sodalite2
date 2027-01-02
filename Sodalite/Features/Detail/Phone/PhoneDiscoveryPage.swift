#if os(iOS)
import SwiftUI

/// A title that is not in the library, in the layout of the ones that are. Request stands where Play would.
struct PhoneDiscoveryPage: View {
    let entry: DiscoveryEntry
    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies

    var body: some View {
        PhoneDiscoveryBody(entry: entry, request: RequestTitle(entry.item).map { TitleRequest($0, dependencies, appState) })
    }
}

private struct PhoneDiscoveryBody: View {
    let entry: DiscoveryEntry
    /// Nil for a title without the number Seerr goes by. Only the first one handed over counts.
    @State private var request: TitleRequest?

    init(entry: DiscoveryEntry, request: TitleRequest?) {
        self.entry = entry
        _request = State(initialValue: request)
    }

    private struct Opened: Identifiable, Hashable {
        let item: JellyfinItem
        let plays: Bool
        var id: String { "\(item.id)\(plays)" }

        static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
        func hash(into hasher: inout Hasher) { hasher.combine(id) }
    }

    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @State private var extras = TitleExtras()
    @State private var light = PhoneTitleLight()
    @State private var person: PersonRoute?
    @State private var similar: DiscoveryEntry?
    @State private var opened: Opened?
    @State private var isSettingUp = false

    /// The list this page was opened from knows less than the title's own answer.
    private var item: DiscoveryItem { extras.shownTitle?.item ?? entry.item }
    private var story: String? { [item.overview, entry.item.overview].compactMap { $0 }.first { !$0.isEmpty } }

    var body: some View {
        let artwork = DiscoveryArtwork(images: dependencies.jellyfinImageService)
        let groups = TitleCredits.groups(
            crew: extras.shownTitle?.crew ?? [], cast: extras.shownTitle?.cast ?? [],
            people: [], isSeries: entry.item.type != .movie
        ) { _ in nil }
        ZStack {
            PhoneTitleGround(
                state: light, pictures: [artwork.backdrop(entry)].compactMap { $0 }, poster: artwork.poster(entry))
            PhoneTitlePage(state: light) { space in
                hero(artwork, groups, space)
            } rows: { space in
                if !groups.isEmpty {
                    PhoneCastRow(groups: groups, light: light.light, space: space) { credit in
                        person = PersonRoute(member: CastMember(credit), sourceTMDBID: entry.item.tmdbID)
                    }
                }
                if let shelf = extras.shownSimilar { PhoneShelfRow(shelf: shelf, space: space) { similar = $0 } }
            }
        }
        .hidesToolbarBackground()
        .loadsTitleExtras(extras, key: entry.item.key, isDeep: light.isPastTitle, isInPeople: false)
        .task(id: appState.isSeerrConnected) { if appState.isSeerrConnected { await request?.load() } }
        .navigationDestination(item: $person) { route in
            PersonDetailView(
                personID: route.tmdbID, jellyfinPersonID: route.jellyfinPersonID,
                personName: route.name, sourceTMDBID: route.sourceTMDBID
            )
            .detailCoverPush()
        }
        .navigationDestination(item: $similar) { DiscoveryDestination(entry: $0).detailCoverPush() }
        .navigationDestination(isPresented: $isSettingUp) { SeerrSettingsView() }
        .navigationDestination(item: $opened) { opened in
            DetailRouterView(item: opened.item, autoPlay: opened.plays).detailCoverPush()
        }
    }

    private func hero(_ artwork: DiscoveryArtwork, _ groups: [CreditGroup], _ space: PhonePageSpace) -> some View {
        let prefs = dependencies.appearancePreferences
        return PhoneTitleHero(
            space: space,
            poster: artwork.poster(entry),
            symbol: entry.item.type == .movie ? "film" : "tv",
            logo: prefs.showContentLogos ? artwork.logo(entry) : nil,
            name: entry.item.title,
            facts: TitleFacts.line(for: entry.card, discovery: item),
            genres: TitleFacts.genres(of: item.genres, discovery: entry.item.genres, isSettled: extras.hasSettled),
            eyebrow: request?.notice(appState),
            scores: .resolve(
                discovery: item, title: extras.shownTitle, item: nil, external: nil, isWaiting: false,
                showsCommunity: prefs.showCommunityRating, showsCritics: prefs.showCriticRating),
            mark: mark,
            story: story,
            credits: TitleCreditLine.lines(for: groups),
            awaited: extras.hasSettled ? [] : [.scores, .story, .credits]
        ) {
            PhoneButtonBar(main: main, icons: icons, space: space, hasMore: false) { EmptyView() }
        }
    }

    /// Nothing the button says already.
    private var mark: String? {
        guard let request else { return DiscoveryMark.text(for: item) }
        return request.state == .request ? DiscoveryMark.text(for: item, isRequested: false) : nil
    }

    private var icons: [PhoneIcon] {
        var icons = [PhoneIcon.watchlist(WatchlistTitle(entry.item), dependencies)].compactMap { $0 }
        if appState.isSeerrConnected, let found = request?.libraryItem {
            icons.append(PhoneIcon(id: "details", symbol: "info.circle", label: "detail.moreDetails") {
                opened = Opened(item: found, plays: false)
            })
        }
        return icons
    }

    /// As on Apple TV, without the Back button, which only a remote needs there.
    private var main: PhoneMainButton? {
        guard let request else { return nil }
        guard appState.isSeerrConnected else {
            return PhoneMainButton(title: Text("catalog.empty.noServer.setup"), symbol: "gearshape", isPrimary: false) {
                isSettingUp = true
            }
        }
        let state = request.state, person = appState.activeSeerrUser, type = request.title.key.type
        let isBusy = request.isRemoving || request.isRetrying
        switch state {
        case .request:
            guard person?.canRequest(type) != false else { return nil }
            return ask(request)
        case .inLibrary:
            return request.libraryItem.map { found in
                PhoneMainButton(title: Text("detail.play"), symbol: "play.fill") { opened = Opened(item: found, plays: true) }
            }
        case .failed where request.canRetry:
            return PhoneMainButton(title: Text("home.retry"), symbol: "arrow.clockwise", isLoading: isBusy) {
                Task { await request.retry() }
            }
        case .failed where person?.canRequest(type) == true:
            return ask(request)
        case .waiting, .requested, .downloading, .partlyAvailable, .failed:
            return PhoneMainButton(
                title: Text(verbatim: state.title), symbol: state == .requested ? "clock" : state.symbol,
                isLoading: isBusy, isPrimary: false
            ) { RequestDesk.offer(request, dependencies) }
        }
    }

    private func ask(_ request: TitleRequest) -> PhoneMainButton {
        PhoneMainButton(title: Text("catalog.button.request"), symbol: "plus") { RequestDesk.ask(request, dependencies) }
    }
}
#endif
