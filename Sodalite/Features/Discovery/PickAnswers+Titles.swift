#if !os(macOS)
import SwiftUI

extension PickAnswers.Length {
    var title: LocalizedStringKey {
        switch self {
        case .short: "pick.length.short"
        case .medium: "pick.length.medium"
        case .long: "pick.length.long"
        }
    }
}

extension PickAnswers.Era {
    var title: LocalizedStringKey {
        switch self {
        case .old: "pick.era.old"
        case .eightiesNineties: "pick.era.80s90s"
        case .twoThousands: "pick.era.2000s"
        case .recent: "pick.era.recent"
        }
    }
}

extension PickAnswers {
    /// Discover's mood tiles. Without them that question is not asked.
    @MainActor
    static func moods(on page: DiscoveryScreenPage?) -> DiscoveryRow? {
        page?.rows.compactMap(\.row).first { $0.tiles.contains { $0.rowId != nil } }
    }
}

extension DiscoveryItem {
    /// The year, how long it runs and what kind of title it is.
    func pickFacts(separator: String) -> String {
        let runtime = runtimeMinutes.map {
            Duration.seconds($0 * 60).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
        }
        return [year.map(String.init), runtime, genres.first].compactMap(\.self).joined(separator: separator)
    }
}
#endif
