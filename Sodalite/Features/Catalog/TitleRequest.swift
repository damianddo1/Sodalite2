import Foundation

/// One title and the request for it: what Seerr says about it, what the library really has, and the ways
/// to ask for it, take that back or try again. Its page, the panel and the hold menus all go through here.
@MainActor @Observable
final class TitleRequest {
    struct Services {
        let media: SeerrMediaServiceProtocol
        let requests: SeerrRequestServiceProtocol
        let config: SeerrServiceConfigServiceProtocol
        let library: JellyfinItemServiceProtocol
        let store: RequestStore
        /// Who is signed in to Seerr, and to Jellyfin.
        let person: @MainActor () -> SeerrUser?
        let viewer: @MainActor () -> JellyfinUser?
    }

    /// Result of the Jellyfin library cross-check. .unknown degrades to trusting Seerr; never a false .absent.
    private enum Presence: Equatable { case unknown, present, absent }

    let title: RequestTitle
    /// The request in the making. It outlives the panel, so choices are kept when that is closed, and a
    /// new one takes its place once it was sent.
    private(set) var draft: SeerrRequestDraft
    private(set) var movie: SeerrMovieDetail?
    private(set) var show: SeerrTVDetail?
    private(set) var isLoading = false
    private(set) var hasLoaded = false
    var loadError: String?
    /// The title's own page in the library, once it has arrived there.
    private(set) var libraryItem: JellyfinItem?
    /// Something was sent from here.
    private(set) var didSend = false
    private(set) var isRemoving = false
    private(set) var isRetrying = false
    /// Why taking it back or trying again did not work.
    var actionError: String?

    /// Jellyfin ground-truth reconcile of Seerr's cached availability. Seerr's mediaInfo.status stays "available" after a Radarr/Sonarr deletion until its ~6h availability-sync runs; Sodalite is the Jellyfin client, so it cross-checks the library directly and overrides stale "available" with .deleted. .unknown = trust Seerr (no Jellyfin user, lookup failed, or Seerr never claimed availability).
    private var presence = Presence.unknown
    /// Per-season episode-file presence in Jellyfin (seasonNumber -> hasFiles); nil until the reconcile runs for a present series. A Seerr-available season absent here (or false) was deleted server-side.
    private var seasonHasFiles: [Int: Bool]?
    /// Shown from the moment something was sent or taken back until Seerr's own word on it is in.
    private var justChanged: SeerrMediaStatus??
    @ObservationIgnored private let services: Services
    @ObservationIgnored private var loading: Task<Void, Never>?

    init(_ title: RequestTitle, services: Services) {
        self.title = title
        self.services = services
        draft = SeerrRequestDraft(mediaType: title.key.type, tmdbID: title.key.tmdbID)
    }

    convenience init(_ title: RequestTitle, _ dependencies: DependencyContainer, _ appState: AppState) {
        self.init(title, services: Services(
            media: dependencies.seerrMediaService, requests: dependencies.seerrRequestService,
            config: dependencies.seerrServiceConfigService, library: dependencies.jellyfinItemService,
            store: dependencies.requestStore, person: { [weak appState] in appState?.activeSeerrUser },
            viewer: { [weak appState] in appState?.activeUser }))
    }

    // MARK: - Where it stands

    var name: String { movie?.title ?? show?.name ?? title.name }
    var year: String? { movie?.displayYear ?? show?.displayYear ?? title.year }

    private var info: SeerrMediaInfo? { movie?.mediaInfo ?? show?.mediaInfo }
    private var isInHand: Bool { movie != nil || show != nil }

    /// What to show for the title. Before Seerr has answered, what its card already said.
    var status: SeerrMediaStatus? {
        if let justChanged { return justChanged }
        guard isInHand else { return services.store.status(of: title) }
        let seerr = info?.displayStatus
        // Jellyfin ground truth: the whole title is gone, so override Seerr's stale "available" badge with .deleted.
        if seerr == .available || seerr == .partiallyAvailable, presence == .absent { return .deleted }
        return seerr
    }

    var state: RequestState { RequestState(status, downloads: info?.downloadStatus ?? []) }

    /// The specials are never asked for.
    var seasons: [SeerrSeason] { show?.seasons?.filter { $0.seasonNumber > 0 } ?? [] }

    /// Informational status for the season, or nil if untracked. Never gates requesting (status is display-only); a deleted/declined season must still be re-requestable.
    /// Layers Seerr's cached status with the Jellyfin ground-truth override: a stale "available" is downgraded to .deleted when the season's episode files are actually gone from the library.
    func seasonStatus(_ number: Int) -> SeerrMediaStatus? {
        let seerr = SeerrSeasonStatusResolver.status(seasonNumber: number, mediaInfo: show?.mediaInfo)
        if seerr == .available || seerr == .partiallyAvailable {
            if presence == .absent { return .deleted }
            if let seasonHasFiles, seasonHasFiles[number] != true { return .deleted }
        }
        return seerr
    }

