import Foundation
import Observation

/// What one person looked for lately, newest first. Stays on this device: it is not synced, and it
/// goes with the profile.
@MainActor @Observable
final class RecentSearches {
    static let most = 8

    private(set) var terms: [String]
    @ObservationIgnored private let key: String
    @ObservationIgnored private let defaults: UserDefaults

    init(profile: ProfileKey, defaults: UserDefaults = .standard) {
        key = Self.key(profile.storageScope)
        self.defaults = defaults
        terms = Array((defaults.stringArray(forKey: key) ?? []).prefix(Self.most))
    }

    /// Called when a result is opened, so half-typed words never get in.
    func add(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let folded = SearchMerge.folded(text)
        terms = Array(([text] + terms.filter { SearchMerge.folded($0) != folded }).prefix(Self.most))
        defaults.set(terms, forKey: key)
    }

    func clear() {
        terms = []
        defaults.removeObject(forKey: key)
    }

    private static let prefix = "search.recent."
    private static func key(_ scope: String) -> String { prefix + scope }

    static func forget(_ profile: ProfileKey, defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key(profile.storageScope))
    }

    static func forgetServer(_ serverID: String, defaults: UserDefaults = .standard) {
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(prefix + serverID + ":") {
            defaults.removeObject(forKey: key)
        }
    }
}
