import SwiftUI

struct SearchView: View {
    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @Environment(\.horizontalSizeClass) private var hSizeClass
    @Environment(\.shellPaysLeadingInset) private var shellPaysLeading
    @Environment(\.shellBarInset) private var shellBarInset
    @Environment(\.shellPage) private var shellPage
    private var metrics: LayoutMetrics { LayoutMetrics.current(hSizeClass) }
    /// The edge the section headings and their rows share with every other tab (Sodalite#140).
    private var leadingInset: CGFloat { metrics.rowLeading(shellPaysLeading: shellPaysLeading) }
    @State private var viewModel: SearchViewModel?
    @State private var prefetchTask: Task<Void, Never>?
    @State private var destination: Destination?
    @State private var recent: RecentSearches?
    #if os(tvOS)
    @State private var stage = ArtworkStage()
    @State private var isScrolled = false
    /// The screen's own margins, which the rows run through.
    @State private var margins = EdgeInsets()
    @Environment(\.shellBarScroll) private var shellBarScroll
    @Environment(\.shellLeadingSlot) private var shellLeadingSlot
    #endif
    /// Drives the iOS bar's Cancel button: the keyboard covers the tab bar, so without it Return was
    /// the only way out of the field (Sodalite#208).
    @State private var isSearchFieldEditing = false
    #if os(iOS)
    /// Where the iPhone's genres come from, as in Library.
    @State private var shelf = LibraryShelf()
    #endif

    private var seerrBrowsingEnabled: Bool {
        SeerrSurfacePolicy.browsingEnabled(
            appState: appState,
            appearance: dependencies.appearancePreferences
        )
    }

    /// One cover for all three result kinds. Stacking a `fullScreenCover` per kind is the shape
    /// where only the last one attached ever presents, and the older path dies without a warning.
    private enum Destination: Identifiable {
        case library(JellyfinItem)
        /// A result's Play: its detail page, straight into the player.
        case play(JellyfinItem, fromBeginning: Bool)
        case catalog(SeerrMedia)
        case person(PersonRoute)
        case discovery(DiscoveryEntry)
        case list(DiscoveryListRef)
        #if os(iOS)
        case grid(LibraryGridRef)
        #endif

        var id: String {
            switch self {
            case .library(let item): "library-\(item.id)"
            case .play(let item, let fromBeginning): "play-\(item.id)-\(fromBeginning)"
            case .catalog(let media): "catalog-\(media.stableKey)"
            case .person(let route): "person-\(route.id)"
            case .discovery(let entry): "discovery-\(entry.id)"
            case .list(let list): "list-\(list.id)"
            #if os(iOS)
            case .grid(let grid): "grid-\(grid.id)"
            #endif
            }
        }
    }

