import Foundation

/// The groups of a search, in the order they stand on the page. An empty one is left out.
enum SearchGroup: Int, CaseIterable, Comparable {
    case library, people, about, outside

    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

/// Someone found by name, known to Jellyfin, to Seerr or to both.
struct SearchPerson: Identifiable, Equatable {
    let name: String
    var role: String?
    var jellyfinID: String?
    var imageTag: String?
    var serverID: String?
    var tmdbID: Int?
    var profilePath: String?

    var id: String { jellyfinID ?? tmdbID.map { "tmdb-\($0)" } ?? name }
}

/// A title the library does not have. Seerr's copy is used where there is one, since it can be asked for.
enum SearchOutsideTitle: Identifiable, Equatable {
    case discovery(DiscoveryEntry)
    case catalog(SeerrMedia)

    var id: String {
        switch self {
        case .discovery(let entry): entry.id
        case .catalog(let media): "catalog-\(media.stableKey)"
        }
    }

    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
}

struct SearchResults: Equatable {
    var library: [JellyfinItem] = []
    var people: [SearchPerson] = []
    var about: [DiscoveryEntry] = []
    var outside: [SearchOutsideTitle] = []

    var isEmpty: Bool { library.isEmpty && people.isEmpty && about.isEmpty && outside.isEmpty }

    /// `newer`, as far as it can be shown without moving anything while focus is in `focused`. That
    /// group and the ones above it only grow at their end, and one that was not there stays away. What
    /// is held back comes once focus has left the results.
    func settled(with newer: SearchResults, focused: SearchGroup?) -> SearchResults {
        guard let focused else { return newer }
        func settle<T, ID: Hashable>(_ group: SearchGroup, _ shown: [T], _ new: [T], id: (T) -> ID) -> [T] {
            if group > focused { return new }
            if shown.isEmpty { return [] }
            let known = Set(shown.map(id))
            return shown + new.filter { !known.contains(id($0)) }
        }
        return SearchResults(
            library: settle(.library, library, newer.library, id: \.originKey),
            people: settle(.people, people, newer.people, id: \.id),
            about: settle(.about, about, newer.about, id: \.id),
            outside: settle(.outside, outside, newer.outside, id: \.id)
        )
    }
}

/// How the answers of Jellyfin, the discovery service and Seerr become one list each.
enum SearchMerge {
    /// Letters and digits only, without case and accents.
    static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .split { !$0.isLetter && !$0.isNumber }
            .joined(separator: " ")
    }

    /// Nobody types the sign in the middle of a name: "spiderman" is Spider-Man and "walle" is WALL·E.
    private static func joined(_ folded: String) -> String { folded.filter { $0 != " " } }

    /// Jellyfin's titles and then the service's that Jellyfin did not find, such as those behind a
    /// typo. A title called exactly what was typed is always first, then those that begin with it.
    static func library(jellyfin: [JellyfinItem], service: [JellyfinItem], query: String) -> [JellyfinItem] {
        var ids = Set<String>(), numbers = Set<String>(), names = Set<String>()
        var merged: [JellyfinItem] = []
        func number(_ item: JellyfinItem) -> String? { item.tmdbID.map { "\(item.type)-\($0)" } }
        func name(_ item: JellyfinItem) -> String { "\(item.type)|\(folded(item.name))|\(item.productionYear ?? 0)" }
        func add(_ item: JellyfinItem) {
            merged.append(item)
            ids.insert(item.id)
            if let number = number(item) { numbers.insert(number) }
            names.insert(name(item))
        }
        // Jellyfin's own list is already free of doubles, two cuts of one film included.
        jellyfin.forEach(add)
        for item in service {
            guard !ids.contains(item.id), !(number(item).map(numbers.contains) ?? false), !names.contains(name(item))
            else { continue }
            add(item)
        }
        let asked = folded(query)
        func rank(_ item: JellyfinItem) -> Int {
            guard !asked.isEmpty else { return 4 }
            let name = folded(item.name)
            if name == asked { return 0 }
            if joined(name) == joined(asked) { return 1 }
            if name.hasPrefix(asked) { return 2 }
            return joined(name).hasPrefix(joined(asked)) ? 3 : 4
        }
        return merged.enumerated()
            .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
            .map(\.element)
    }

    /// The library's people first: their page has titles to play. The same person from Seerr adds
    /// the number and the portrait that Jellyfin may lack.
    static func people(library: [JellyfinItem], catalog: [SeerrPersonSearchResult]) -> [SearchPerson] {
        var people: [SearchPerson] = []
        for person in library where !people.contains(where: { $0.jellyfinID == person.id }) {
            people.append(SearchPerson(
                name: person.name, jellyfinID: person.id, imageTag: person.imageTags?.primary,
                serverID: person.serverID, tmdbID: person.tmdbID))
        }
        for person in catalog {
            let same = people.firstIndex { known in
                known.tmdbID == person.id || (known.tmdbID == nil && folded(known.name) == folded(person.name))
            }
            if let same {
                people[same].tmdbID = person.id
                people[same].profilePath = person.profilePath
                people[same].role = person.knownForSummary
            } else {
                people.append(SearchPerson(
                    name: person.name, role: person.knownForSummary, tmdbID: person.id, profilePath: person.profilePath))
            }
        }
        return people
    }

    static func outside(
        service: [DiscoveryEntry], catalog: [SeerrMedia], library: [JellyfinItem]
    ) -> [SearchOutsideTitle] {
        var catalog = SeerrLibraryDedupe.removing(catalog, matching: library)
        let owned = Set(library.compactMap { item in item.tmdbID.map { "\(item.type)-\($0)" } })
        var titles: [SearchOutsideTitle] = []
        for entry in service {
            guard let number = entry.item.tmdbID else {
                titles.append(.discovery(entry))
                continue
            }
            let isMovie = entry.item.type == .movie
            if owned.contains("\(isMovie ? ItemType.movie : .series)-\(number)") { continue }
            if let index = catalog.firstIndex(where: { $0.id == number && $0.mediaType == (isMovie ? .movie : .tv) }) {
                titles.append(.catalog(catalog.remove(at: index)))
            } else {
                titles.append(.discovery(entry))
            }
        }
        return titles + catalog.map { .catalog($0) }
    }
}

extension SearchPerson {
    /// Jellyfin's own picture where it has one, the catalog's otherwise.
    func portrait(_ images: JellyfinImageService, width: Int) -> URL? {
        if let jellyfinID, let imageTag {
            return images.personImageURL(personID: jellyfinID, tag: imageTag, serverID: serverID)
        }
        return SeerrImageURL.profile(path: profilePath, size: .covering(width))
    }
}
