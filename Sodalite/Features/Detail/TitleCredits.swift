import Foundation

/// The people of a title in the order the Cast & Crew row shows them: who directed (or created) it,
/// who wrote it, who is in it.
nonisolated struct CreditGroup: Identifiable, Equatable, Sendable {
    enum Kind: String, Sendable {
        case creators, directors, writers, cast
    }

    let kind: Kind
    var people: [CreditPerson]
    var id: Kind { kind }
}

nonisolated struct CreditPerson: Identifiable, Equatable, Sendable {
    /// Its place in the row, so somebody who directed and acted has two cards of their own.
    let id: String
    let name: String
    /// The character, or the credit where it says more than the group does (Screenplay, Novel).
    let role: String?
    /// Best first. The TMDB ones are public addresses and never get the Jellyfin sign-in.
    let photos: [URL]
    let tmdbID: Int?
    let jellyfinID: String?
}

enum TitleCredits {
    /// As many as anyone scrolls through; a long-running show can bring hundreds.
    static let castLimit = 30
    #if os(tvOS)
    static let photoWidth = Int(CreditCardSize.photo.width * 2)
    #else
    /// The widest poster card of an iPhone, at three pixels a point.
    static let photoWidth = 426
    #endif

    /// One person before they have a place in the row.
    private struct Entry {
        var name: String
        var role: String?
        var photos: [URL]
        var tmdbID: Int?
        var jellyfinID: String?
    }

    /// The service's names where it has any, Jellyfin's own people for each half it does not. Its
    /// people also lend their photo and their library id to the same name in the service's list.
    static func groups(
        crew: [DiscoveryCredit], cast: [DiscoveryCredit], people: [PersonInfo], isSeries: Bool,
        photo: (PersonInfo) -> URL?
    ) -> [CreditGroup] {
        let byName = Dictionary(people.map { (folded($0.name), $0) }) { first, second in
            first.primaryImageTag == nil ? second : first
        }

        func entry(_ credit: DiscoveryCredit, role: String?) -> Entry {
            let match = byName[folded(credit.name)]
            let photos = [SeerrImageURL.profile(path: credit.photo, size: .h632), match.flatMap(photo)]
            return Entry(name: credit.name, role: role, photos: photos.compactMap { $0 },
                         tmdbID: credit.id, jellyfinID: match?.id)
        }
        func entry(_ person: PersonInfo, isCast: Bool) -> Entry {
            var role = person.role?.trimmingCharacters(in: .whitespacesAndNewlines)
            // Jellyfin repeats the group's own name as the role of many crew members.
            if !isCast, let text = role, ["director", "writer", "creator"].contains(text.lowercased()) { role = nil }
            return Entry(name: person.name, role: role, photos: [photo(person)].compactMap { $0 },
                         tmdbID: nil, jellyfinID: person.id)
        }

        var makers: [CreditGroup.Kind: [Entry]] = [:]
        let knownCrew = crew.filter { kind(ofRole: $0.role) != nil }
        if knownCrew.isEmpty {
            for person in people {
                if let kind = kind(ofRole: person.type) { makers[kind, default: []].append(entry(person, isCast: false)) }
            }
        } else {
            for credit in knownCrew {
                if let kind = kind(ofRole: credit.role) { makers[kind, default: []].append(entry(credit, role: credit.job)) }
            }
        }
        let players = cast.isEmpty
            ? people.filter { $0.type == "Actor" }.map { entry($0, isCast: true) }
                + people.filter { $0.type == "GuestStar" }.map { entry($0, isCast: true) }
            : cast.map { entry($0, role: $0.role) }

        // A show leads with whoever created it, and with its directors only where nobody is named.
        let leads: CreditGroup.Kind = isSeries && !(makers[.creators] ?? []).isEmpty ? .creators : .directors
        var result: [CreditGroup] = []
        func add(_ kind: CreditGroup.Kind, _ entries: [Entry]) {
            let merged = merge(entries)
            guard !merged.isEmpty else { return }
            result.append(CreditGroup(kind: kind, people: merged.enumerated().map { index, entry in
                CreditPerson(id: "\(kind.rawValue)-\(index)", name: entry.name, role: entry.role,
                             photos: entry.photos, tmdbID: entry.tmdbID, jellyfinID: entry.jellyfinID)
            }))
        }
        add(leads, makers[leads] ?? [])
        let leading = Set((makers[leads] ?? []).map { folded($0.name) })
        add(.writers, (makers[.writers] ?? []).filter { !leading.contains(folded($0.name)) })
        add(.cast, Array(players.prefix(castLimit)))
        return result
    }

    private static func kind(ofRole role: String?) -> CreditGroup.Kind? {
        switch role?.lowercased() {
        case "creator": .creators
        case "director": .directors
        case "writer": .writers
        default: nil
        }
    }

    /// The same person twice in one group is one card with both credits.
    private static func merge(_ entries: [Entry]) -> [Entry] {
        var merged: [Entry] = []
        for entry in entries {
            let same = merged.firstIndex { known in
                if let one = known.tmdbID, let two = entry.tmdbID { return one == two }
                return folded(known.name) == folded(entry.name)
            }
            guard let same else { merged.append(entry); continue }
            if let role = entry.role, !role.isEmpty {
                let known = merged[same].role ?? ""
                if known.isEmpty {
                    merged[same].role = role
                } else if known.range(of: role, options: .caseInsensitive) == nil {
                    merged[same].role = known + ", " + role
                }
            }
            merged[same].photos += entry.photos.filter { !merged[same].photos.contains($0) }
        }
        return merged
    }

    static func folded(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension CreditGroup.Kind {
    /// The group's name over several people, or over one.
    func label(count: Int) -> String {
        switch self {
        case .creators: count > 1 ? String(localized: "credits.creators") : String(localized: "credits.creator")
        case .directors: count > 1 ? String(localized: "credits.directors") : String(localized: "credits.director")
        case .writers: count > 1 ? String(localized: "credits.writers") : String(localized: "credits.writer")
        case .cast: String(localized: "credits.cast")
        }
    }
}

extension CreditPerson {
    /// The line under the name.
    func caption(in kind: CreditGroup.Kind) -> String? {
        let role = role.flatMap { $0.isEmpty ? nil : $0 }
        if kind == .cast { return role.map { String(localized: "credits.as \($0)") } }
        return role ?? kind.label(count: 1)
    }
}

extension CastMember {
    init(_ person: CreditPerson) {
        self.init(id: person.id, name: person.name, role: person.role, imageURL: person.photos.first,
                  personID: person.tmdbID, jellyfinPersonID: person.jellyfinID)
    }
}
