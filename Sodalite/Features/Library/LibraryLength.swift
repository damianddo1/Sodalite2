import Foundation

/// How long a film may be. Jellyfin has no such parameter, so the grid reads the narrowed list once
/// and sorts out the rest itself (see `LengthFilteredList`).
enum LibraryLength: String, CaseIterable, Hashable, Sendable {
    case under90
    case from90To120
    case over120

    private static let minute: Int64 = 60 * 10_000_000

    /// A film without a known length is in none of them.
    func contains(_ ticks: Int64?) -> Bool {
        guard let ticks, ticks > 0 else { return false }
        return switch self {
        case .under90: ticks < 90 * Self.minute
        case .from90To120: ticks >= 90 * Self.minute && ticks <= 120 * Self.minute
        case .over120: ticks > 120 * Self.minute
        }
    }

    var title: String {
        switch self {
        case .under90: String(localized: "library.length.under90")
        case .from90To120: String(localized: "library.length.from90To120")
        case .over120: String(localized: "library.length.over120")
        }
    }
}

/// The titles of one length, in the server's order. The list is asked for in one go, with every
/// other filter already applied by the server, and handed to the grid in the pages it wants.
@MainActor
final class LengthFilteredList {
    typealias Fetch = @MainActor @Sendable () async throws -> [JellyfinItem]

    /// The same ceiling the streaming tiles read a whole library with.
    static let mostTitles = 10_000

    private let length: LibraryLength
    private let fetch: Fetch
    private var running: Task<[JellyfinItem], Error>?

    init(length: LibraryLength, fetch: @escaping Fetch) {
        self.length = length
        self.fetch = fetch
    }

    /// The first page always asks anew: that is how the grid picks up a title just watched.
    func page(start: Int, limit: Int) async throws -> JellyfinItemsResponse {
        let items = try await all(anew: start == 0)
        let page = start < items.count ? Array(items[start..<min(items.count, start + limit)]) : []
        return JellyfinItemsResponse(items: page, totalRecordCount: items.count)
    }

    /// Answers the letter strip's count queries, which the server could only answer for the whole list.
    func count(for query: ItemQuery) async throws -> Int {
        let names = try await all(anew: false).map { Self.folded($0.sortName ?? $0.name) }
        if let bound = query.nameLessThan { return names.count { $0 < bound } }
        if let bound = query.nameStartsWithOrGreater { return names.count { $0 >= bound } }
        return names.count
    }

    private static func folded(_ name: String) -> String {
        name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    private func all(anew: Bool) async throws -> [JellyfinItem] {
        if !anew, let running { return try await running.value }
        let task = Task { [fetch, length] in
            try await fetch().filter { length.contains($0.runTimeTicks) }
        }
        running = task
        do {
            return try await task.value
        } catch {
            if running == task { running = nil }
            throw error
        }
    }
}