    /// Whether the show has seasons that are neither there nor on their way.
    var hasMissingSeasons: Bool {
        seasons.contains { SeerrRequestDraft.isWorthRequesting(seasonStatus($0.seasonNumber)) }
    }

    /// Open requests on the currently loaded detail; drives both the cancel action's visibility and what it deletes.
    var openRequests: [SeerrRequest] { (info?.requests ?? []).filter(\.isOpen) }

    /// The ones this person may take back: their own, or all for somebody who manages requests.
    var removable: [SeerrRequest] {
        guard let person = services.person() else { return [] }
        return openRequests.filter { person.canManageRequests || $0.requestedBy?.id == person.id }
    }

    /// Requests whose Radarr/Sonarr handover failed. Jellyseerr keeps no reason for it, the cause is only in its server log, so the page can say what happened and, for an admin, send them again.
    private var failedRequests: [SeerrRequest] { (info?.requests ?? []).filter { $0.status == .failed } }

    /// A failure behind a title that has since arrived is history.
    var hasFailed: Bool { !failedRequests.isEmpty && status != .available }

    /// `POST /request/{id}/retry` needs MANAGE_REQUESTS, the same right the admin queue is gated on.
    var canRetry: Bool { hasFailed && services.person()?.canManageRequests == true }

    // MARK: - Reading

    /// Asks Seerr, once however many ask for it. A failure leaves `loadError` and can be tried again.
    func load() async {
        if let loading { return await loading.value }
        guard !hasLoaded else { return }
        let task = Task { await read() }
        loading = task
        await task.value
        loading = nil
    }

    private func read() async {
        isLoading = true
        loadError = nil
        defer { isLoading = false }
        // Not waited for: it only feeds the optional choices.
        Task { await draft.options.load(service: services.config, mediaType: title.key.type) }
        do {
            try await fetch()
            hasLoaded = true
        } catch {
            loadError = ErrorText.user(for: error)
        }
    }

    private func fetch() async throws {
        switch title.key.type {
        case .movie: movie = try await services.media.movieDetail(tmdbID: title.key.tmdbID)
        case .tv: show = try await services.media.tvDetail(tmdbID: title.key.tmdbID)
        case .person, .unknown: return
        }
        justChanged = nil
        services.store.confirmed(title.key, status: info?.displayStatus)
        if let me = services.person()?.id, openRequests.contains(where: { $0.requestedBy?.id == me }) {
            services.store.noteMine([title.key])
        }
        Task { await reconcileAvailability() }
    }

    /// Light: replaces only the detail, and with it badges and buttons. A failure leaves them as they are
    /// until the next opening, which is not worth a word.
    func refresh() async { try? await fetch() }

    // MARK: - Asking

    /// Before the panel shows: the seasons to choose from, with the missing ones picked.
    func prepare() {
        if !seasons.isEmpty { draft.seed(seasons: seasons, status: seasonStatus) }
        // A failure from a previous attempt is history the moment the panel is opened again.
        draft.error = nil
    }

    /// Sends it, once. False when it failed, which `draft.error` puts into words, or was on its way already.
    @discardableResult
    func send() async -> Bool {
        let key = title.key, store = services.store, sending = draft
        guard sending.canSubmit, store.begin(key) else { return false }
        defer { store.end(key) }
        guard await sending.submit(service: services.requests) else {
            // Refused as a duplicate, most often: somebody else was quicker, and the button should say so.
            if isInHand { Task { await refresh() } }
            return false
        }
        let new: SeerrMediaStatus = status == .partiallyAvailable
            ? .partiallyAvailable : sending.sent?.status == .pendingApproval ? .pending : .processing
        justChanged = .some(new)
        didSend = true
        store.requested(key, status: new)
        let options = sending.options
        draft = SeerrRequestDraft(
            mediaType: key.type, tmdbID: key.tmdbID,
            options: SeerrRequestOptions(
                details: options.details, profileID: options.standardProfileID, rootFolder: options.standardRootFolder,
                implicit: options.implicit))
        announce()
        return true
    }

    /// My Requests and the admin queue hold their rows until told.
    private func announce() {
        NotificationCenter.default.post(name: .seerrRequestsDidChange, object: nil)
        Task { await refresh() }
    }