    var body: some View {
        ThemeNavigationStack {
            page
            #if os(tvOS)
            .environment(\.artworkStage, stage)
            #endif
            // Below the cover, so a detail page's own rows do not ask this host for a second one.
            .environment(\.playMediaItem, PlayMediaItemAction { item, fromBeginning in
                destination = .play(item, fromBeginning: fromBeginning)
            })
            // Full-screen cover (over the tab bar) instead of a push: the bar is never hidden/removed, so it is never re-templated gray on return (tvOS 26). See detailCover.
            .detailCover(item: $destination) { destination in
                switch destination {
                case .library(let item):
                    DetailRouterView(item: item)
                case .play(let item, let fromBeginning):
                    DetailRouterView(item: item, autoPlay: true, autoPlayFromBeginning: fromBeginning)
                case .catalog(let media):
                    CatalogDetailView(media: media)
                case .person(let route):
                    PersonDetailView(
                        personID: route.tmdbID,
                        jellyfinPersonID: route.jellyfinPersonID,
                        personName: route.name,
                        opensCatalog: true
                    )
                case .discovery(let entry):
                    DiscoveryDestination(entry: entry)
                case .list(let list):
                    DiscoveryGridView(list: list)
                #if os(iOS)
                case .grid(let grid):
                    LibraryGridPage(ref: grid)
                #endif
                }
            }
        }
        #if os(tvOS)
        // The bar's room as real padding, so the search starts below it. A safe-area inset outside
        // the stack never reaches the UIKit search, and the one ThemeNavigationStack gives its root
        // would only push the results down, so it is zeroed here.
        .environment(\.shellBarInset, 0)
        .padding(.top, shellBarInset)
        // UIKit cuts the results off in a straight line where the bar's room ends. Only once they are
        // scrolled: at rest the search field stands right there.
        .mask {
            VStack(spacing: 0) {
                Color.clear.frame(height: shellBarInset)
                LinearGradient(colors: [.black.opacity(isScrolled ? 0 : 1), .black], startPoint: .top, endPoint: .bottom)
                    .frame(height: 90)
                Color.black
            }
            .padding(.leading, -shellLeadingSlot)
            .ignoresSafeArea(edges: [.horizontal, .bottom])
            .animation(.easeOut(duration: 0.25), value: isScrolled)
        }
        .background {
            HomeBackdrop(
                stage: stage, heroURL: nil, isDeep: true,
                backdropURL: { dependencies.jellyfinImageService.backdropURL(for: $0, maxWidth: 960) },
                onLight: { shellBarScroll?.report($0) }
            )
            .padding(.leading, -shellLeadingSlot)
        }
        #endif
        .onAppear(perform: bootstrap)
        #if os(iOS)
        .onChange(of: appState.requestSearchFieldFocus) { _, _ in
            isSearchFieldEditing = true
        }
        .task(id: appState.wantsSearchField) {
            guard appState.wantsSearchField else { return }
            // The field takes the cursor only once it is on screen.
            try? await Task.sleep(for: .milliseconds(300))
            appState.wantsSearchField = false
            isSearchFieldEditing = true
        }
        #endif
        // Who takes part changed (Combine servers, a server muted or back): the next search uses it (Sodalite#85).
        .onChange(of: dependencies.sessionRegistry.participantsRevision) { _, _ in
            guard let vm = viewModel, let userID = appState.activeUser?.id else { return }
            vm.sources = dependencies.searchSources(activeUserID: userID)
        }
        // Reactive Seerr hookup: bootstrap captures the flag once, so hitting Search before restoreSession finishes the Seerr part would pin a nil service for the session. Re-sync on change keeps the catalog half live, and it follows the Catalog tab's visibility too (Sodalite#62).
        .onChange(of: seerrBrowsingEnabled) { _, enabled in
            viewModel?.seerrSearchService = enabled ? dependencies.seerrSearchService : nil
            // Re-run the active query so the Seerr half catches up without retyping.
            viewModel?.scheduleSearch()
        }
        .onChange(of: appState.activeUser?.id) { _, newValue in
            // Profile switch: drop the VM so .onAppear rebuilds for the new user (mirrors HomeView); keeping it pins the old userID into /Users/{id}/Items searches, 403ing the new token.
            viewModel = nil
            recent = nil
            guard newValue != nil else { return }
            bootstrap()
        }
        // Pre-warm the poster cache on results-change so first focus doesn't pay round-trip + decode. Bounded-concurrency prefetch so it doesn't starve foreground bandwidth.
        // One handler on a combined key: a search sets all three lists in one pass, and three
        // handlers started three prefetches of the same URLs (BRW-203).
        .onChange(of: searchPosterKey) { _, _ in
            prefetchSearchPosters()
        }
    }

    @ViewBuilder
    private var page: some View {
        #if os(iOS)
        if PhoneLayout.isOn {
            if let viewModel { phonePage(viewModel) }
        } else {
            widePage
        }
        #else
        widePage
        #endif
    }

