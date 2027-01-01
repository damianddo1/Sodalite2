#if os(iOS) || os(tvOS)
import SwiftUI

/// Where the viewer is in Settings. On a folding phone that is open and on its side, the list stays at the
/// left and the pages open beside it; folding it shut leaves the same page on the whole screen.
@MainActor @Observable
final class PhoneSettingsPath {
    private(set) var pages: [SettingsPage] = []
    /// What each level showed last, for a page that is still sliding away.
    private(set) var last: [Int: SettingsPage] = [:]
    var isSplit = false

    /// `level` is where the link stands: 0 on the list, 1 on a page it opened.
    func open(_ page: SettingsPage, at level: Int) {
        pages = Array(pages.prefix(level)) + [page]
        last[level] = page
    }

    func back(to level: Int) { pages = Array(pages.prefix(level)) }

    /// Beside the list there is always a page.
    var beside: SettingsPage { pages.last ?? .playback }
}

nonisolated enum PhoneSettingsParts {
    /// Runs of rows between the headings, and each heading by itself.
    static func parts(_ outside: [Bool]) -> [Range<Int>] {
        var parts: [Range<Int>] = []
        for (index, isOutside) in outside.enumerated() {
            if !isOutside, let last = parts.last, !outside[last.lowerBound] {
                parts[parts.count - 1] = last.lowerBound..<(index + 1)
            } else {
                parts.append(index..<(index + 1))
            }
        }
        return parts
    }
}

/// Where a dragged row ends up, counted without the row itself.
nonisolated enum PhoneArrange {
    static func target(from source: Int, to destination: Int) -> Int {
        destination > source ? destination - 1 : destination
    }
}
#endif
