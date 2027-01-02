#if os(iOS)
import SwiftUI

/// A title that is not in the library, in the layout of the ones that are. Request stands where Play would.
struct PhoneDiscoveryPage: View {
    let entry: DiscoveryEntry
    var title: RequestTitle?
    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies

    var body: some View {
        PhoneDiscoveryBody(title: OutsideTitle(entry, title, dependencies, appState))
    }
}

private struct PhoneDiscoveryBody: View {
    /// Only the first one handed over counts.
    @State private var title: OutsideTitle

    init(title: OutsideTitle) { _title = State(initialValue: title) }

    private struct Opened: Identifiable, Hashable {
        let item: JellyfinItem
        let plays: Bool
        var id: String { "\(item.id)\(plays)" }

        static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
        func hash(into hasher: inout Hasher) { hasher.combine(id) }
    }

    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @State private var light = PhoneTitleLight()
    @State private var person: PersonRoute?
    @State private var similar: DiscoveryEntry?
    @State private var opened: Opened?
    @State private var collection: SeerrCollectionRef?
    @State private var episode: JellyfinItem?
    @State private var isSettingUp = false

    private var request: TitleRequest? { title.request }

    var body: some View {
        let artwork = DiscoveryArtwork(images: dependencies.jellyfinImageService)
        let entry = title.entry, groups = title.groups
        ZStack {
            PhoneTitleGround(
                state: light, pictures: [artwork.backdrop(entry)].compactMap { $0 }, poster: artwork.poster(entry))
            PhoneTitlePage(state: light) { space in
                hero(entry, artwork, groups, space)
            } rows: { space in
                episodes(space)
                if !groups.isEmpty {
                    PhoneCastRow(groups: groups, light: light.light, space: space) { credit in
                        person = PersonRoute(member: CastMember(credit), sourceTMDBID: entry.item.tmdbID)
                    }
                }
                if !title.providers.isEmpty { PhoneProvidersRow(providers: title.providers, space: space) }
                if let collection = title.collection {
                    PhoneStrip(title: Text("catalog.collection.partOf"), space: space) {
                        PhoneCard(
                            card: RowCard(
                                id: "collection", kind: .tile, size: space.metrics.wide, title: collection.name,
                                pictures: [SeerrImageURL.backdrop(path: collection.backdropPath, size: .w780)].compactMap { $0 },
                                symbol: "square.stack"),
                            metrics: space.metrics, open: { self.collection = collection }, menu: { _ in nil })
                    }
                    .phoneSection("collection")
                }
                if let shelf = title.similar { PhoneShelfRow(shelf: shelf, space: space) { similar = $0 } }
            }
        }
        .hidesToolbarBackground()
        .loadsOutsideTitle(title, isDeep: light.isPastTitle, isInPeople: false)
        .fullScreenCoverCompat(isPresented: Binding(get: { episode != nil }, set: { if !$0 { episode = nil } })) {
            TextOverlay(
                text: episode?.overview ?? "", isPresented: Binding(get: { episode != nil }, set: { if !$0 { episode = nil } }))
        }
        .navigationDestination(item: $person) { route in
            PersonDetailView(
                personID: route.tmdbID, jellyfinPersonID: route.jellyfinPersonID,
                personName: route.name, sourceTMDBID: route.sourceTMDBID
            )
            .detailCoverPush()
        }
        .navigationDestination(item: $similar) { DiscoveryDestination(entry: $0).detailCoverPush() }
        .navigationDestination(item: $collection) { collection in
            CatalogCollectionView(collection: collection, options: title.request?.draft.options).detailCoverPush()
        }
        .navigationDestination(isPresented: $isSettingUp) { SeerrSettingsView() }
        .navigationDestination(item: $opened) { opened in
            DetailRouterView(item: opened.item, autoPlay: opened.plays).detailCoverPush()
        }
    }

    /// Nothing here can be played: a tap opens what an episode is about.
    @ViewBuilder
    private func episodes(_ space: PhonePageSpace) -> some View {
        let seasons = title.seasonItems
        if let model = title.seasons, !seasons.isEmpty {
            PhoneEpisodes(
                seasons: seasons, selectedSeason: model.open, episodes: model.episodes, upcoming: [],
                isLoading: model.isLoading || model.open == nil, next: nil, space: space,
                isPlayed: { _ in false }, wasMarked: { _ in false },
                choose: { season in Task { await model.choose(season) } },
                play: { chosen in
                    if SpoilerReveal.isHidden(chosen, dependencies: dependencies, appState: appState) {
                        SpoilerReveal.reveal(chosen, dependencies: dependencies, appState: appState)
                    } else if chosen.overview?.isEmpty == false {
                        episode = chosen
                    }
                },
                picture: { model.picture(of: $0) },
                seasonMenu: { _ in EmptyView() }, episodeMenu: { _ in EmptyView() })
        }
    }

    private func hero(
        _ entry: DiscoveryEntry, _ artwork: DiscoveryArtwork, _ groups: [CreditGroup], _ space: PhonePageSpace
    ) -> some View {
        let prefs = dependencies.appearancePreferences, item = title.item
        return PhoneTitleHero(
            space: space,
            poster: artwork.poster(entry),
            symbol: entry.item.type == .movie ? "film" : "tv",
            logo: prefs.showContentLogos ? artwork.logo(entry) : nil,
            name: entry.item.title,
            facts: TitleFacts.line(for: entry.card, discovery: item),
            genres: TitleFacts.genres(of: item.genres, discovery: nil, isSettled: title.isSettled),
            eyebrow: request?.notice(appState),
            scores: title.scores(prefs),
            mark: mark,
            story: title.story,
            credits: TitleCreditLine.lines(for: groups),
            awaited: awaited(groups)
        ) {
            PhoneButtonBar(main: main, icons: icons, space: space, hasMore: false) { EmptyView() }
        }
    }

    /// What is there already stands at once, and only the rest keeps its room.
    private func awaited(_ groups: [CreditGroup]) -> PhoneHeroParts {
        guard !title.isSettled else { return [] }
        var parts: PhoneHeroParts = title.hasAllScores ? [] : [.scores]
        if title.story == nil { parts.insert(.story) }
        if groups.isEmpty { parts.insert(.credits) }
        return parts
    }

    /// Nothing the button says already.
    private var mark: String? {
        let item = title.item
        guard let request else { return DiscoveryMark.text(for: item) }
        return request.state == .request ? DiscoveryMark.text(for: item, isRequested: false) : nil
    }

    private var icons: [PhoneIcon] {
        var icons = [PhoneIcon.watchlist(WatchlistTitle(title.entry.item), dependencies)].compactMap { $0 }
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