    private var widePage: some View {
        VStack(spacing: 0) {
            #if os(tvOS)
            // SwiftUI's own search, not a UISearchContainerViewController in a representable: on
            // tvOS 26 the system keyboard cannot move inside a SwiftUI host. Its keys move through
            // focus guides of their own, and the host leaves layout guides out of what it hands
            // the focus engine, so every press failed and focus stayed on the first key, with the
            // linear and the grid layout alike (measured in the tvOS 26.5 simulator, also with a
            // bare container in a UIHostingController; tvOS 27 fixed it). `.searchable` is not
            // affected on either version.
            if let vm = viewModel {
                resultsArea(vm: vm)
                    .searchable(
                        text: Bindable(vm).query,
                        prompt: Text(String(localized: "search.placeholder", defaultValue: "Search"))
                    )
                    .autocorrectionDisabled()
                    .focusSection()
                    .onChange(of: vm.query) { _, _ in
                        vm.scheduleSearch()
                    }
            } else {
                NexusLoader(.page)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            #else
            searchBar

            if let vm = viewModel {
                resultsArea(vm: vm)
            } else {
                NexusLoader(.page)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            #endif
        }
        .reservesShellChrome()
    }

    #if os(iOS)
    private var genres: LibraryShelf.Row? { shelf.rows.first { $0.kind == .genres } }

    private func phonePage(_ vm: SearchViewModel) -> some View {
        let isStart = isBeforeTyping(vm)
        return PhoneSearchPage(
            vm: vm, recent: recent, isStart: isStart, hasStart: moods != nil || genres != nil,
            source: PhoneRowsSource(id: AnyHashable(isStart)) { dependencies, appState in
                let cards = RowCardMaker(dependencies: dependencies, userID: appState.activeUser?.id)
                guard isStart else {
                    return PhoneRowSet(
                        rows: SearchRows(results: vm.results, cards: cards).rows, revision: 0,
                        select: { row, card in select(card, in: row, vm) }, lookUp: lookUp,
                        menu: { card, row in menu(card, row, vm) })
                }
                // Read here, where they are drawn, since either may come late.
                let moods = moods
                let rows = [
                    moods.flatMap { shelf in shelf.row.map { cards.row(shelf, $0, showAllID: "showAll") } },
                    genres.map { cards.row($0, showAllID: "showAll") },
                ].compactMap(\.self)
                return PhoneRowSet(rows: rows, revision: 0, select: { row, card in
                    if let tile = moods?.row?.tiles.first(where: { $0.id == card.id }), row.id == moods?.id, let list = tile.rowId {
                        destination = .list(DiscoveryListRef(id: list, title: tile.title))
                    } else {
                        destination = .grid(.behind(.genres, tile: card.kind == .showAll ? nil : card.id, studios: []))
                    }
                }, lookUp: { _ in }, menu: { _, _ in nil })
            },
            isEditing: $isSearchFieldEditing)
        .task(id: appState.cacheIdentity) {
            let sources = dependencies.homeSources(activeUserID: appState.activeUser?.id ?? "")
            guard let identity = HomeViewModel.feedIdentity(sources: sources, active: appState.cacheIdentity) else { return }
            await shelf.restore(for: identity)
            // Library keeps these rows up to date; only someone who was never there has none.
            if !shelf.rows.contains(where: { $0.kind == .genres }) { await shelf.refresh(from: sources) }
        }
    }
    #endif

    private var searchPosterKey: [String] {
        guard let vm = viewModel else { return [] }
        let results = vm.results
        return results.library.map(\.originKey) + results.people.map(\.id) + results.about.map(\.id) + results.outside.map(\.id)
    }

    /// Hand current result poster URLs to `ImageCache.prefetch`; cached URLs are skipped, so only new posters pay network on each results-change.
    private func prefetchSearchPosters() {
        guard let vm = viewModel else { return }
        var urls: [URL] = []
        for item in vm.results.library {
            if let url = dependencies.jellyfinImageService.posterURL(for: item) {
                urls.append(url)
            }
        }
        urls += vm.results.people.compactMap { $0.portrait(dependencies.jellyfinImageService, width: metrics.castImageWidth) }
        let artwork = DiscoveryArtwork(images: dependencies.jellyfinImageService)
        urls += vm.results.about.compactMap(artwork.poster)
        for title in vm.results.outside {
            switch title {
            case .discovery(let entry):
                if let url = artwork.poster(entry) { urls.append(url) }
            case .catalog(let media):
                if let url = SeerrImageURL.poster(path: media.posterPath, size: .covering(ImageWidth.card)) { urls.append(url) }
            }
        }
        guard !urls.isEmpty else { return }
        let auth = ImageAuth.snapshot(dependencies.sessionRegistry)
        // The cancelled run releases its URL claims as it drains; waiting for it keeps the
        // replacement from skipping them (audit review R-BROWSE-1).
        let previous = prefetchTask
        previous?.cancel()
        prefetchTask = Task.detached(priority: .utility) {
            await previous?.value
            await ImageCache.prefetch(urls, auth: auth)
        }
    }

    #if !os(tvOS)
    /// Inline UIKit UITextField bar for iOS. tvOS uses `.searchable`, whose keyboard sits on the
    /// page, so its results stay visible while typing.
    @ViewBuilder
    private var searchBar: some View {
        if let vm = viewModel {
            HStack(spacing: 14) {
                HStack(spacing: 14) {
                    Image(systemName: "magnifyingglass")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    searchField(vm: vm)
                        .frame(maxWidth: .infinity, maxHeight: 42)
                        .onChange(of: vm.query) { _, _ in
                            vm.scheduleSearch()
                        }

                    if vm.isSearching {
                        NexusLoader(.inline)
                            .scaleEffect(0.8)
                    }
                }
                .padding(.horizontal, 26)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.Theme.restFill)
                )

                #if os(iOS)
                if isSearchFieldEditing {
                    // Only drops the keyboard: the field's own clear button already empties the query.
                    Button("common.cancel") {
                        isSearchFieldEditing = false
                    }
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                }
                #endif
            }
            .animation(.snappy, value: isSearchFieldEditing)
            .padding(.leading, metrics.screenLeading(shellPaysLeading: shellPaysLeading))
            .padding(.trailing, metrics.screenHInset)
            .padding(.top, 38)
            .padding(.bottom, 18)
        }
    }

