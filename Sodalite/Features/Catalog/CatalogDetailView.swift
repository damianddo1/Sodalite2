import SwiftUI

/// A title Seerr knows, with everything about it and the way to ask for it.
struct CatalogDetailView: View {
    let media: SeerrMedia
    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies

    var body: some View {
        CatalogDetailPage(media: media, request: TitleRequest(
            RequestTitle(media) ?? RequestTitle(type: media.mediaType, tmdbID: media.id, name: media.displayTitle),
            dependencies, appState))
    }
}

private struct CatalogDetailPage: View {
    let media: SeerrMedia
    /// Owned here so it survives the panel being opened and closed again. Only the first one handed over counts.
    @State private var request: TitleRequest
    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var hSizeClass
    @Environment(\.verticalSizeClass) private var vSizeClass

    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var showCancelRequestConfirm = false

    /// Currently-viewed season; independent of the request set so the user can browse episodes without requesting.
    @State private var viewedSeasonNumber: Int?
    /// Per-season episode cache, lazily populated and kept for the view's lifetime.
    @State private var seasonEpisodes: [Int: [SeerrEpisode]] = [:]
    /// Per-season in-flight markers driving the episode-strip spinner.
    @State private var loadingSeasons: Set<Int> = []

    /// Recommendations (falling back to similar), loaded in parallel with the detail so the screen paints first.
    @State private var recommendations: [SeerrMedia] = []
    /// Rotten Tomatoes critics score, best-effort from Seerr's ratings endpoint; nil on older server / no RT data.
    @State private var rtCriticsScore: Int?
    @State private var imdbRating: Double?
    #if os(tvOS)
    /// What the discovery service knows of the title, for its scores.
    @State private var described: DiscoveryTitle?
    /// Both have answered, so TMDB's own score may stand in for IMDb's and will not have to go again.
    @State private var hasAllScores = false
    #endif
    @State private var navigateToMedia: SeerrMedia?
    @State private var selectedCastMember: CastMember?
    /// TMDB collection this movie belongs to; nil for standalone movies and for every series (Sodalite#52).
    @State private var navigateToCollection: SeerrCollectionRef?

    /// The request sheet: seasons, options and the confirm, all in one panel (Sodalite#132).
    @State private var showRequestSheet = false

    /// First-screen focus. Seeded to `.request` once loaded so no focus lands below the fold and triggers an on-open auto-scroll (old tab-bar-stuck-hidden bug).
    @FocusState private var focusedField: DetailFocus?
    /// Overview box below the fold holds focus: Withdraw request leaves the focus engine for that
    /// time so an up-move can only land on the request button (Sodalite#53 follow-up).
    @State private var overviewHasFocus = false
    #if os(tvOS)
    @FocusState private var focusedAction: DetailAction?
    @State private var showsStory = false
    #endif
    private enum DetailFocus: Hashable { case request }

    init(media: SeerrMedia, request: TitleRequest) {
        self.media = media
        _request = State(initialValue: request)
    }

    private var movieDetail: SeerrMovieDetail? { request.movie }
    private var tvDetail: SeerrTVDetail? { request.show }
    private var draft: SeerrRequestDraft { request.draft }

    private var metrics: LayoutMetrics { LayoutMetrics.current(hSizeClass) }
    private var isPhonePortrait: Bool {
        #if os(iOS)
        hSizeClass == .compact && vSizeClass != .compact
        #else
        false
        #endif
    }

