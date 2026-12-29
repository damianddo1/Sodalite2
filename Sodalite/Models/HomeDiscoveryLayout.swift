import Foundation

/// How Home is arranged while the discovery service's rows are on it: their order among Home's own
/// rows, which of them are hidden, and which of Home's own rows stay beside them.
///
/// Kept apart from `HomeRowConfig`, whose rows and order are what Home shows without the service.
/// Untouched, it is the page as it always was: Continue Watching, Next Up, then the service's rows.
struct HomeDiscoveryLayout: Codable, Equatable {
    /// Keys in the viewer's order (`key(shelf:)`, `HomeRowConfig.id`); empty for the default order.
    var order: [String] = []
    /// The service's rows that are switched off.
    var hidden: Set<String> = []
    /// Home's own rows that were switched on beside the service's.
    var added: Set<String> = []

    static func key(shelf id: String) -> String { "service:\(id)" }

    /// Continue Watching and Next Up are there unless they are off; any other row has to be added.
    func shows(_ config: HomeRowConfig) -> Bool {
        config.isEnabled && (Self.alwaysBeside(config) || added.contains(config.id))
    }

    func shows(shelf id: String) -> Bool { !hidden.contains(Self.key(shelf: id)) }

    static func alwaysBeside(_ config: HomeRowConfig) -> Bool {
        config.type == .continueWatching || config.type == .nextUp
    }

    /// In the stored order. A row it does not name yet, such as one the service sends for the first
    /// time, stands where it would without an order.
    func arrange<T>(_ rows: [T], key: (T) -> String) -> [T] {
        TabOrder.arrange(rows, by: order, key: key)
    }

    // MARK: - Storage

    private static func storageKey(scope: String) -> String { "homeDiscoveryRows.\(scope)" }

    static func load(scope: String, defaults: UserDefaults = .standard) -> HomeDiscoveryLayout {
        defaults.data(forKey: storageKey(scope: scope))
            .flatMap { try? JSONDecoder().decode(HomeDiscoveryLayout.self, from: $0) } ?? HomeDiscoveryLayout()
    }

    func save(scope: String, defaults: UserDefaults = .standard) {
        guard self != HomeDiscoveryLayout() else { return defaults.removeObject(forKey: Self.storageKey(scope: scope)) }
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.storageKey(scope: scope))
    }
}
