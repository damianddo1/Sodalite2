import SwiftUI

/// What the viewer just marked from a card, shown at once. The server's own word takes over a moment
/// later, and a mark it refused is taken back.
@MainActor @Observable
final class PhoneMarks {
    static let shared = PhoneMarks()

    struct Mark: Equatable {
        var isPlayed: Bool?
        var isFavorite: Bool?
        var hasNoPosition = false
    }

    /// How long a mark stands in after the server took it. Home has read its rows again by then.
    private let stays: Duration
    private(set) var marks: [String: Mark] = [:]
    @ObservationIgnored private var turns: [String: Int] = [:]

    init(stays: Duration = .seconds(10)) { self.stays = stays }

    func mark(of item: JellyfinItem) -> Mark? { marks[item.originKey] }

    /// Shows `change` at once and sends it. False from `send` takes it back.
    func set(_ item: JellyfinItem, _ change: (inout Mark) -> Void, send: @escaping () async -> Bool) {
        let key = item.originKey, before = marks[key]
        var mark = before ?? Mark()
        change(&mark)
        marks[key] = mark
        let turn = (turns[key] ?? 0) + 1
        turns[key] = turn
        Task {
            let took = await send()
            guard turns[key] == turn else { return }
            guard took else {
                marks[key] = before
                return
            }
            try? await Task.sleep(for: stays)
            guard turns[key] == turn else { return }
            marks[key] = nil
            turns[key] = nil
        }
    }
}

extension JellyfinItem {
    /// This title with what was just marked on it.
    func marked(_ mark: PhoneMarks.Mark?) -> JellyfinItem {
        guard let mark else { return self }
        var item = self
        let old = userData, isDone = mark.isPlayed != nil || mark.hasNoPosition
        item.userData = UserItemData(
            playbackPositionTicks: isDone ? 0 : old?.playbackPositionTicks,
            playCount: old?.playCount, isFavorite: mark.isFavorite ?? old?.isFavorite,
            played: mark.isPlayed ?? old?.played, unplayedItemCount: old?.unplayedItemCount,
            playedPercentage: isDone ? nil : old?.playedPercentage, lastPlayedDate: old?.lastPlayedDate,
            rating: old?.rating)
        return item
    }
}