    /// Takes back every open request this person may. Seerr has the last word and may still refuse.
    @discardableResult
    func remove() async -> Bool {
        guard !isRemoving else { return false }
        isRemoving = true
        defer { isRemoving = false }
        actionError = nil
        let requests = removable, leavesOthers = openRequests.count > requests.count
        do {
            for request in requests {
                do {
                    try await services.requests.deleteRequest(requestID: request.id)
                } catch let error as APIError where error.isNotFound {
                    // Gone already, which is what was asked for.
                }
            }
        } catch {
            actionError = RequestFailure.text(for: error)
            await refresh()
            return false
        }
        if status == .partiallyAvailable || leavesOthers {
            announce()
        } else {
            justChanged = .some(nil)
            services.store.removed(title.key)
            announce()
        }
        return true
    }

    /// Re-sends every failed request; Jellyseerr flips each back to approved and hands it to Radarr/Sonarr again.
    func retry() async {
        guard !isRetrying else { return }
        isRetrying = true
        defer { isRetrying = false }
        actionError = nil
        do {
            for request in failedRequests { try await services.requests.retryRequest(requestID: request.id) }
        } catch {
            actionError = RequestFailure.text(for: error)
        }
        // Also after a partial failure: the requests already re-sent are approved now, and a second press on stale state would only earn a 409 for them.
        NotificationCenter.default.post(name: .seerrRequestsDidChange, object: nil)
        await refresh()
    }

    // MARK: - What the library has

    /// Cross-checks Seerr's cached availability against the Jellyfin library (the playability ground truth). Runs only when Seerr claims available/partially-available; degrades to .unknown (trust Seerr) on any lookup failure, never a false "deleted". For series it also builds the per-season episode-file map so individually deleted seasons surface even when the show is otherwise present.
    private func reconcileAvailability() async {
        guard let userID = services.viewer()?.id else { return }
        guard info?.status == .available || info?.status == .partiallyAvailable else { return }
        do {
            switch try await findInLibrary(userID: userID) {
            case .gone:
                presence = .absent
            case .unresolved:
                // Not proven gone: leave Seerr's own status standing.
                presence = .unknown
            case .found(let item) where title.key.type == .movie:
                // Present only if the matched item carries a real media source; a shell with no file counts as gone.
                let isThere = item.mediaSources?.isEmpty == false
                presence = isThere ? .present : .absent
                libraryItem = isThere ? item : nil
            case .found(let item):
                presence = .present
                libraryItem = item
                // childCount rides on the seasons endpoint's ChildCount field (seasonListFields, and it has to be that exact field); a season Jellyfin lists with zero episode files, or doesn't list at all, was deleted.
                let seasons = try await services.library.getSeasons(seriesID: item.id, userID: userID).items
                seasonHasFiles = seasons.reduce(into: [:]) { files, season in
                    if let number = season.indexNumber { files[number] = (season.childCount ?? 0) > 0 }
                }
            }
        } catch {
            presence = .unknown
        }
    }

    private enum LibraryLookup {
        case found(JellyfinItem)
        /// Proven deleted.
        case gone
        /// Not found, which is not the same as gone.
        case unresolved
    }

    /// Jellyseerr's own `jellyfinMediaId` first: it is an exact link, written by the scan that decided this title is available. A 404 on it is real proof the item is gone, which no provider-id guess can give, but only for a user who could see it (`seesWholeLibrary`): a restricted profile gets the same 404 for an item outside its reach.
    /// Only when Seerr carries no link (Overseerr, or an unmatched title) does it fall back to the id-verified title search.
    private func findInLibrary(userID: String) async throws -> LibraryLookup {
        if let linkedID = info?.jellyfinMediaId, !linkedID.isEmpty {
            do {
                return .found(try await services.library.getItemDetail(userID: userID, itemID: linkedID))
            } catch let error as APIError where error.isNotFound {
                return services.viewer()?.seesWholeLibrary == true ? .gone : .unresolved
            }
        }
        let match = try await services.library.findByProviderIDs(
            userID: userID,
            tmdbID: title.key.tmdbID,
            tvdbID: show?.externalIds?.tvdbId,
            imdbID: show?.externalIds?.imdbId ?? movie?.externalIds?.imdbId,
            includeItemTypes: [title.key.type == .movie ? .movie : .series],
            searchTerm: name
        )
        return match.map(LibraryLookup.found) ?? .unresolved
    }
}

extension TitleRequest {
    /// The line over the story: what stands in the way, or nil.
    func notice(_ appState: AppState) -> String? {
        guard appState.isSeerrConnected else { return String(localized: "request.needsSeerr") }
        if let error = actionError ?? (hasLoaded ? nil : loadError) { return error }
        switch state {
        case .failed: return String(localized: "request.failed")
        case .inLibrary: return RequestState.inLibrary.title
        case .request where appState.activeSeerrUser?.canRequest(title.key.type) == false:
            return String(localized: "request.error.notAllowed")
        default: return nil
        }
    }
}
