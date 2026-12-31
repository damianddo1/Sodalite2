import Foundation

/// What was asked for or taken back in this session, for every card and button in the app. The lists
/// they come from learn of it minutes later.
@MainActor @Observable
final class RequestStore {
    private struct Known {
        /// Nil where nothing is asked for any more.
        let status: SeerrMediaStatus?
        let since: Date
    }

    /// Longer than any list takes to catch up.
    private static let lifetime: TimeInterval = 30 * 60

    private var known: [RequestTitle.Key: Known] = [:]
    /// On its way to Seerr. A title is never sent twice at once, from wherever it is asked for.
    @ObservationIgnored private var sending: Set<RequestTitle.Key> = []
    /// Asked for by the person signed in to Seerr, who may take it back.
    @ObservationIgnored private var mine: Set<RequestTitle.Key> = []
    @ObservationIgnored private let now: () -> Date

    init(now: @escaping () -> Date = Date.init) { self.now = now }

    /// `listed` is what the title's own list says. That it is in the library stands, whatever was asked for.
    func status(of key: RequestTitle.Key, listed: SeerrMediaStatus?) -> SeerrMediaStatus? {
        guard listed != .available, let entry = known[key], now().timeIntervalSince(entry.since) < Self.lifetime
        else { return listed }
        return entry.status
    }

    func status(of title: RequestTitle) -> SeerrMediaStatus? { status(of: title.key, listed: title.listed) }

    func isMine(_ key: RequestTitle.Key) -> Bool { mine.contains(key) }

    func noteMine(_ keys: some Sequence<RequestTitle.Key>) { mine.formUnion(keys) }

    /// False while the same title is already on its way.
    func begin(_ key: RequestTitle.Key) -> Bool { sending.insert(key).inserted }

    func end(_ key: RequestTitle.Key) { sending.remove(key) }

    func requested(_ key: RequestTitle.Key, status: SeerrMediaStatus) {
        mine.insert(key)
        known[key] = Known(status: status, since: now())
    }

    func removed(_ key: RequestTitle.Key) {
        mine.remove(key)
        known[key] = Known(status: nil, since: now())
    }

    /// Seerr's own word on a title. Only of interest where something else is being shown for it.
    func confirmed(_ key: RequestTitle.Key, status: SeerrMediaStatus?) {
        guard let entry = known[key], entry.status != status else { return }
        known[key] = Known(status: status, since: now())
    }

    /// Somebody else is signed in to Seerr, or nobody.
    func forget() {
        mine = []
        if !known.isEmpty { known = [:] }
    }
}
