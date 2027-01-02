#if os(tvOS)
import SwiftUI

/// A title that is not in the library, in the layout of the ones that are. Where Play would be it says
/// how far the title is, and offers to ask for it.
struct DiscoveryTitlePage: View {
    let entry: DiscoveryEntry
    var title: RequestTitle?
    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies

    var body: some View {
        DiscoveryTitleBody(title: OutsideTitle(entry, title, dependencies, appState))
    }
}

private struct DiscoveryTitleBody: View {
    /// Only the first one handed over counts.
    @State private var title: OutsideTitle

    init(title: OutsideTitle) { _title = State(initialValue: title) }

    @Environment(\.appState) private var appState

    @Environment(\.dependencies) private var dependencies
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedAction: DetailAction?
    @FocusState private var focusedCastID: String?
    @State private var isDeep = false
    @State private var hasOpened = false
    @State private var light = ArtworkLight.neutral
    @State private var showsStory = false
    @State private var person: PersonRoute?
    @State private var similar: DiscoveryEntry?
    @State private var collection: SeerrCollectionRef?

    private var request: TitleRequest? { title.request }
    private var main: DetailAction { request == nil ? .back : .request }
    /// What stands in the way of asking, else what the card says, unless the button says it already.
    private var eyebrow: String? {
        let item = title.item
        guard let request else { return DiscoveryMark.text(for: item) }
        return request.notice(appState)
            ?? (request.state == .request ? DiscoveryMark.text(for: item, isRequested: false) : nil)
    }

    var body: some View {
        let artwork = DiscoveryArtwork(images: dependencies.jellyfinImageService)
        let entry = title.entry, groups = title.groups, seasons = title.seasonItems, collection = title.collection
        TitlePage(
            backdropURL: artwork.backdrop(entry), posterURL: artwork.poster(entry),
            rest: focusedAction != nil ? .hero : focusedCastID != nil ? .people : nil,
            onDeep: { isDeep = $0 }, onLight: { light = $0 }
        ) {
            hero(entry, artwork: artwork, groups: groups)
        } rows: {
            if let model = title.seasons, !seasons.isEmpty {
                OutsideSeasonsRow(
                    seasons: seasons, model: model, isReachable: hasOpened && focusedAction == nil,
                    leaveUp: { focusedAction = main })
            }
            if !groups.isEmpty {
                CastCrewRow(groups: groups, light: light, focusedID: $focusedCastID) { credit in
                    person = PersonRoute(member: CastMember(credit), sourceTMDBID: entry.item.tmdbID)
                } logo: {
                    logo(entry, artwork, isSmall: true)
                }
                .onFocusMoveUp(active: seasons.isEmpty) { focusedAction = main }
            }
            if !title.providers.isEmpty { WatchProvidersLine(providers: title.providers) }
            if let collection {
                CollectionRow(collection: collection) { self.collection = collection }
                    .onFocusMoveUp(active: seasons.isEmpty && groups.isEmpty) { focusedAction = main }
            }
            if let shelf = title.similar {
                TitleSimilarRow(shelf: shelf) { similar = $0 }
                    .onFocusMoveUp(active: seasons.isEmpty && groups.isEmpty && collection == nil) { focusedAction = main }
            }
        }
        .ignoresSafeArea()
        .hidesShellTabBar()
        .loadsOutsideTitle(title, isDeep: isDeep, isInPeople: focusedCastID != nil)
        .defaultFocus($focusedAction, hasOpened ? nil : main)
        .onChange(of: focusedAction) { _, action in if action != nil { hasOpened = true } }
        .fullScreenCoverCompat(isPresented: $showsStory) {
            TextOverlay(text: title.story ?? "", isPresented: $showsStory)
        }
        .navigationDestination(item: $person) { route in
            PersonDetailView(
                personID: route.tmdbID, jellyfinPersonID: route.jellyfinPersonID,
                personName: route.name, sourceTMDBID: route.sourceTMDBID
            )
            .detailCoverPush()
        }
        .navigationDestination(item: $similar) { entry in
            DiscoveryDestination(entry: entry)
                .detailCoverPush()
        }
        .navigationDestination(item: $collection) { collection in
            CatalogCollectionView(collection: collection, options: title.request?.draft.options)
                .detailCoverPush()
        }
    }

    private func hero(_ entry: DiscoveryEntry, artwork: DiscoveryArtwork, groups: [CreditGroup]) -> some View {
        let item = title.item
        return TitleHero(
            scores: title.scores(dependencies.appearancePreferences),
            posterURL: artwork.poster(entry),
            posterIcon: entry.item.type == .movie ? "film" : "tv",
            facts: TitleFacts.line(for: entry.card, discovery: item),
            genres: TitleFacts.genres(of: item.genres, discovery: nil, isSettled: title.isSettled),
            eyebrow: eyebrow,
            story: title.story,
            credits: TitleCreditLine.lines(for: groups),
            focus: $focusedAction,
            onStory: { showsStory = true }
        ) {
            logo(entry, artwork, isSmall: false)
        } buttons: {
            if let request {
                RequestButtons(request: request, watchlist: WatchlistTitle(entry.item), focus: $focusedAction)
            } else {
                HStack(spacing: 22) {
                    Button { dismiss() } label: { Label("common.back", systemImage: "chevron.left") }
                        .buttonStyle(HomeHeroButtonStyle())
                        .focused($focusedAction, equals: .back)
                    WatchlistButton(title: WatchlistTitle(entry.item), style: .circle, focus: $focusedAction)
                }
            }
        }
    }

    @ViewBuilder
    private func logo(_ entry: DiscoveryEntry, _ artwork: DiscoveryArtwork, isSmall: Bool) -> some View {
        let budget = isSmall
            ? ContentLogoBudget(maxWidth: 440, nominalHeight: 62) : ContentLogoTier.tv.budget(columnWidth: 0)
        AsyncCachedImage(
            url: dependencies.appearancePreferences.showContentLogos ? artwork.logo(entry) : nil,
            trimsTransparentMargin: true,
            sizedContent: { image, size in
                let drawn = ContentLogoSizing.size(aspect: size.width / size.height, in: budget)
                image.resizable().aspectRatio(contentMode: .fit).frame(width: drawn.width, height: drawn.height)
            }
        ) {
            Text(verbatim: entry.item.title)
                .modifier(LogoStandInStyle(isSmall: isSmall))
                .multilineTextAlignment(isSmall ? .center : .leading)
                .frame(maxWidth: .infinity, alignment: isSmall ? .center : .leading)
        }
        .frame(
            maxWidth: .infinity, minHeight: budget.maxHeight, maxHeight: budget.maxHeight,
            alignment: isSmall ? .bottom : .bottomLeading
        )
        .shadow(color: .black.opacity(0.55), radius: 14, y: 4)
    }
}
#endif