    var body: some View {
        Group {
            #if os(tvOS)
            titlePage
            #else
            ZStack {
                DetailBackdrop(
                    imageURL: SeerrImageURL.backdrop(path: backdropPath),
                    posterFallbackURL: SeerrImageURL.poster(path: posterPath, size: .w780)
                )
                    .id(backdropPath ?? "empty")
                    .ignoresSafeArea()

                content
            }
            #endif
        }
        .ignoresSafeArea(when: !isPhonePortrait)
        .hidesToolbarBackground()
        .hidesShellTabBar()
        .navigationDestination(item: $navigateToMedia) { media in
            CatalogDetailView(media: media)
                .detailCoverPush()
        }
        .navigationDestination(item: $selectedCastMember) { member in
            PersonDetailView(personID: member.personID, personName: member.name, opensCatalog: true)
                .detailCoverPush()
        }
        .navigationDestination(item: $navigateToCollection) { collection in
            // Hand over the Radarr options this screen already resolved: re-deriving them there is two more round
            // trips against a live Radarr, and the request button is the first focused element on that page, so its
            // sheet regularly opened before they landed and silently offered no options at all.
            CatalogCollectionView(
                collection: collection,
                serviceDetails: draft.options.details,
                profileID: draft.options.profileID,
                rootFolder: draft.options.rootFolder,
                implicitOptions: draft.options.implicit
            )
                .detailCoverPush()
        }
        #if !os(tvOS)
        .menuPresentation(isPresented: $showRequestSheet, panel: .plain) {
            SeerrRequestSheet(
                draft: draft,
                title: displayTitle,
                subtitle: displayYear,
                status: request.seasonStatus,
                submit: { await request.send() },
                onSubmitted: { showRequestSheet = false },
                onCancel: { showRequestSheet = false }
            )
        }
        #endif
        .onChange(of: isLoading) { _, loading in
            // Focus the action button so nothing below the fold auto-scrolls; defer dodges the focus-commit race (as MovieDetailView).
            if loading == false {
                deferOnMain(by: 0.1) { focusedField = .request }
            }
        }
        .task { await load() }
    }

    #if os(tvOS)
    // MARK: - Apple TV page

    /// The layout every other title has, with the way to ask for it where Play stands.
    private var titlePage: some View {
        TitlePage(
            backdropURL: SeerrImageURL.backdrop(path: backdropPath, size: .w1280),
            posterURL: SeerrImageURL.poster(path: posterPath, size: .w780),
            rest: focusedAction != nil ? .hero : nil
        ) {
            titleHero
        } rows: {
            if request.hasLoaded { titleRows }
        }
        .defaultFocus($focusedAction, .request)
        .fullScreenCoverCompat(isPresented: $showsStory) {
            TextOverlay(text: overview ?? "", isPresented: $showsStory)
        }
    }

    private var scores: TitleScores {
        let prefs = dependencies.appearancePreferences
        var scores = TitleScores.resolve(
            discovery: described?.item, title: described, item: nil,
            external: ExternalRatings(tmdb: nil, imdb: imdbRating, rottenTomatoes: rtCriticsScore), isWaiting: false,
            showsCommunity: prefs.showCommunityRating, showsCritics: prefs.showCriticRating)
        if hasAllScores, prefs.showCommunityRating, scores.imdb == nil, let own = metadataRating, own > 0 { scores.star = own }
        return scores
    }

    private func loadScores() async {
        async let ratings: Void = loadRatings()
        if let key = DiscoveryKey.make(media.mediaType == .movie ? .movie : .series, tmdbID: media.id) {
            described = await dependencies.discoveryStore.title(key, for: appState.cacheIdentity)
        }
        await ratings
        hasAllScores = true
    }

    private var titleHero: some View {
        let cast = castMembers.prefix(4).map(\.name).joined(separator: ", ")
        let length = metadataRuntime.flatMap { $0 > 0 ? (Int64($0) * 60 * 10_000_000).ticksToDurationDisplay : nil }
        return TitleHero(
            scores: scores,
            posterURL: SeerrImageURL.poster(path: posterPath, size: .w500),
            posterIcon: media.symbol,
            facts: [displayYear, metadataCertification, length].compactMap { $0 },
            genres: TitleFacts.genres(of: genres.map(\.name), discovery: described?.item.genres, isSettled: !isLoading),
            eyebrow: request.notice(appState),
            story: overview,
            credits: cast.isEmpty ? [] : [TitleCreditLine(label: String(localized: "detail.starring"), names: cast)],
            focus: $focusedAction,
            onStory: { showsStory = true }
        ) {
            Text(verbatim: displayTitle)
                .modifier(LogoStandInStyle(isSmall: false))
                .frame(maxWidth: .infinity, alignment: .leading)
                .shadow(color: .black.opacity(0.55), radius: 14, y: 4)
        } buttons: {
            RequestButtons(request: request, watchlist: WatchlistTitle(request.title), focus: $focusedAction)
        }
    }

