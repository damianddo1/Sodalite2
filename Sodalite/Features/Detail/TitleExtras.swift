import Foundation

/// What the discovery service adds to a title page that is already complete from Jellyfin: ratings,
/// photos and credits, similar titles. Each part arrives when it arrives, or never.
@MainActor @Observable
final class TitleExtras {
    private(set) var title: DiscoveryTitle?
    private(set) var similar: DiscoveryShelf?
    /// Every question has its answer, so nothing more will come.
    private(set) var hasSettled = false
    @ObservationIgnored private var asked: String?
    @ObservationIgnored private var loading: Task<Void, Never>?

    /// Asks once per title. A page whose TMDB id arrives with the detail fetch asks then. The question
    /// runs on when the view that asked is rebuilt, which happens while a page opens.
    func load(_ key: String?, from store: DiscoveryStore, for identity: CacheIdentity?) async {
        guard let key, let identity else {
            hasSettled = true
            return
        }
        if asked != key {
            asked = key
            hasSettled = false
            loading = Task { await fetch(key, from: store, for: identity) }
        }
        await loading?.value
    }

    private func fetch(_ key: String, from store: DiscoveryStore, for identity: CacheIdentity) async {
        async let title = store.title(key, for: identity)
        async let similar = store.similar(key, for: identity)
        if let title = await title, asked == key { self.title = title }
        if let items = await similar, asked == key, !items.isEmpty {
            self.similar = DiscoveryShelf(id: "similar-\(key)", items: items, serverID: identity.serverID)
        }
        if asked == key { hasSettled = true }
    }
}

/// The scores in the line at the top of a title page.
struct TitleScores: Equatable {
    var imdb: Double?
    var tomatoes: Int?
    /// The server's own score, whose source it does not name. Only where IMDb is not known.
    var star: Double?

    static func resolve(
        discovery: DiscoveryItem?, item: JellyfinItem?, external: ExternalRatings?, isWaiting: Bool,
        showsCommunity: Bool, showsCritics: Bool
    ) -> TitleScores {
        func positive(_ value: Double?) -> Double? { value.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } }
        func percent(_ value: Double?) -> Int? {
            value.flatMap { $0.isFinite && (0...100).contains($0) ? Int($0.rounded()) : nil }
        }
        var scores = TitleScores()
        if showsCommunity {
            scores.imdb = positive(discovery?.imdb?.score) ?? positive(external?.imdb)
            if scores.imdb == nil, !isWaiting { scores.star = positive(item?.communityRating) }
        }
        if showsCritics {
            scores.tomatoes = percent(discovery?.critics) ?? percent(item?.criticRating) ?? external?.rottenTomatoes
        }
        return scores
    }
}

/// Year, rating and length, for the line under the poster.
enum TitleFacts {
    static func line(for item: JellyfinItem, discovery: DiscoveryItem?, seasons: String? = nil) -> [String] {
        var parts: [String] = []
        if let year = item.productionYear ?? discovery?.year { parts.append(String(year)) }
        if let rating = [item.officialRating, discovery?.certification].compactMap({ $0 }).first(where: { !$0.isEmpty }) {
            parts.append(rating)
        }
        if let seasons {
            parts.append(seasons)
        } else if item.type != .series {
            // A file the server could not read reports a length of zero.
            let known = item.runTimeTicks.flatMap { $0 > 0 ? $0 : nil }
            let ticks = known ?? discovery?.runtimeMinutes.map { Int64($0) * 60 * 10_000_000 } ?? 0
            if ticks > 0 { parts.append(ticks.ticksToDurationDisplay) }
        }
        return parts
    }
}
