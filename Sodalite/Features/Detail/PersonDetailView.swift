import SwiftUI

/// Person page: photo, biography, the person's own library titles, then the TMDB filmography.
/// A filmography tap routes to Jellyfin detail when the library owns the title, else to Seerr
/// detail to request it. Without Seerr the page keeps its Jellyfin half (Sodalite#57).
struct PersonDetailView: View {
    /// TMDB id when the caller already knows it (Seerr cast); nil for Jellyfin cast, where the view
    /// model translates `jellyfinPersonID` first and the wait sits behind this view's own spinner.
    let personID: Int?
    let jellyfinPersonID: String?
    /// Shown in the header until the detail fetch lands; pass "" if unknown.
    let personName: String
    /// TMDB id of the title the tap came from. Only used to tell two same-named TMDB people apart
    /// when the person has to be resolved by name (Sodalite#143).
    let sourceTMDBID: Int?
    /// Opened from the Catalog, where a title the library lacks opens the page that can ask for it.
    let opensCatalog: Bool

    init(personID: Int?, jellyfinPersonID: String? = nil, personName: String, sourceTMDBID: Int? = nil, opensCatalog: Bool = false) {
        self.opensCatalog = opensCatalog
        self.personID = personID
        self.jellyfinPersonID = jellyfinPersonID
        self.personName = personName
        self.sourceTMDBID = sourceTMDBID
    }

    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @Environment(\.serverSession) private var serverSessionOverride
    /// The item's own server in a combined Home, the active one otherwise (Sodalite#85).
    private var session: ServerSession { .forDetail(serverSessionOverride, dependencies) }
    private var sessionUserID: String? { session.detailUserID(appState: appState) }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var hSizeClass

    @State private var viewModel: PersonDetailViewModel?

    @State private var navigateToJellyfinItem: JellyfinItem?
    @State private var navigateToSeerrMedia: SeerrMedia?
    #if os(iOS)
    @State private var phoneLight = PhoneTitleLight()
    #endif
    #if !os(macOS)
    /// The discovery service's answer. Without one the page is made from Jellyfin and Seerr.
    @State private var person: DiscoveryPerson?
    @State private var mine: DiscoveryShelf?
    @State private var others: DiscoveryShelf?
    @State private var navigateToDiscovery: DiscoveryEntry?
    #endif

    private var metrics: LayoutMetrics { LayoutMetrics.current(hSizeClass) }
    private var contentInset: CGFloat {
        #if os(tvOS)
        metrics.rowInset
        #else
        hSizeClass == .compact ? metrics.gridInset : 80
        #endif
    }

    /// Adaptive on every tier, the same definition the catalog grid uses: five fixed 220pt columns
    /// left a third of a 4K row empty, adaptive fills it (six 233pt columns on tvOS, measured), and
    /// an iPad in portrait still wraps to what it fits.
    private var columns: [GridItem] {
        [GridItem(
            .adaptive(minimum: metrics.gridColumnMinimum(
                cardScale: dependencies.appearancePreferences.cardScale)),
            spacing: metrics.gridSpacing
        )]
    }

    var body: some View {
        #if os(tvOS)
        page
            .ignoresSafeArea()
            .navigationDestination(item: $navigateToDiscovery) { entry in
                DiscoveryDestination(entry: entry)
                    .detailCoverPush()
            }
        #elseif os(iOS)
        page
            .navigationDestination(item: $navigateToDiscovery) { entry in
                DiscoveryDestination(entry: entry)
                    .detailCoverPush()
            }
        #else
        page
        #endif
    }

    private var page: some View {
        content
            .themedStaticBackground()
            .hidesShellTabBar()
        .navigationDestination(item: $navigateToJellyfinItem) { item in
            DetailRouterView(item: item)
                .detailCoverPush()
        }
        .navigationDestination(item: $navigateToSeerrMedia) { media in
            CatalogDetailView(media: media)
                .detailCoverPush()
        }
        .task { await bootstrap() }
    }

