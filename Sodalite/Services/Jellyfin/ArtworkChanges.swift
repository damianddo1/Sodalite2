import Foundation

/// The pictures changed from this device. Everything the app holds, in memory and on disk, finds a
/// picture by the tag it had when its page was loaded. This leads from that tag to the one that took its
/// place, at the one spot where picture addresses are made. Reading it is observed, so whatever shows a
/// changed picture draws itself again.
@MainActor @Observable
final class ArtworkChanges {
    static let shared = ArtworkChanges(store: .standard)

    private static let key = "artwork.changed.tags"
    private static let limit = 200

    /// Old tag to new tag.
    private var replaced: [String: String] = [:]
    /// By title and kind, for addresses that carry no tag of the server's. Kept over a restart, because
    /// those would find the old picture in the cache on disk.
    private var latest: [String: String]
    @ObservationIgnored private let store: UserDefaults?

    init(store: UserDefaults?) {
        self.store = store
        latest = store?.dictionary(forKey: Self.key) as? [String: String] ?? [:]
    }

    func note(itemID: String, type: ImageType, from old: String?, to new: String?) {
        guard old != new else { return }
        if let new {
            // An undone change leads back to where it came from, not around in a circle.
            replaced[new] = nil
            if let old { replaced[old] = new }
        }
        if latest.count >= Self.limit { latest.removeAll() }
        latest[Self.name(itemID, type)] = new
        store?.set(latest, forKey: Self.key)
    }

    func tag(_ tag: String?, itemID: String, type: ImageType) -> String? {
        guard !latest.isEmpty else { return tag }
        guard let tag, Self.isServerTag(tag) else { return latest[Self.name(itemID, type)] ?? tag }
        return current(tag)
    }

    /// What a tag of the server's leads to today.
    func current(_ tag: String) -> String {
        var tag = tag, steps = 0
        while let next = replaced[tag], steps < 50 { tag = next; steps += 1 }
        return tag
    }

    private static func name(_ itemID: String, _ type: ImageType) -> String { "\(itemID)/\(type.rawValue)" }

    /// Jellyfin's are MD5 sums. The app writes words of its own where it does not know the tag.
    private static func isServerTag(_ tag: String) -> Bool { tag.count == 32 && tag.allSatisfy(\.isHexDigit) }
}
