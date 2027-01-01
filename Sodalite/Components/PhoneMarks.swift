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
        /// The page it was made on, where that page won't ask the server again.
        var page: UUID?
    }

    /// A page that read its titles once and keeps them. A mark made there stays until the page closes.
    final class Page {
        fileprivate let id = UUID()
        fileprivate var closed: (@MainActor @Sendable () -> Void)?

        deinit {
            guard let closed else { return }
            Task { @MainActor in closed() }
        }
    }

    /// The pages on screen, the newest last. Going to another page and another tab both leave here.
    @ObservationIgnored private var shown: [UUID] = []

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
        entry.page = shown.last ?? entry.page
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
            if entry.page == nil { await forget(key, after: entry.turn) }
        }
    }

    private func forget(_ key: String, after turn: Int) async {
        let session = session
        try? await Task.sleep(for: stays)
        guard session == self.session, let entry = entries[key], entry.turn == turn, entry.page == nil else { return }
        forget(key)
    }

    private func forget(_ key: String) {
        marks[key] = nil
        entries[key] = nil
    }

    // MARK: - Pages

    func appeared(_ page: Page) {
        let id = page.id
        if page.closed == nil { page.closed = { [weak self] in self?.release(id) } }
        shown.removeAll { $0 == id }
        shown.append(id)
    }

    func disappeared(_ page: Page) { shown.removeAll { $0 == page.id } }

    /// The page read its titles again, so its marks only have to last as long as any other.
    func reread(_ page: Page) { release(page.id, isGone: false) }

    private func release(_ id: UUID, isGone: Bool = true) {
        if isGone { shown.removeAll { $0 == id } }
        for (key, entry) in entries where entry.page == id {
            entries[key]?.page = nil
            if entry.saving == 0 { Task { await forget(key, after: entry.turn) } }
        }
    }

    // MARK: - Said elsewhere

    /// A title's own page saved something. A mark still held for it says the same from then on.
    func correct(_ item: JellyfinItem, _ change: (inout Mark) -> Void) {
        let key = item.originKey
        guard var mark = marks[key], var entry = entries[key] else { return }
        change(&mark)
        change(&entry.taken)
        marks[key] = mark
        entries[key] = entry
    }

    /// It was played, so it has a position again, and "not watched" may no longer be true.
    func played(_ itemID: String) {
        for (key, var mark) in marks where key.hasSuffix("|\(itemID)") {
            guard mark.hasNoPosition || mark.isPlayed == false, var entry = entries[key] else { continue }
            mark.hasNoPosition = false
            entry.taken.hasNoPosition = false
            if mark.isPlayed == false { mark.isPlayed = nil }
            if entry.taken.isPlayed == false { entry.taken.isPlayed = nil }
            if mark == Mark(), entry.saving == 0 { forget(key) } else {
                marks[key] = mark
                entries[key] = entry
            }
        }
    }
}

extension View {
    /// For a page that reads its titles once: what is marked on it stays until it closes, or until `id` changes
    /// because it asked for something else.
    func keepsPhoneMarks(until id: AnyHashable = 0) -> some View { modifier(KeepsPhoneMarks(id: id)) }
}

private struct KeepsPhoneMarks: ViewModifier {
    let id: AnyHashable
    @State private var page = PhoneMarks.Page()

    func body(content: Content) -> some View {
        content
            .onAppear { PhoneMarks.shared.appeared(page) }
            .onDisappear { PhoneMarks.shared.disappeared(page) }
            .onChange(of: id) { PhoneMarks.shared.reread(page) }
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