    @ViewBuilder
    private var content: some View {
        #if os(tvOS)
        if let person {
            discoveryContent(person)
        } else {
            ownContent
        }
        #elseif os(iOS)
        if PhoneLayout.isOn { phoneContent } else { ownContent }
        #else
        ownContent
        #endif
    }

    @ViewBuilder
    private var ownContent: some View {
        if let viewModel, !viewModel.isLoading {
            if let errorMessage = viewModel.errorMessage {
                errorState(message: errorMessage)
            } else {
                #if os(tvOS)
                fallbackContent(viewModel)
                #else
                loadedContent(viewModel)
                #endif
            }
        } else {
            #if os(tvOS)
            // Who it is stands at once, where the answer will leave it.
            PersonPage(
                facts: PersonFacts(name: personName, profile: nil, photo: libraryPhotoURL), isComplete: false
            ) { EmptyView() }
            #else
            // The name is all this view knows before the fetches land, and showing it makes the
            // push read as "this person is opening" rather than as a blank screen.
            VStack(spacing: 20) {
                ProgressView()
                if !personName.isEmpty {
                    Text(personName)
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            #endif
        }
    }

    #if !os(macOS)
    /// Nobody has asked Jellyfin which picture it has, so the tag is only a name for the cache.
    private var libraryPhotoURL: URL? {
        jellyfinPersonID.flatMap {
            dependencies.jellyfinImageService.imageURL(
                itemID: $0, serverID: session.server?.id, imageType: .primary, tag: "person", maxWidth: Self.photoWidth
            )
        }
    }

    private func facts(_ person: DiscoveryPerson) -> PersonFacts {
        var facts = PersonFacts(name: personName, person: person)
        // The library's own picture stands behind the public one, or in for it.
        if let libraryPhotoURL { facts.photos.append(libraryPhotoURL) }
        return facts
    }
    #endif

    #if os(iOS)
    // MARK: - iPhone page

    /// One page through all of it, so the photo and the color stand from the start.
    @ViewBuilder
    private var phoneContent: some View {
        if person == nil, let viewModel, !viewModel.isLoading, let message = viewModel.errorMessage {
            errorState(message: message)
        } else {
            PhonePersonPage(facts: phoneFacts, state: phoneLight) { space in
                if let person {
                    if let mine {
                        PhoneShelfRow(
                            title: Text("person.inLibrary"), shelf: mine, roles: Self.roles(person.inLibrary), space: space,
                            onSelect: open)
                    }
                    if let others {
                        PhoneShelfRow(
                            title: Text("person.alsoKnownFor"), shelf: others, roles: Self.roles(person.elsewhere),
                            space: space, onSelect: open)
                    }
                } else if let viewModel, !viewModel.isLoading {
                    phoneRows(viewModel, space)
                }
            }
        }
    }

    private var phoneFacts: PersonFacts {
        if let person { return facts(person) }
        guard let viewModel, !viewModel.isLoading, let profile = viewModel.profile else {
            return PersonFacts(name: personName, profile: nil, photo: libraryPhotoURL)
        }
        return PersonFacts(name: personName, profile: profile, photo: photoURL(profile))
    }

    /// From Jellyfin, and from Seerr where it is connected.
    @ViewBuilder
    private func phoneRows(_ viewModel: PersonDetailViewModel, _ space: PhonePageSpace) -> some View {
        let library = viewModel.library, open: (JellyfinItem) -> Void = { navigateToJellyfinItem = $0 }
        if !library.movies.isEmpty {
            PhoneLibraryRow(id: "movies", title: Text("person.library.movies"), items: library.movies, space: space, onSelect: open)
        }
        if !library.series.isEmpty {
            PhoneLibraryRow(id: "series", title: Text("person.library.series"), items: library.series, space: space, onSelect: open)
        }
        if !library.episodes.isEmpty {
            PhoneLibraryRow(
                id: "episodes", title: Text("person.library.episodes"), items: library.episodes, isWide: true, space: space,
                onSelect: open)
        }
        if case .loaded = viewModel.filmographyState, !viewModel.filmography.isEmpty {
            PhoneSeerrRow(
                id: "filmography", title: Text("person.filmography"), items: viewModel.filmography, space: space,
                onSelect: handleTap)
        }
    }
    #endif

    #if os(tvOS)
    @ViewBuilder
    private func pageRows(_ library: PersonLibraryResults) -> some View {
        let images = dependencies.jellyfinImageService
        if !library.movies.isEmpty {
            PersonLibraryRow(
                id: "person-movies", title: "person.library.movies", items: library.movies,
                imageURL: { images.posterURL(for: $0) }, onSelect: { navigateToJellyfinItem = $0 }
            )
        }
        if !library.series.isEmpty {
            PersonLibraryRow(
                id: "person-series", title: "person.library.series", items: library.series,
                imageURL: { images.posterURL(for: $0) }, onSelect: { navigateToJellyfinItem = $0 }
            )
        }
        if !library.episodes.isEmpty {
            PersonLibraryRow(
                id: "person-episodes", title: "person.library.episodes", items: library.episodes, style: .landscape,
                imageURL: { images.episodeThumbnailURL(for: $0) },
                fallbackURL: { images.parentBackdropURL(for: $0, maxWidth: ImageWidth.wideCard) },
                onSelect: { navigateToJellyfinItem = $0 }
            )
        }
    }

    private func discoveryContent(_ person: DiscoveryPerson) -> some View {
        PersonPage(facts: facts(person), isComplete: true) {
            if let mine {
                TitleSimilarRow(title: "person.inLibrary", shelf: mine, roles: Self.roles(person.inLibrary), onSelect: open)
            }
            if let others {
                TitleSimilarRow(title: "person.alsoKnownFor", shelf: others, roles: Self.roles(person.elsewhere), onSelect: open)
            }
        }
    }

    /// The same page from Jellyfin, and from Seerr where it is connected.
    private func fallbackContent(_ viewModel: PersonDetailViewModel) -> some View {
        PersonPage(
            facts: PersonFacts(name: personName, profile: viewModel.profile, photo: photoURL(viewModel.profile)),
            isComplete: true
        ) {
            pageRows(viewModel.library)
            if case .loaded = viewModel.filmographyState, !viewModel.filmography.isEmpty {
                SeerrHorizontalMediaRow(
                    title: "person.filmography", items: viewModel.filmography, onItemSelected: handleTap
                )
                .titlePageSection(.titles("person-filmography"))
            }
        }
    }
    #endif

    #if !os(macOS)
    private static func roles(_ works: [DiscoveryPerson.Work]) -> [String: String] {
        Dictionary(works.compactMap { work in work.role.map { (work.item.key, $0) } }, uniquingKeysWith: { first, _ in first })
    }

    private func open(_ entry: DiscoveryEntry) {
        if opensCatalog, appState.isSeerrConnected, !entry.item.isInLibrary, let id = entry.item.tmdbID {
            navigateToSeerrMedia = .stub(tmdbID: id, mediaType: entry.item.type == .movie ? .movie : .tv)
        } else {
            navigateToDiscovery = entry
        }
    }

    /// The service first, for as long as somebody would wait without wondering. After that the page
    /// is made from what is here, and stays that way: a late answer would move the row in use.
    private func askService(_ vm: PersonDetailViewModel) async {
        let answer = Task { () -> DiscoveryPerson? in
            guard let id = await vm.personTMDBID(
                tmdbID: personID, jellyfinPersonID: jellyfinPersonID, name: personName, sourceTMDBID: sourceTMDBID
            ) else { return nil }
            return await dependencies.discoveryStore.person(id, for: appState.cacheIdentity)
        }
        let limit = Task {
            try? await Task.sleep(for: .seconds(4))
            answer.cancel()
        }
        let found = await answer.value
        limit.cancel()
        guard let found, let serverID = appState.cacheIdentity?.serverID else { return }
        if !found.inLibrary.isEmpty {
            mine = DiscoveryShelf(id: "person-mine", items: found.inLibrary.map(\.item), serverID: serverID)
        }
        if !found.elsewhere.isEmpty {
            others = DiscoveryShelf(id: "person-others", items: found.elsewhere.map(\.item), serverID: serverID)
        }
        withAnimation(.easeOut(duration: 0.25)) { person = found }
    }
    #endif

    private func loadedContent(_ viewModel: PersonDetailViewModel) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                VStack(alignment: .leading, spacing: 32) {
                    header(viewModel.profile)

                    if let bio = viewModel.profile?.biography, !bio.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("person.biography")
                                .font(.title3)
                                .fontWeight(.semibold)
                            ExpandableTextBox(text: bio)
                        }
                    }
                }
                .padding(.horizontal, contentInset)

