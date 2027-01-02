import SwiftUI

/// What the discovery service adds to a title page that is already complete from Jellyfin: ratings,
/// photos and credits, similar titles. Each part arrives when it arrives, or never.
@MainActor @Observable
final class TitleExtras {
    private var title: DiscoveryTitle?
    private var similar: DiscoveryShelf?
    /// What the page shows of them. Taken over only while nothing on screen would move.
    private(set) var shownTitle: DiscoveryTitle?
    private(set) var shownSimilar: DiscoveryShelf?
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

    var hasAllScores: Bool { title?.item.imdb?.score != nil && title?.item.critics != nil }
    var hasSimilar: Bool { similar != nil }

    /// Moves on with every answer.
    var arrived: Int { (title == nil ? 0 : 1) + (similar == nil ? 0 : 2) }

    /// At the top of the page every row is below the screen, and from the people the similar titles
    /// still are. Anywhere else an answer waits, so nothing moves under the focus.
    func takeOver(isAtTop: Bool, isInPeople: Bool) {
        if isAtTop, let title { shownTitle = title }
        if isAtTop || isInPeople, let similar, similar !== shownSimilar { shownSimilar = similar }
    }
}

extension View {
    /// Loads a title's extras and puts each on the page when that disturbs nothing.
    func loadsTitleExtras(_ extras: TitleExtras, key: String?, isDeep: Bool, isInPeople: Bool) -> some View {
        modifier(TitleExtrasLoader(extras: extras, key: key, isDeep: isDeep, isInPeople: isInPeople))
    }
}

private struct TitleExtrasLoader: ViewModifier {
    let extras: TitleExtras
    let key: String?
    let isDeep: Bool
    let isInPeople: Bool

    private struct Moment: Equatable {
        let arrived: Int
        let isDeep: Bool
        let isInPeople: Bool
    }

    @Environment(\.dependencies) private var dependencies
    @Environment(\.appState) private var appState

    func body(content: Content) -> some View {
        content
            .task(id: key) {
                await extras.load(key, from: dependencies.discoveryStore, for: appState.cacheIdentity)
            }
            .onChange(of: Moment(arrived: extras.arrived, isDeep: isDeep, isInPeople: isInPeople), initial: true) {
                extras.takeOver(isAtTop: !isDeep, isInPeople: isInPeople)
            }
    }
}

/// The scores in the line at the top of a title page.
struct TitleScores: Equatable {
    var imdb: Double?
    var tomatoes: Int?
    var letterboxd: Double?
    var metacritic: Int?
    /// The server's own score, whose source it does not name. Only where IMDb is not known.
    var star: Double?

    /// `title` is the service's full answer, which alone has the Letterboxd and Metacritic scores.
    static func resolve(
        discovery: DiscoveryItem?, title: DiscoveryTitle? = nil, item: JellyfinItem?, external: ExternalRatings?, isWaiting: Bool,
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
            scores.letterboxd = positive(title?.letterboxd?.score).flatMap { $0 <= 5 ? $0 : nil }
        }
        if showsCritics {
            scores.tomatoes = percent(discovery?.critics) ?? percent(item?.criticRating) ?? external?.rottenTomatoes
            scores.metacritic = percent(title?.metacritic)
        }
        return scores
    }

    /// The same line with less in it, for a page it is too long for. The last score goes first.
    var shortened: [TitleScores] {
        var all = [self], next = self
        if next.metacritic != nil {
            next.metacritic = nil
            all.append(next)
        }
        if next.letterboxd != nil {
            next.letterboxd = nil
            all.append(next)
        }
        return all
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

    /// Up to three genres, or nil while they may still come. The service's where Jellyfin has none.
    static func genres(of item: [String]?, discovery: [String]?, isSettled: Bool) -> [String]? {
        let known = [item, discovery].lazy
            .map { ($0 ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } }
            .first { !$0.isEmpty }
        return known.map { Array($0.prefix(3)) } ?? (isSettled ? [] : nil)
    }
}