    @ViewBuilder
    private func searchField(vm: SearchViewModel) -> some View {
        let placeholder = String(localized: "search.placeholder", defaultValue: "Search")
        #if os(iOS)
        SearchTextField(text: Bindable(vm).query, isEditing: $isSearchFieldEditing, placeholder: placeholder)
        #else
        SearchTextField(text: Bindable(vm).query, placeholder: placeholder)
        #endif
    }
    #endif

    @ViewBuilder
    private func resultsArea(vm: SearchViewModel) -> some View {
        let isEmpty = vm.results.isEmpty
        #if os(tvOS)
        // One scroll view for hits and empty states alike. Once the results host shows a scroll view,
        // UISearchController moves the field and keys into a container that scrolls with it, and when
        // the scroll view goes away again it lays the field out from the top of the screen, ignoring
        // the safe area: the field slid behind the top bar and the line above the keys (measured on an
        // Apple TV: field at y=0 instead of 157 after the hits gave way to an empty state).
        ScrollView(.vertical, showsIndicators: false) {
            if !isEmpty {
                resultsStack(vm: vm)
            } else if isBeforeTyping(vm), hasStartPage {
                SearchStartPage(
                    recent: recent, moods: moods, leadingInset: leadingInset, margins: margins,
                    onPick: { vm.query = $0 },
                    onOpenList: { destination = .list($0) }
                )
            } else {
                emptyState(vm: vm)
                    .containerRelativeFrame(.vertical)
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 20 } action: { _, scrolled in
            isScrolled = scrolled
        }
        .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { margins = $0 }
        .drivesShellBar()
        .background(SearchKeyboardFocuser(request: shellPage?.focusRequests ?? 0))
        #else
        if isEmpty {
            emptyState(vm: vm)
        } else {
            resultsView(vm: vm)
        }
        #endif
    }

    #if !os(tvOS)
    private func resultsView(vm: SearchViewModel) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            resultsStack(vm: vm)
        }
        // Scrolling the hits is the other way out of the keyboard, and it keeps the query.
        .scrollDismissesKeyboard(.immediately)
        .drivesShellBar()
    }
    #endif

    private func resultsStack(vm: SearchViewModel) -> some View {
        LazyVStack(alignment: .leading, spacing: 40) {
            #if os(tvOS)
            foundRows(vm: vm)
            #else
            // People sit between the title rows: what the library already owns stays on top.
            if !vm.results.library.isEmpty {
                librarySection(items: vm.results.library)
            }
            if !vm.results.people.isEmpty {
                peopleSection(people: vm.results.people)
            }
            if !vm.results.about.isEmpty {
                aboutSection(entries: vm.results.about)
            }
            if !vm.results.outside.isEmpty {
                outsideSection(titles: vm.results.outside)
            }
            #endif
            if vm.isSearching {
                HStack {
                    Spacer()
                    NexusLoader(.inline)
                    Spacer()
                }
                .padding(.vertical, 40)
            }
        }
        .padding(.vertical, 20)
    }

    private func isBeforeTyping(_ vm: SearchViewModel) -> Bool {
        vm.query.trimmingCharacters(in: .whitespaces).count < 2
    }

    /// Opening a result is what makes a search worth keeping.
    private func open(_ destination: Destination) {
        if let vm = viewModel { recent?.add(vm.query) }
        self.destination = destination
    }

    // MARK: - Rows on Apple TV and iPhone

    #if os(tvOS)
    private func foundRows(vm: SearchViewModel) -> some View {
        let cards = RowCardMaker(dependencies: dependencies, userID: appState.activeUser?.id)
        return EmbeddedCardRows(
            rows: SearchRows(results: vm.results, cards: cards).rows, stage: stage, safeArea: margins,
            select: { row, card in select(card, in: row, vm) },
            near: lookUp,
            menu: { card, row in menu(card, row, vm) },
            play: play,
            entered: { row in
                // Late answers leave the group the focus is in in peace.
                let group = row.flatMap(SearchRows.group)
                for other in SearchGroup.allCases where other != group { vm.focusChanged(other, isInside: false) }
                if let group { vm.focusChanged(group, isInside: true) }
            })
    }
    #endif

    #if !os(macOS)
    private func select(_ card: RowCard, in row: CardRow, _ vm: SearchViewModel) {
        switch SearchRows.group(row.id) {
        case .library:
            if let item = card.item { open(.library(item)) }
        case .people:
            guard let person = vm.results.people.first(where: { $0.id == card.id }) else { return }
            open(.person(PersonRoute(
                tmdbID: person.tmdbID, jellyfinPersonID: person.jellyfinID, name: person.name)))
        case .about:
            if let entry = vm.results.about.first(where: { $0.id == card.id }) { open(.discovery(entry)) }
        case .outside:
            switch vm.results.outside.first(where: { $0.id == card.id }) {
            case .discovery(let entry): open(.discovery(entry))
            case .catalog(let media): open(.catalog(media))
            case nil: break
            }
        case nil: break
        }
    }

    /// The quality badges of the titles in the library.
    private func lookUp(_ row: CardRow) {
        guard let group = SearchRows.group(row.id), group == .library || group == .about,
              let userID = appState.activeUser?.id else { return }
        let items = row.cards.compactMap(\.item)
        Task { await dependencies.posterBadgeStore.enrich(userID: userID, items) }
    }

    private func menu(_ card: RowCard, _ row: CardRow, _ vm: SearchViewModel) -> GlassMenu? {
        guard card.hasMenu, let item = card.item else { return nil }
        var ways = RowCardMenu.Ways(open: { open(.library($0)) })
        if SearchRows.group(row.id) != .library { ways.open = { _ in select(card, in: row, vm) } }
        ways.play = { destination = .play($0, fromBeginning: $1) }
        return RowCardMenu.menu(for: item, dependencies, ways: ways)
    }

    #endif

    #if os(tvOS)
    /// The remote's Play button on a card. Music in the background keeps the button it already had.
    private func play(_ card: RowCard) -> (() -> Void)? {
        guard card.hasMenu, let item = card.item, PlayMediaItemAction.plays(item),
              dependencies.musicPlaybackCoordinator.currentItem == nil else { return nil }
        return { destination = .play(item, fromBeginning: false) }
    }
    #else
    private func librarySection(items: [JellyfinItem]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(icon: "house.fill", title: "search.section.library", tint: .accentColor)
                .padding(.leading, leadingInset)
                .padding(.trailing, 50)

            RowScrollView(leading: leadingInset, trailing: 50, vertical: metrics.rowVerticalPadding) {
                LazyHStack(spacing: 30) {
                    ForEach(items) { item in
                        FocusableCard(opensMenuOnHold: true) {
                            open(.library(item))
                        } content: { isFocused in
                            MediaCard(
                                item: item,
                                imageURL: dependencies.jellyfinImageService.imageURL(
                                    itemID: item.id,
                                    serverID: item.serverID,
                                    imageType: .primary,
                                    tag: item.imageTags?.primary,
                                    maxWidth: ImageWidth.card
                                ),
                                style: .poster,
                                isFocused: isFocused
                            )
                        }
                        .mediaContextMenu(for: item) { open(.library($0)) }
                    }
                }
                .enrichesPosterBadges(items)
            }
            // .focusSection() so vertical nav crosses row boundaries when geometry doesn't line up (right-side catalog card over a one-item library row); else up-press finds nothing overhead and dies.
            .focusSectionCompat()
        }
    }

    /// Reuses the cast strip, so the portraits, focus ring and tier sizing are the ones the detail
    /// pages already ship; only the heading is drawn here to match the neighbouring sections.
    private func peopleSection(people: [SearchPerson]) -> some View {
        let members = people.map { person in
            CastMember(
                id: "person-\(person.id)",
                name: person.name,
                role: person.role,
                imageURL: person.portrait(dependencies.jellyfinImageService, width: metrics.castImageWidth),
                personID: person.tmdbID,
                jellyfinPersonID: person.jellyfinID
            )
        }

        return VStack(alignment: .leading, spacing: 12) {
            sectionHeader(icon: "person.2.fill", title: "search.section.people", tint: .purple)
                .padding(.leading, leadingInset)
                .padding(.trailing, 50)

            MediaCastRow(title: nil, members: members, inset: leadingInset) { member in
                open(.person(PersonRoute(
                    tmdbID: member.personID, jellyfinPersonID: member.jellyfinPersonID, name: member.name)))
            }
        }
        .focusSectionCompat()
    }

    /// Titles in the library that are about what was typed, whatever they are called.
    private func aboutSection(entries: [DiscoveryEntry]) -> some View {
        let artwork = DiscoveryArtwork(images: dependencies.jellyfinImageService)
        return VStack(alignment: .leading, spacing: 12) {
            sectionHeader(icon: "sparkles", title: "search.section.about", tint: .accentColor)
                .padding(.leading, leadingInset)
                .padding(.trailing, 50)

            RowScrollView(leading: leadingInset, trailing: 50, vertical: metrics.rowVerticalPadding) {
                LazyHStack(spacing: 30) {
                    ForEach(entries) { entry in
                        DiscoveryCardButton(entry: entry, artwork: artwork) { open(.discovery($0)) }
                    }
                }
                .enrichesPosterBadges(entries.map(\.card))
            }
            .focusSectionCompat()
        }
    }

    private func outsideSection(titles: [SearchOutsideTitle]) -> some View {
        let artwork = DiscoveryArtwork(images: dependencies.jellyfinImageService)
        return VStack(alignment: .leading, spacing: 12) {
            sectionHeader(icon: "tray.and.arrow.down", title: "search.section.catalog", tint: .orange)
                .padding(.leading, leadingInset)
                .padding(.trailing, 50)

            RowScrollView(leading: leadingInset, trailing: 50, vertical: metrics.rowVerticalPadding) {
                LazyHStack(spacing: 30) {
                    // Keyed by kind and number: a film and a show can share a TMDB number
                    // (Audit 2026-09-25 BROWSE-8).
                    ForEach(titles) { title in
                        switch title {
                        case .discovery(let entry):
                            DiscoveryCardButton(entry: entry, artwork: artwork) { open(.discovery($0)) }
                        case .catalog(let media):
                            FocusableCard {
                                open(.catalog(media))
                            } content: { isFocused in
                                SeerrMediaCard(media: media, isFocused: isFocused)
                            }
                        }
                    }
                }
            }
            .focusSectionCompat()
        }
    }

    private func sectionHeader(icon: String, title: LocalizedStringKey, tint: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.headline)
                .foregroundStyle(tint)
            Text(title)
                .font(.title3)
                .fontWeight(.semibold)
        }
    }

    #endif

    @ViewBuilder
    private func emptyState(vm: SearchViewModel) -> some View {
        if vm.isSearching {
            NexusLoader(.page)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let errorMessage = vm.errorMessage {
            VStack(spacing: 12) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 48))
                    .foregroundStyle(.tint)
                Text(errorMessage)
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 500)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if vm.query.trimmingCharacters(in: .whitespaces).count < 2 {
            VStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 48))
                    .foregroundStyle(.secondary)
                Text("search.hint.startTyping")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                if !appState.isSeerrConnected {
                    Text("search.hint.connectSeerr")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 500)
                        .padding(.top, 8)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 12) {
                Image(systemName: "questionmark.circle")
                    .font(.system(size: 48))
                    .foregroundStyle(.secondary)
                Text("search.empty.noResults")
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    #if !os(macOS)
    /// Discover's mood tiles, the same shelf that page shows.
    private var moods: DiscoveryShelf? {
        dependencies.discoveryStore.screenPage(.discover, for: appState.cacheIdentity)?.rows
            .first { $0.row?.tiles.contains { $0.rowId != nil } == true }
    }

    private var hasStartPage: Bool { moods != nil || recent?.terms.isEmpty == false }
    #endif

    /// Whether the discovery service takes part.
    private var asksDiscovery: Bool {
        #if os(tvOS)
        true
        #elseif os(iOS)
        PhoneLayout.isOn
        #else
        false
        #endif
    }

    private func bootstrap() {
        guard let userID = appState.activeUser?.id else { return }
        let store = dependencies.discoveryStore
        if asksDiscovery, store.screenPage(.discover, for: appState.cacheIdentity) == nil {
            store.pageAppears(.discover, for: appState.cacheIdentity)
        }
        guard viewModel == nil else { return }
        let vm = SearchViewModel(
            itemService: dependencies.jellyfinItemService,
            seerrSearchService: seerrBrowsingEnabled ? dependencies.seerrSearchService : nil,
            userID: userID,
            sources: dependencies.searchSources(activeUserID: userID)
        )
        if let identity = appState.cacheIdentity {
            recent = RecentSearches(profile: ProfileKey(serverID: identity.serverID, userID: identity.userID))
            if asksDiscovery {
                vm.discovery = SearchViewModel.Discovery(
                    serverID: identity.serverID,
                    search: { await store.search($0, for: identity) },
                    copies: { await store.libraryCopies(of: $0, for: identity) }
                )
            }
        }
        viewModel = vm
    }
}

#if os(tvOS)
/// Hands focus to the search keyboard when a click on the top bar asks the page for it. SwiftUI has
/// no way to do that on tvOS (`searchFocused` is unavailable there) and the shell's focus reset only
/// reaches SwiftUI views, so a click on the Search tab left focus on the tab. This view sits in the
/// results, which `.searchable` hosts inside its UISearchContainerViewController, so the container
/// is up its responder chain.
private struct SearchKeyboardFocuser: UIViewRepresentable {
    let request: Int

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        guard context.coordinator.handled != request else { return }
        context.coordinator.handled = request
        DispatchQueue.main.async {
            var responder: UIResponder? = view
            while let current = responder, !(current is UISearchContainerViewController) {
                responder = current.next
            }
            guard let container = responder as? UISearchContainerViewController,
                  let system = UIFocusSystem.focusSystem(for: container) else { return }
            system.requestFocusUpdate(to: container.searchController)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(handled: request)
    }

    final class Coordinator {
        var handled: Int
        init(handled: Int) { self.handled = handled }
    }
}
#endif
