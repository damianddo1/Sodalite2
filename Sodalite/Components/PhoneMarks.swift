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

    /// What is known about a marked title behind what it shows.
    private struct Entry {
        /// What the server has taken so far. A refused mark falls back to this and never to another guess.
        var taken = Mark()
        var saving = 0
        var turn = 0
    }

    @ObservationIgnored private var entries: [String: Entry] = [:]
    @ObservationIgnored private var turns = 0
    /// Goes up when somebody else signs in, so a save still running has nothing left to say.
    @ObservationIgnored private var session = 0

    init(stays: Duration = .seconds(10)) { self.stays = stays }

    func mark(of item: JellyfinItem) -> Mark? { marks[item.originKey] }

    /// The marks belong to one profile on one server.
    func clear() {
        session += 1
        entries = [:]
        if !marks.isEmpty { marks = [:] }
    }

    /// Shows `change` at once and sends it. False from `send` takes it back.
    func set(_ item: JellyfinItem, _ change: @escaping (inout Mark) -> Void, send: @escaping () async -> Bool) {
        let key = item.originKey, session = session
        var mark = marks[key] ?? Mark(), entry = entries[key] ?? Entry()
        change(&mark)
        marks[key] = mark
        turns += 1
        entry.turn = turns
        entry.saving += 1
        entries[key] = entry
        Task {
            let took = await send()
            guard session == self.session, var entry = entries[key] else { return }
            entry.saving -= 1
            if took { change(&entry.taken) }
            entries[key] = entry
            // The last save to come back settles what the card shows.
            guard entry.saving == 0 else { return }
            guard entry.taken != Mark() else { return forget(key) }
            if marks[key] != entry.taken { marks[key] = entry.taken }
            try? await Task.sleep(for: stays)
            guard session == self.session, entries[key]?.turn == entry.turn else { return }
            forget(key)
        }
    }

    private func forget(_ key: String) {
        marks[key] = nil
        entries[key] = nil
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