    /// Up out of the first row goes back to the button.
    @ViewBuilder
    private var titleRows: some View {
        let seasons = availableSeasons ?? []
        let hasSeasons = media.mediaType == .tv && !seasons.isEmpty
        let collection = movieDetail?.collection
        if let collection {
            SeerrCollectionBanner(collection: collection) { navigateToCollection = collection }
                .padding(.horizontal, metrics.rowInset)
                .onFocusMoveUp(active: true) { focusedAction = .request }
                .titlePageSection(.titles("collection"))
        }
        if hasSeasons {
            seasonSelection(seasons: seasons)
                .padding(.horizontal, metrics.rowInset)
                .titlePageSection(.titles("seasons"))
        }
        if !castMembers.isEmpty {
            MediaCastRow(members: castMembers) { member in if member.personID != nil { selectedCastMember = member } }
                .onFocusMoveUp(active: collection == nil && !hasSeasons) { focusedAction = .request }
                .titlePageSection(.titles("cast"))
        }
        if !regionWatchProviders.isEmpty {
            SeerrWatchProvidersRow(providers: regionWatchProviders)
        }
        if !recommendations.isEmpty {
            SeerrHorizontalMediaRow(
                title: "detail.moreLikeThis", items: recommendations, onItemSelected: { navigateToMedia = $0 }
            )
            .onFocusMoveUp(active: collection == nil && !hasSeasons && castMembers.isEmpty) { focusedAction = .request }
            .titlePageSection(.titles("more"))
        }
    }
    #endif

