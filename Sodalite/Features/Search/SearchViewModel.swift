import Foundation
import Observation

@MainActor
@Observable
final class SearchViewModel {
    var query: String = ""
    private(set) var results = SearchResults()
    var jellyfinResults: [JellyfinItem] { results.library }
    var isSearching = false
    /// What was last searched for to the end. Until then nothing can be said to be missing.
    private(set) var answered: String?
    var errorMessage: String?

    private let itemService: JellyfinItemServiceProtocol
    /// `var` so SearchView can flip nil→service when Seerr connects after the search tab is already open; otherwise a cold-start tap pins the catalog half at nil for the session.
    var seerrSearchService: SeerrSearchServiceProtocol?
    private let userID: String
    /// Servers a search runs against, active first; one unless servers are combined (Sodalite#85).
    var sources: [SearchSource]
    /// How long a secondary server gets before a search leaves it out.
    var secondaryDeadline: Duration = .seconds(4)
    /// How long after the last letter a search goes out.
    static let pause: Duration = .milliseconds(300)
    /// Nil where there is no discovery service to ask.
    var discovery: Discovery?

    /// The discovery service's side of a search.
    struct Discovery {
        let serverID: String
        let search: @MainActor (String) async -> DiscoverySearch?
        /// The library's own copies of titles the service names, which know what was watched.
        let copies: @MainActor ([String]) async -> [JellyfinItem]?
    }

    /// The group focus is in; nil while it is in the keyboard.
    @ObservationIgnored private var focusedGroup: SearchGroup?
    /// Everything the answers so far add up to, of which `results` may still hold something back.
    @ObservationIgnored private var newest = SearchResults()
    private var searchTask: Task<Void, Never>?

    /// Monotonic in-flight search ID; only the run still matching `currentSearchID` may publish. `Task.isCancelled` alone is insufficient since network helpers swallow cancellation into `[]`, which would wipe a newer search's results.
    private var currentSearchID: UInt64 = 0

    init(
        itemService: JellyfinItemServiceProtocol,
        seerrSearchService: SeerrSearchServiceProtocol?,
        userID: String,
        sources: [SearchSource]? = nil
    ) {
        self.itemService = itemService
        self.seerrSearchService = seerrSearchService
        self.userID = userID
        self.sources = sources ?? [SearchSource(serverID: "", userID: userID, itemService: itemService, isActive: true)]
    }

    /// Debounced search; cancels the prior task so fast typing only runs the final query (saves bandwidth, avoids out-of-order results).
    func scheduleSearch() {
        searchTask?.cancel()

        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 2 else {
            // Bump the ID so in-flight tasks can't write; the cleared state owns the newest "search".
            currentSearchID &+= 1
            results = SearchResults()
            newest = results
            isSearching = false
            errorMessage = nil
            return
        }

        currentSearchID &+= 1
        let id = currentSearchID

        searchTask = Task { [weak self] in
            try? await Task.sleep(for: Self.pause)
            guard let self, !Task.isCancelled else { return }
            await self.runSearch(query: trimmed, id: id)
        }
    }

    /// Focus came into a group of results or left it. Between two groups it is in neither for a moment.
    func focusChanged(_ group: SearchGroup, isInside: Bool) {
        if isInside {
            focusedGroup = group
        } else if focusedGroup == group {
            focusedGroup = nil
            Task {
                try? await Task.sleep(for: .milliseconds(250))
                if focusedGroup == nil, results != newest { results = newest }
            }
        }
    }

    /// One source's answer to a search.
    private enum Part {
        case library(ServiceResult<JellyfinItem>)
        case people([JellyfinItem])
        case service(titles: [JellyfinItem], about: [DiscoveryEntry], outside: [DiscoveryEntry])
        case catalog(SeerrSearchOutcome)
    }

    /// Every source at once, each shown as it answers. The people and the catalog wait for a library
    /// answer, which stands above them.
    private func runSearch(query: String, id: UInt64) async {
        isSearching = true
        errorMessage = nil

        var library: ServiceResult<JellyfinItem>?
        var people: [JellyfinItem] = []
        var titles: [JellyfinItem]?
        var about: [DiscoveryEntry] = [], outside: [DiscoveryEntry] = []
        var catalog = SeerrSearchOutcome.none

        await withTaskGroup(of: Part.self) { group in
            group.addTask { .library(await self.searchJellyfin(query: query)) }
            group.addTask { .people(await self.searchPeople(query: query)) }
            group.addTask { .catalog(await self.searchSeerr(query: query)) }
            if let discovery { group.addTask { await self.searchService(discovery, query: query) } }

            for await part in group {
                // Only the latest search may show anything; a superseded one must not overwrite it.
                guard id == currentSearchID, !Task.isCancelled else { return group.cancelAll() }
                switch part {
                case .library(let answer): library = answer
                case .people(let found): people = found
                case .service(let found, let onSubject, let notOwned):
                    titles = found
                    about = onSubject
                    outside = notOwned
                case .catalog(let answer): catalog = answer
                }
                guard library != nil || titles != nil else { continue }
                let owned = SearchMerge.library(jellyfin: library?.items ?? [], service: titles ?? [], query: query)
                let shownIDs = Set(owned.map(\.id))
                newest = SearchResults(
                    library: owned,
                    people: SearchMerge.people(library: people, catalog: catalog.people),
                    about: about.filter { !shownIDs.contains($0.card.id) },
                    outside: SearchMerge.outside(service: outside, catalog: catalog.media, library: owned)
                )
                results = results.settled(with: newest, focused: focusedGroup)
            }
        }
        guard id == currentSearchID else { return }
        isSearching = false
        answered = query

        // Connection failure vs "no results": only the library's own failure counts, and only when nothing else was found either. Seerr and the service may be off on purpose.
        if library?.error != nil, newest.isEmpty {
            errorMessage = String(
                localized: "search.error.connection",
                defaultValue: "Couldn't reach your server. Check the connection and try again."
            )
        }
    }

