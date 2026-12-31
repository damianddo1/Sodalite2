#if !os(macOS)
import SwiftUI

/// A small list over the page (DESIGN.md, "Menus"): the hold menu of a card, the profiles, the servers.
/// Apple's own menu cannot go around, and cannot stand beside a card.
struct GlassMenu {
    struct Item {
        enum Icon {
            case symbol(String)
            case picture(AnyView)
            /// A list of plain choices, whose words start at the edge.
            case none
        }

        let title: String
        let icon: Icon
        var isChecked = false
        var isDestructive = false
        let run: () -> Void

        init(_ title: String, symbol: String, isChecked: Bool = false, isDestructive: Bool = false, run: @escaping () -> Void) {
            self.init(title, icon: .symbol(symbol), isChecked: isChecked, isDestructive: isDestructive, run: run)
        }

        init(_ title: String, icon: Icon, isChecked: Bool = false, isDestructive: Bool = false, run: @escaping () -> Void) {
            self.title = title
            self.icon = icon
            self.isChecked = isChecked
            self.isDestructive = isDestructive
            self.run = run
        }
    }

    var title: String
    /// A thin line stands between two groups.
    var groups: [[Item]]
    /// The line it opens on: what is checked, else the first.
    var start: Int { items.firstIndex(where: \.isChecked) ?? 0 }
    var items: [Item] { groups.flatMap(\.self) }

    init(title: String, groups: [[Item]]) {
        self.title = title
        self.groups = groups.filter { !$0.isEmpty }
    }
}

extension GlassMenu.Item {
    init(
        _ key: String.LocalizationValue, _ symbol: String, isChecked: Bool = false, isDestructive: Bool = false,
        run: @escaping () -> Void
    ) {
        self.init(String(localized: key), symbol: symbol, isChecked: isChecked, isDestructive: isDestructive, run: run)
    }
}
#endif