    @ViewBuilder
    private var content: some View {
        if isLoading {
            NexusLoader(.page)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let errorMessage {
            errorState(message: errorMessage)
        } else {
            // Same shape as MovieDetailView: hero + bottom-aligned primary block fill screen one, rest scrolls below the fold; default focus stays in the visible block so opening never auto-scrolls (left the tab bar stuck hidden on mid-scroll back-out).
            DetailContentOverlay(
                heroImageURL: SeerrImageURL.backdrop(path: backdropPath),
                heroPosterURL: SeerrImageURL.poster(path: posterPath, size: .w780),
                heroTallImageURL: SeerrImageURL.backdrop(path: backdropPath, size: .original),
                portraitHero: true,
                hero: {
                heroTitle
            }, primary: {
                primaryBlock
            }) {
                trailingBody
            }
        }
    }

    private func errorState(message: String) -> some View {
        // tvOS Menu pops the nav level only with something focusable; a text-only error screen would exit the app instead. Retry/Back buttons claim focus and give a recovery path.
        VStack(spacing: 20) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: hSizeClass == .compact ? 32 : 40))
                .foregroundStyle(.secondary)
            Text(message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 600)
            HStack(spacing: 16) {
                Button {
                    Task { await load() }
                } label: {
                    Text("home.retry")
                        .padding(.horizontal, 24)
                        .padding(.vertical, 10)
                }
                .buttonStyle(SettingsTileButtonStyle())
                Button {
                    dismiss()
                } label: {
                    Text("common.back")
                        .padding(.horizontal, 24)
                        .padding(.vertical, 10)
                }
                .buttonStyle(SettingsTileButtonStyle())
            }
        }
        .frame(maxWidth: .infinity)
        .screenContentInset()
    }

    // MARK: - Hero + primary block (first screen)

    @ViewBuilder
    private var heroTitle: some View {
        if isPhonePortrait {
            // On the narrow phone the year + status badge would steal the title's line and squeeze it
            // into a sliver that hard-wraps and truncates. Give the title the full width and drop the
            // year/badge onto their own row beneath it.
            VStack(alignment: .leading, spacing: 8) {
                Text(displayTitle)
                    .font(.largeTitle)
                    .fontWeight(.bold)
                    .fixedSize(horizontal: false, vertical: true)
                heroTitleMeta
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                Text(displayTitle)
                    .font(.largeTitle)
                    .fontWeight(.bold)
                heroTitleMeta
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // No extra horizontal padding: DetailContentOverlay's hero slot already insets by 50, lining up with the bubble and request button.
    }

    @ViewBuilder
    private var heroTitleMeta: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            if let year = displayYear {
                Text(year)
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            if let status = mediaStatus, status != .unknown {
                SeerrStatusBadge(status: status)
            }
        }
    }

    private var primaryBlock: some View {
        VStack(alignment: .leading, spacing: 24) {
            metadataBubble
            requestActionRow
        }
        .padding(.horizontal, metrics.rowInset)
    }

    /// Metadata in a frosted bubble (matching Home detail views); left edge at the primary padding (50), aligned with hero title and request button.
    private var metadataBubble: some View {
        VStack(alignment: .leading, spacing: 12) {
            SeerrMetadataRow(
                rating: metadataRating,
                runtimeMinutes: metadataRuntime,
                year: nil,
                certification: metadataCertification,
                rtCriticsScore: rtCriticsScore,
                imdbRating: imdbRating
            )
            if !genres.isEmpty {
                Text(genres.map(\.name).joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(isPhonePortrait ? 16 : 30)
        .background(
            RoundedRectangle(cornerRadius: 20)
                .fill(.ultraThinMaterial)
        )
    }

    @ViewBuilder
    private var requestActionRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            if request.didSend {
                // Post-request CTA: nothing else focusable, so give a back-to-catalog action (else tvOS Menu exits the app).
                GlassActionButton(
                    title: "catalog.request.sent",
                    systemImage: "checkmark.circle.fill",
                    action: { dismiss() }
                )
                .focused($focusedField, equals: .request)
            } else if media.mediaType == .movie || media.mediaType == .tv {
                // Side by side wherever there is width (tvOS, iPad, phone landscape), matching the movie and series
                // detail rows; only the narrow phone portrait stacks them full width.
                if isPhonePortrait {
                    VStack(spacing: 12) { requestButtons }
                } else {
                    HStack(spacing: 16) { requestButtons }
                }

                if request.hasFailed {
                    Label("catalog.request.failed.hint", systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let requestActionError = request.actionError {
                    Text(requestActionError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
        .confirmationDialog(
            "catalog.request.cancel.confirm.title",
            isPresented: $showCancelRequestConfirm,
            titleVisibility: .visible
        ) {
            Button(role: .destructive) {
                Task { await request.remove() }
            } label: {
                Text("catalog.request.cancel.confirm.action")
            }
            Button(role: .cancel) { } label: {
                Text("common.cancel")
            }
        } message: {
            Text("catalog.request.cancel.confirm.message")
        }
    }

    @ViewBuilder
    private var requestButtons: some View {
        GlassActionButton(
            title: "catalog.button.request",
            systemImage: "tray.and.arrow.down",
            isProminent: true,
            action: { openRequestSheet() }
        )
        .focused($focusedField, equals: .request)
        .frame(maxWidth: isPhonePortrait ? .infinity : nil)

        if request.canRetry {
            GlassActionButton(
                title: "home.retry",
                systemImage: "arrow.clockwise",
                isLoading: request.isRetrying,
                action: { Task { await request.retry() } }
            )
            .frame(maxWidth: isPhonePortrait ? .infinity : nil)
            .focusSuppressed(overviewHasFocus && request.removable.isEmpty)
        }

        // Only offered while a request is actually open. Jellyseerr never revisits a request once it stops moving (its availability sync looks at available titles only), so a title pulled out of Sonarr elsewhere keeps reporting a pipeline state with no way to clear it from here.
        if !request.removable.isEmpty {
            GlassActionButton(
                title: "catalog.request.cancel",
                systemImage: "xmark.circle",
                isDestructive: true,
                isLoading: request.isRemoving,
                action: { showCancelRequestConfirm = true }
            )
            .frame(maxWidth: isPhonePortrait ? .infinity : nil)
            .focusSuppressed(overviewHasFocus)
        }
    }

    /// One button, one meaning: the sheet owns the season selection, the options and the confirm.
    /// It used to scroll the page to the season chips on the first press and submit on the second,
    /// which is what Sodalite#132 reported.
    private func openRequestSheet() {
        request.prepare()
        showRequestSheet = true
    }

    // MARK: - Trailing (scrolls below the fold)

    private var trailingBody: some View {
        VStack(alignment: .leading, spacing: 24) {
            if let overview, !overview.isEmpty {
                // Up out of the box lands on the row's last button, here Withdraw request, unless it
                // is corrected: the engine resolves it from the box's centre (Sodalite#53).
                ExpandableTextBox(
                    text: overview,
                    onFocusMovedUp: { focusedField = .request },
                    onFocusChanged: { overviewHasFocus = $0 }
                )
            }

            // The stub rides along on `/movie/{id}`, so the entry point costs no extra request; the parts are fetched only once the collection is opened.
            if let collection = movieDetail?.collection {
                SeerrCollectionBanner(collection: collection) {
                    navigateToCollection = collection
                }
            }

            if media.mediaType == .tv, let seasons = availableSeasons, !seasons.isEmpty {
                seasonSelection(seasons: seasons)
            }

            if !castMembers.isEmpty {
                MediaCastRow(members: castMembers) { member in
                    if member.personID != nil {
                        selectedCastMember = member
                    }
                }
                .padding(.horizontal, -metrics.rowInset)
            }

            if !regionWatchProviders.isEmpty {
                SeerrWatchProvidersRow(providers: regionWatchProviders)
                    .padding(.horizontal, -metrics.rowInset)
            }

            if !recommendations.isEmpty {
                SeerrHorizontalMediaRow(
                    title: "detail.moreLikeThis",
                    items: recommendations,
                    onItemSelected: { navigateToMedia = $0 }
                )
                .padding(.horizontal, -metrics.rowInset)
            }
        }
        .padding(.horizontal, metrics.rowInset)
    }

    /// Browsing, not requesting: the chips pick which season's episodes to show, and the status badge
    /// says where that season stands. Picking WHAT to request moved into the request sheet, which is
    /// where the confirm button lives (Sodalite#132).
    private func seasonSelection(seasons: [SeerrSeason]) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("catalog.seasons.title")
                .font(.title3)
                .fontWeight(.semibold)

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(seasons) { season in
                            CatalogSeasonTab(
                                season: season,
                                isViewed: viewedSeasonNumber == season.seasonNumber,
                                availabilityStatus: seasonStatus(season),
                                action: { selectSeasonForViewing(season) }
                            )
                            .id(season.seasonNumber)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                }
                .focusSectionCompat()
                .onChange(of: viewedSeasonNumber) { _, newValue in
                    guard let newValue else { return }
                    withAnimation { proxy.scrollTo(newValue, anchor: .center) }
                }
            }

            if let viewed = viewedSeasonNumber,
               let season = seasons.first(where: { $0.seasonNumber == viewed }) {
                seasonDetailBlock(season: season)
            }
        }
    }

    @ViewBuilder
    private func seasonDetailBlock(season: SeerrSeason) -> some View {
        let n = season.seasonNumber
        let episodes = seasonEpisodes[n]

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Text(seasonHeading(season: season))
                    .font(.title3)
                    .fontWeight(.semibold)
                // Informational, and it never gates anything: a season deleted server-side reports stale
                // availability, so every season stays requestable in the sheet whatever this says.
                if let status = seasonStatus(season) {
                    Label(status.seasonLabelKey, systemImage: status.systemImage)
                        .font(.caption)
                        .foregroundStyle(status.color)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4)

            // Same box as the series overview above: a season synopsis is regularly longer than the
            // three lines a plain Text could show, so it gets the identical focusable / tappable
            // full-text overlay instead of a truncation the user cannot open.
            if let overview = season.overview, !overview.isEmpty {
                ExpandableTextBox(text: overview)
                    .padding(.horizontal, 4)
            }

            if loadingSeasons.contains(n) && (episodes?.isEmpty ?? true) {
                HStack {
                    NexusLoader(.inline)
                    Spacer()
                }
                // Reserve the height the card row will actually take, so the swap from spinner to cards doesn't jump.
                .frame(height: SeerrEpisodeCard.size(
                    compact: hSizeClass == .compact,
                    cardScale: dependencies.appearancePreferences.cardScale
                ).height + (hSizeClass == .compact ? 58 : 40))
                .padding(.horizontal, 20)
            } else if let episodes, !episodes.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: hSizeClass == .compact ? metrics.itemSpacing : 24) {
                        ForEach(episodes) { ep in
                            FocusableCard(action: {}) { focused in
                                SeerrEpisodeCard(episode: ep, isFocused: focused)
                            }
                            .id("\(n)-\(ep.episodeNumber)")
                        }
                    }
                    .padding(.horizontal, 20)
                    // Room for the focused card's scale (1.04) + drop shadow (radius 14, y 6) the ScrollView would otherwise clip.
                    .padding(.top, 16)
                    .padding(.bottom, 24)
                }
                .focusSectionCompat()
            } else if !loadingSeasons.contains(n) {
                Text("catalog.seasons.noEpisodes")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 20)
            }
        }
        .padding(.top, 4)
    }

    private func seasonHeading(season: SeerrSeason) -> String {
        let label = String(localized: "catalog.season", defaultValue: "Season")
        if let name = season.name, !name.isEmpty, name != "\(label) \(season.seasonNumber)" {
            return "\(label) \(season.seasonNumber) · \(name)"
        }
        return "\(label) \(season.seasonNumber)"
    }

    private func selectSeasonForViewing(_ season: SeerrSeason) {
        let n = season.seasonNumber
        viewedSeasonNumber = n
        guard seasonEpisodes[n] == nil, !loadingSeasons.contains(n) else { return }
        Task { await loadSeasonEpisodes(seasonNumber: n) }
    }

    private func loadSeasonEpisodes(seasonNumber: Int) async {
        guard let tvID = tvDetail?.id else { return }
        loadingSeasons.insert(seasonNumber)
        defer { loadingSeasons.remove(seasonNumber) }
        do {
            let detail = try await dependencies.seerrMediaService.tvSeasonDetail(
                tmdbID: tvID,
                seasonNumber: seasonNumber
            )
            seasonEpisodes[seasonNumber] = detail.episodes ?? []
        } catch {
            // Best-effort: leave the cache empty so "no episodes" renders; a banner would compete with the request-error label.
        }
    }

    // MARK: - Derived

    private var displayTitle: String {
        movieDetail?.title ?? tvDetail?.name ?? media.displayTitle
    }

    private var displayYear: String? {
        movieDetail?.displayYear ?? tvDetail?.displayYear ?? media.displayYear
    }

    private var overview: String? {
        movieDetail?.overview ?? tvDetail?.overview ?? media.overview
    }

    private var genres: [SeerrGenre] {
        movieDetail?.genres ?? tvDetail?.genres ?? []
    }

    private var backdropPath: String? {
        movieDetail?.backdropPath ?? tvDetail?.backdropPath ?? media.backdropPath
    }

    /// Same fetched-first order as `backdropPath`. Reading it off `media` alone left the hero blank for the whole visit when the screen was entered from My Requests, which navigates with a bare tmdb-id stub: the phone-portrait hero shows the poster ONLY, so the stub's nil poster was the entire hero.
    private var posterPath: String? {
        movieDetail?.posterPath ?? tvDetail?.posterPath ?? media.posterPath
    }

    private var mediaStatus: SeerrMediaStatus? { request.status }

    private var availableSeasons: [SeerrSeason]? {
        tvDetail?.seasons?.filter { $0.seasonNumber > 0 }
    }

    private var deviceRegion: String {
        Locale.current.region?.identifier ?? "US"
    }

    private var metadataRating: Double? {
        movieDetail?.voteAverage ?? tvDetail?.voteAverage ?? media.voteAverage
    }

    /// Runtime in minutes. Movies only; TV omits it in SP1.
    private var metadataRuntime: Int? {
        movieDetail?.runtime
    }

    private var metadataCertification: String? {
        movieDetail?.certification(region: deviceRegion)
            ?? tvDetail?.certification(region: deviceRegion)
    }

    private var castMembers: [CastMember] {
        let cast = movieDetail?.credits?.cast ?? tvDetail?.credits?.cast ?? []
        return cast.prefix(15).map { member in
            CastMember(
                id: "\(member.id)",
                name: member.name,
                role: member.character,
                imageURL: SeerrImageURL.profile(
                    path: member.profilePath,
                    size: .covering(metrics.castImageWidth)
                ),
                personID: member.id,
                jellyfinPersonID: nil
            )
        }
    }

    /// Flatrate providers for the device region, falling back to US then the first region; empty when none.
    private var regionWatchProviders: [SeerrWatchProvider] {
        let regions = movieDetail?.watchProviders ?? tvDetail?.watchProviders ?? []
        guard !regions.isEmpty else { return [] }
        let pick = regions.first { $0.iso31661 == deviceRegion }
            ?? regions.first { $0.iso31661 == "US" }
            ?? regions.first
        return pick?.flatrate ?? []
    }

    private func seasonStatus(_ season: SeerrSeason) -> SeerrMediaStatus? {
        request.seasonStatus(season.seasonNumber)
    }

    // MARK: - Actions

    private func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        Task { await loadRecommendations() }
        #if os(tvOS)
        Task { await loadScores() }
        #else
        Task { await loadRatings() }
        #endif

        await request.load()
        errorMessage = request.loadError
        // Default to the lowest real season (skip specials/season 0) synchronously so the episode block has content the instant loading ends.
        if let first = request.seasons.map(\.seasonNumber).min() {
            viewedSeasonNumber = first
            // Strictly lazy (one season up front). Fanning out one tvSeasonDetail per season fired 30+ parallel HTTP/2 streams at remote Jellyseerr, saturating the pool and starving TMDB artwork loads.
            Task { await loadSeasonEpisodes(seasonNumber: first) }
        }
    }

    private func loadRecommendations() async {
        // Titles the server already has are dropped: this row is the catalog, and what is on the
        // server belongs on its own detail page, not behind a request button (Vincent, 2026-08-17).
        // A wall of owned recommendations, or a failing endpoint, falls through to similar.
        recommendations = await SeerrLibraryDedupe.suggestions(
            service: dependencies.seerrMediaService, mediaType: media.mediaType, tmdbID: media.id)
    }

    private func loadRatings() async {
        // Nothing to draw, nothing to ask for (Sodalite#127). IMDb counts as a community score.
        let prefs = dependencies.appearancePreferences
        let wantsIMDb = prefs.showCommunityRating && media.mediaType == .movie
        guard prefs.showCriticRating || wantsIMDb else { return }
        // Best-effort: the endpoint 404s when Seerr found neither score, leave the badges absent then.
        guard let ratings = try? await dependencies.seerrMediaService.ratings(
            mediaType: media.mediaType, tmdbID: media.id
        ) else { return }
        if let score = ratings.rt?.criticsScore { rtCriticsScore = score }
        if let score = ratings.imdb?.criticsScore { imdbRating = score }
    }
}
