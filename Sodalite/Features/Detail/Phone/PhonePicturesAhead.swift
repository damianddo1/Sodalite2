import SwiftUI

/// Which pictures of a page to load before their cards are on screen, the likeliest first.
nonisolated enum PhonePicturePlan {
    struct Row: Equatable, Sendable {
        /// One place for every card, also for one without a picture.
        var pictures: [URL?]
        /// The first card in view, and how many are in view beside each other.
        var first = 0
        var visible = 3
        var top: CGFloat = 0
    }

    /// How far past the cards in view a row is loaded.
    static let reach = 8

    /// What a row shows when it comes up, for every row from the one nearest the screen on; then what
    /// lies further along in each. Cards that are on screen load their pictures themselves.
    static func pictures(_ rows: [Row], from offset: CGFloat, height: CGFloat) -> [URL] {
        let near = rows.sorted { distance($0, offset, height) < distance($1, offset, height) }
        var seen = Set<URL>()
        return (near.flatMap { row in
            row.pictures[range(row, distance(row, offset, height) == 0 ? row.visible : 0, row.visible + 1)]
        } + near.flatMap { row in
            row.pictures[range(row, row.visible + 1, row.visible + reach)] + row.pictures[range(row, -3, 0)].reversed()
        }).compactMap { $0 }.filter { seen.insert($0).inserted }
    }

    /// Nil-free places in the row, counted from its first card in view.
    private static func range(_ row: Row, _ from: Int, _ to: Int) -> Range<Int> {
        let count = row.pictures.count
        let start = min(max(row.first + from, 0), count)
        return start..<max(start, min(max(row.first + to, 0), count))
    }

    /// Nothing for a row on screen. A row that was scrolled past counts as further away than one to come.
    private static func distance(_ row: Row, _ offset: CGFloat, _ height: CGFloat) -> CGFloat {
        if row.top >= offset + height { return row.top - offset - height }
        return row.top < offset - 300 ? (offset - row.top) * 2 : 0
    }
}

#if os(iOS)
/// Loads the pictures of one page ahead, a few at a time, so that the cards on screen always find the
/// way free. It rests while another page is in front.
@MainActor
final class PhonePicturesAhead {
    private var rows: [UUID: PhonePicturePlan.Row] = [:]
    private var asked = Set<URL>()
    private var running = 0
    private var auth: ImageAuth?
    /// How far the page has been scrolled, and the height of the screen.
    var offset: CGFloat = 0
    var height: CGFloat = 800

    private static let most = 4

    func start(_ auth: ImageAuth) {
        self.auth = auth
        load()
    }

    func rest() { auth = nil }

    func set(_ id: UUID, _ change: (inout PhonePicturePlan.Row) -> Void) {
        let old = rows[id]
        var row = old ?? PhonePicturePlan.Row(pictures: [])
        change(&row)
        guard row != old else { return }
        rows[id] = row
        // Every row of the page gets its say first.
        Task { load() }
    }

    func remove(_ id: UUID) { rows[id] = nil }

    private func load() {
        guard let auth, running < Self.most else { return }
        for url in PhonePicturePlan.pictures(Array(rows.values), from: offset, height: height) {
            guard running < Self.most else { return }
            guard ImageCache.shared.image(for: url) == nil, asked.insert(url).inserted else { continue }
            running += 1
            Task {
                await ImageCache.prefetch([url], auth: auth)
                running -= 1
                load()
            }
        }
    }
}

extension EnvironmentValues {
    @Entry var phonePicturesAhead: PhonePicturesAhead?
}
#endif