    private func searchService(_ discovery: Discovery, query: String) async -> Part {
        guard let found = await discovery.search(query) else { return .service(titles: [], about: [], outside: []) }
        let owned = (found.titles + found.about).filter(\.isInLibrary)
        let ids = Array(Set(owned.compactMap(\.jellyfinID)))
        // The service has said enough to draw a card; its answer does not wait long for more.
        let copies = ids.isEmpty ? [] : await Deadline.race(.milliseconds(800)) { await discovery.copies(ids) } ?? nil
        let byID = Dictionary((copies ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func entry(_ item: DiscoveryItem) -> DiscoveryEntry {
            var entry = DiscoveryEntry(item, serverID: discovery.serverID)
            if let id = item.jellyfinID, var copy = byID[id] {
                copy.serverID = discovery.serverID
                entry.take(copy)
            }
            return entry
        }
        return .service(
            titles: found.titles.filter(\.isInLibrary).map { entry($0).card },
            about: found.about.filter(\.isInLibrary).map(entry),
            outside: found.outside.filter { !$0.isInLibrary }.map(entry)
        )
    }

    /// The active server's people. Without them there is still Seerr's list, so a failure is quiet.
    private func searchPeople(query: String) async -> [JellyfinItem] {
        guard let source = sources.first else { return [] }
        let found = (try? await source.itemService.searchPersons(userID: source.userID, name: query, limit: 12)) ?? []
        return found.map { person in
            var person = person
            if person.serverID == nil, !source.serverID.isEmpty { person.serverID = source.serverID }
            return person
        }
    }

    private struct ServiceResult<T> {
        let items: [T]
        let error: Error?
    }

    private func searchJellyfin(query: String) async -> ServiceResult<JellyfinItem> {
        let q = ItemQuery(
            includeItemTypes: [.movie, .series],
            sortBy: "SortName",
            sortOrder: "Ascending",
            limit: 30,
            searchTerm: query,
            fields: JellyfinEndpoint.homeRowFields
        )
        guard sources.count > 1 else {
            do {
                let resp = try await sources[0].itemService.getCollectionItems(userID: sources[0].userID, query: q)
                return ServiceResult(items: resp.items, error: nil)
            } catch {
                return ServiceResult(items: [], error: error)
            }
        }
        // Every server at once; a secondary that fails or misses the deadline is left out quietly,
        // only the active server's failure counts as "couldn't reach your server" (Sodalite#85).
        let deadline = secondaryDeadline
        var outcomes: [Int: Result<[JellyfinItem], Error>?] = [:]
        await withTaskGroup(of: (Int, Result<[JellyfinItem], Error>?).self) { group in
            for (index, source) in sources.enumerated() {
                let run: @MainActor @Sendable () async -> Result<[JellyfinItem], Error> = {
                    do { return .success(try await source.itemService.getCollectionItems(userID: source.userID, query: q).items) }
                    catch { return .failure(error) }
                }
                let isActive = source.isActive
                group.addTask {
                    (index, isActive ? await run() : await Deadline.race(deadline) { await run() })
                }
            }
            for await (index, result) in group { outcomes[index] = result }
        }
        var answered: [[JellyfinItem]] = []
        var activeError: Error?
        for (index, source) in sources.enumerated() {
            switch outcomes[index] ?? nil {
            case .success(let items)?:
                answered.append(items.map { item in
                    var stamped = item
                    if stamped.serverID == nil { stamped.serverID = source.serverID }
                    return stamped
                })
            case .failure(let error)?:
                if source.isActive { activeError = error }
            case nil:
                break
            }
        }
        let merged = HomeMerger.merge(answered, type: .allMovies, mergedContinueWatching: false)
        return ServiceResult(items: Array(merged.prefix(30)), error: answered.isEmpty ? activeError : nil)
    }

    /// Two lists rather than one `ServiceResult`: the same response feeds the catalog row and the people row.
    private struct SeerrSearchOutcome {
        let media: [SeerrMedia]
        let people: [SeerrPersonSearchResult]
        let error: Error?

        static let none = SeerrSearchOutcome(media: [], people: [], error: nil)
    }

    private func searchSeerr(query: String) async -> SeerrSearchOutcome {
        guard let service = seerrSearchService else { return .none }
        do {
            let result = try await service.search(query: query, page: 1)
            return SeerrSearchOutcome(media: result.media, people: result.people, error: nil)
        } catch {
            return SeerrSearchOutcome(media: [], people: [], error: error)
        }
    }
}
