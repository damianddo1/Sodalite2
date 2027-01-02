#if os(tvOS)
import SwiftUI

/// A title that is not in the library, in the layout of the ones that are. Where Play would be it says
/// how far the title is, and offers to ask for it.
struct DiscoveryTitlePage: View {
    let entry: DiscoveryEntry
    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies

    var body: some View {
        DiscoveryTitleBody(entry: entry, request: RequestTitle(entry.item).map { TitleRequest($0, dependencies, appState) })
    }
}

private struct DiscoveryTitleBody: View {
    let entry: DiscoveryEntry
    /// Nil for a title without the number Seerr goes by. Only the first one handed over counts.
    @State private var request: TitleRequest?

    init(entry: DiscoveryEntry, request: TitleRequest?) {
        self.entry = entry
        _request = State(initialValue: request)
    }

    @Environment(\.appState) private var appState

    @Environment(\.dependencies) private var dependencies
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedAction: DetailAction?
    @FocusState private var focusedCastID: String?
    @State private var extras = TitleExtras()
    @State private var isDeep = false
    @State private var hasOpened = false
    @State private var light = ArtworkLight.neutral
    @State private var showsStory = false
    @State private var person: PersonRoute?
    @State private var similar: DiscoveryEntry?

    /// The list this page was opened from knows less than the title's own answer.
    private var item: DiscoveryItem { extras.shownTitle?.item ?? entry.item }
    private var main: DetailAction { request == nil ? .back : .request }
    /// What stands in the way of asking, else what the card says, unless the button says it already.
    private var eyebrow: String? {
        guard let request else { return DiscoveryMark.text(for: item) }
        return request.notice(appState)
            ?? (request.state == .request ? DiscoveryMark.text(for: item, isRequested: false) : nil)
    }
    private var story: String? { [item.overview, entry.item.overview].compactMap { $0 }.first { !$0.isEmpty } }

    var body: some View {
        let artwork = DiscoveryArtwork(images: dependencies.jellyfinImageService)
        let groups = TitleCredits.groups(
            crew: extras.shownTitle?.crew ?? [], cast: extras.shownTitle?.cast ?? [],
            people: [], isSeries: entry.item.type != .movie
        ) { _ in nil }
        TitlePage(
            backdropURL: artwork.backdrop(entry), posterURL: artwork.poster(entry),
            rest: focusedAction != nil ? .hero : focusedCastID != nil ? .people : nil,
            onDeep: { isDeep = $0 }, onLight: { light = $0 }
        ) {
            hero(artwork: artwork, groups: groups)
        } rows: {
            if !groups.isEmpty {
                CastCrewRow(groups: groups, light: light, focusedID: $focusedCastID) { credit in
                    person = PersonRoute(member: CastMember(credit), sourceTMDBID: entry.item.tmdbID)
                } logo: {
                    logo(artwork, isSmall: true)
                }
                .onFocusMoveUp(active: true) { focusedAction = main }
            }
            if let shelf = extras.shownSimilar {
                TitleSimilarRow(shelf: shelf) { similar = $0 }
                    .onFocusMoveUp(active: groups.isEmpty) { focusedAction = main }
            }
        }
        .ignoresSafeArea()
        .hidesShellTabBar()
        .loadsTitleExtras(extras, key: entry.item.key, isDeep: isDeep, isInPeople: focusedCastID != nil)
        .defaultFocus($focusedAction, hasOpened ? nil : main)
        .onChange(of: focusedAction) { _, action in if action != nil { hasOpened = true } }
        .fullScreenCoverCompat(isPresented: $showsStory) {
            TextOverlay(text: story ?? "", isPresented: $showsStory)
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
    }

    private func hero(artwork: DiscoveryArtwork, groups: [CreditGroup]) -> some View {
        let prefs = dependencies.appearancePreferences
        return TitleHero(
            scores: .resolve(
                discovery: item, title: extras.shownTitle, item: nil, external: nil, isWaiting: false,
                showsCommunity: prefs.showCommunityRating, showsCritics: prefs.showCriticRating
            ),
            posterURL: artwork.poster(entry),
            posterIcon: entry.item.type == .movie ? "film" : "tv",
            facts: TitleFacts.line(for: entry.card, discovery: item),
            genres: TitleFacts.genres(of: item.genres, discovery: entry.item.genres, isSettled: extras.hasSettled),
            eyebrow: eyebrow,
            story: story,
            credits: TitleCreditLine.lines(for: groups),
            focus: $focusedAction,
            onStory: { showsStory = true }
        ) {
            logo(artwork, isSmall: false)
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
    private func logo(_ artwork: DiscoveryArtwork, isSmall: Bool) -> some View {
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