                // Outside the padded column: the rows carry the same inset themselves, so a
                // focused card can grow into the margin instead of being clipped by it.
                librarySections(viewModel.library)

                switch viewModel.filmographyState {
                case .loaded:
                    filmographySection(viewModel.filmography)
                        .padding(.horizontal, contentInset)
                case .unavailable(let message):
                    filmographyNotice(message)
                        .padding(.horizontal, contentInset)
                // With no Seerr there is no filmography to be missing, so the heading goes too
                // rather than reporting an empty one.
                case .hidden:
                    EmptyView()
                }
            }
            .padding(.vertical, hSizeClass == .compact ? 24 : 60)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func header(_ profile: PersonProfile?) -> some View {
        // Compact stacks the photo above the name so neither gets squeezed on a phone; wider tiers keep the side-by-side hero.
        let photoSide: CGFloat = hSizeClass == .compact ? 140 : 200
        let photo = AsyncCachedImage(url: photoURL(profile)) { image in
            image
                .resizable()
                .aspectRatio(contentMode: .fill)
        } placeholder: {
            ZStack {
                Circle().fill(.ultraThinMaterial)
                Text(initials(profile))
                    .font(.largeTitle)
                    .fontWeight(.semibold)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: photoSide, height: photoSide)
        .clipShape(Circle())

        let nameBlock = VStack(alignment: .leading, spacing: 8) {
            Text(displayName(profile))
                .font(.largeTitle)
                .fontWeight(.bold)

            if let dept = profile?.knownForDepartment, !dept.isEmpty {
                Text(verbatim: "\(String(localized: "person.knownFor", defaultValue: "Known for")): \(dept)")
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }
        }

        return Group {
            if hSizeClass == .compact {
                VStack(alignment: .leading, spacing: 16) {
                    photo
                    nameBlock
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(alignment: .top, spacing: 32) {
                    photo
                    nameBlock
                    Spacer(minLength: 0)
                }
            }
        }
    }

    /// The person's own titles, above the filmography because a title already in the library beats
    /// one that would have to be requested. Each row appears only when it has something to show.
    @ViewBuilder
    private func librarySections(_ library: PersonLibraryResults) -> some View {
        if !library.movies.isEmpty {
            HorizontalMediaRow(
                title: "person.library.movies",
                items: library.movies,
                imageURLProvider: { dependencies.jellyfinImageService.posterURL(for: $0) },
                onItemSelected: { navigateToJellyfinItem = $0 },
                inset: contentInset
            )
        }
        if !library.series.isEmpty {
            HorizontalMediaRow(
                title: "person.library.series",
                items: library.series,
                imageURLProvider: { dependencies.jellyfinImageService.posterURL(for: $0) },
                onItemSelected: { navigateToJellyfinItem = $0 },
                inset: contentInset
            )
        }
        if !library.episodes.isEmpty {
            HorizontalMediaRow(
                title: "person.library.episodes",
                items: library.episodes,
                imageURLProvider: { dependencies.jellyfinImageService.episodeThumbnailURL(for: $0) },
                fallbackURLProvider: {
                    dependencies.jellyfinImageService.parentBackdropURL(
                        for: $0, maxWidth: ImageWidth.wideCard)
                },
                onItemSelected: { navigateToJellyfinItem = $0 },
                cardStyle: .landscape,
                inset: contentInset
            )
        }
    }

    private func filmographySection(_ filmography: [SeerrMedia]) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("person.filmography")
                .font(.title3)
                .fontWeight(.semibold)

            if filmography.isEmpty {
                VStack(alignment: .leading, spacing: 16) {
                    Text("person.noTitles")
                        .foregroundStyle(.secondary)
                    Button {
                        dismiss()
                    } label: {
                        Text("common.back")
                            .padding(.horizontal, 24)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(SettingsTileButtonStyle())
                }
            } else {
                // .leading so a short last row keeps the left edge the rows above have.
                LazyVGrid(columns: columns, alignment: .leading, spacing: metrics.gridSpacing) {
                    // stableKey, not Identifiable's id: a filmography mixes
                    // movie and tv credits whose TMDB ids can collide.
                    ForEach(filmography, id: \.stableKey) { media in
                        FocusableCard(opensMenuOnHold: RequestMenu.isOffered(for: RequestTitle(media))) {
                            handleTap(media)
                        } content: { focused in
                            SeerrMediaCard(media: media, isFocused: focused)
                        }
                        .requestContextMenu(for: RequestTitle(media)) { handleTap(media) }
                    }
                }
            }
        }
    }

    /// Seerr is connected and still had nothing to give. Naming the reason keeps the page from
    /// reading like an app that cannot show a filmography at all (Sodalite#143).
    private func filmographyNotice(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("person.filmography")
                .font(.title3)
                .fontWeight(.semibold)
            Text(message)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func errorState(message: String) -> some View {
        VStack(spacing: 20) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text(message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 600)
            HStack(spacing: 16) {
                Button {
                    Task { await reload() }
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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, contentInset)
    }

    // MARK: - Derived

    private func displayName(_ profile: PersonProfile?) -> String {
        profile?.name ?? (personName.isEmpty ? " " : personName)
    }

    /// TMDB portrait when Seerr supplied the profile, else Jellyfin's own person image. The 140pt
    /// phone hero at 3x is the widest of the tiers, which is what `ImageWidth.avatar` is cut to.
    private func photoURL(_ profile: PersonProfile?) -> URL? {
        if let path = profile?.tmdbProfilePath {
            return SeerrImageURL.profile(path: path, size: .h632)
        }
        guard let id = profile?.jellyfinPersonID else { return nil }
        return dependencies.jellyfinImageService.personImageURL(
            personID: id, tag: profile?.jellyfinImageTag, maxWidth: Self.photoWidth, serverID: session.server?.id
        )
    }

    private static var photoWidth: Int {
        #if os(tvOS)
        760
        #elseif os(iOS)
        PhoneLayout.isOn ? 760 : ImageWidth.avatar
        #else
        ImageWidth.avatar
        #endif
    }

    private func initials(_ profile: PersonProfile?) -> String { displayName(profile).profileInitials }

    // MARK: - Actions

    private func bootstrap() async {
        guard viewModel == nil else { return }
        let vm = PersonDetailViewModel(
            itemService: session.itemService,
            mediaService: dependencies.seerrMediaService,
            searchService: dependencies.seerrSearchService,
            // Deliberately not tied to the Catalog tab: hiding it silently dropped the filmography, which read as a missing feature (Sodalite#143).
            isSeerrConnected: appState.isSeerrConnected,
            userID: sessionUserID
        )
        viewModel = vm
        #if !os(macOS)
        #if os(iOS)
        guard PhoneLayout.isOn else { return await reload() }
        #endif
        // On its own, since the view that asks is rebuilt while the page opens.
        await Task {
            await askService(vm)
            if person == nil { await reload() }
        }.value
        #else
        await reload()
        #endif
    }

    private func reload() async {
        await viewModel?.load(
            tmdbID: personID,
            jellyfinPersonID: jellyfinPersonID,
            name: personName,
            sourceTMDBID: sourceTMDBID
        )
    }

    /// Owned in Jellyfin routes to play; else to Seerr request. The library lookup runs only when Seerr marks the title available, so non-owned titles skip the query.
    private func handleTap(_ media: SeerrMedia) {
        Task {
            let status = media.mediaInfo?.status
            if status == .available || status == .partiallyAvailable,
               let userID = sessionUserID,
               let item = try? await session.itemService.findByTmdbID(
                   userID: userID, tmdbID: media.id, searchTerm: media.displayTitle
               ) {
                navigateToJellyfinItem = item
                return
            }
            navigateToSeerrMedia = media
        }
    }
}
