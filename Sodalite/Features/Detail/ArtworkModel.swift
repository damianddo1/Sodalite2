import SwiftUI

/// Changes the pictures of one title, for everyone on its server.
///
/// A single picture is fetched before it is replaced, so that Undo can hand the same file back. A backdrop
/// is added and swapped with the first one, and the old one only goes when Undo has run out, so that at
/// no time a picture is in this app alone.
@MainActor @Observable
final class ArtworkModel {
    enum Offers: Equatable {
        case loading, empty, noAnswer
        case found([RemotePicture])
    }

    /// Which tile is in use: what was there when the page opened, or one of the offers.
    enum Choice: Equatable {
        case original
        case offer(RemotePicture)
    }

    enum Note: Equatable {
        case changed(ArtworkKind), undone(ArtworkKind)
        case notAllowed, failed
    }

    static let undoTime: Duration = .seconds(8)

    private(set) var offers: [ArtworkKind: Offers] = [:]
    /// Nil where the title has no such picture.
    private(set) var current: [ArtworkKind: Choice] = [:]
    /// The tag each kind had when the page opened.
    private(set) var originalTags: [ArtworkKind: String] = [:]
    /// The file behind the first tile, once the server no longer has it.
    private(set) var originals: [ArtworkKind: StoredPicture] = [:]
    private(set) var saving: Choice?
    private(set) var note: Note?
    private(set) var canUndo = false
    /// A change that could not be taken back waits here for a yes.
    var question: (() -> Void)?

    private let itemID: String
    private let service: any ArtworkServing
    private let changes: ArtworkChanges
    private let language: String?
    private var undoing: (() async throws -> Void)?
    /// What still has to go from the server when nobody has undone it.
    private var settling: (() async -> Void)?
    private var clock: Task<Void, Never>?

    init(itemID: String, service: any ArtworkServing, changes: ArtworkChanges? = nil, language: String? = nil) {
        self.itemID = itemID
        self.service = service
        self.changes = changes ?? .shared
        self.language = language ?? Locale.preferredLanguages.first
    }

    func open() async {
        guard let tags = try? await service.tags() else { return }
        for kind in ArtworkKind.allCases where current[kind] == nil && tags[kind] != nil {
            originalTags[kind] = tags[kind]
            current[kind] = .original
        }
    }

    func load(_ kind: ArtworkKind) async {
        if case .found = offers[kind] { return }
        offers[kind] = .loading
        do {
            let found = RemotePicture.sorted(try await service.offers(kind), language: language)
            offers[kind] = found.isEmpty ? .empty : .found(found)
        } catch {
            offers[kind] = .noAnswer
        }
    }

    // MARK: - Changing

    func choose(_ choice: Choice, _ kind: ArtworkKind) async {
        guard saving == nil, current[kind] != choice else { return }
        saving = choice
        await settle()
        do {
            let before = try await service.tags()
            if kind == .backdrop {
                try await changeBackdrop(to: choice, before)
            } else if let tag = before[kind] {
                let old: StoredPicture
                do { old = try await service.stored(kind, tag: tag) } catch {
                    saving = nil
                    question = { [weak self] in Task { await self?.replaceForGood(choice, kind) } }
                    return
                }
                if current[kind] == .original { originals[kind] = old }
                try await send(choice, kind)
                let previous = current[kind]
                await finish(kind, from: tag, to: choice) { [self] in
                    try await service.put(old, kind)
                    current[kind] = previous
                }
            } else {
                try await send(choice, kind)
                await finish(kind, from: nil, to: choice) { [self] in
                    try await service.remove(kind, at: 0)
                    current[kind] = nil
                }
            }
        } catch { fail(error) }
        saving = nil
    }

    private func replaceForGood(_ choice: Choice, _ kind: ArtworkKind) async {
        saving = choice
        do {
            let tag = try await service.tags()[kind]
            try await send(choice, kind)
            await finish(kind, from: tag, to: choice, undo: nil)
        } catch { fail(error) }
        saving = nil
    }

    private func send(_ choice: Choice, _ kind: ArtworkKind) async throws {
        switch choice {
        case .offer(let picture): try await service.take(picture, kind)
        case .original:
            guard let picture = originals[kind] else { throw APIError.invalidResponse }
            try await service.put(picture, kind)
        }
    }

    private func changeBackdrop(to choice: Choice, _ before: ArtworkTags) async throws {
        let count = before.backdrops.count
        if current[.backdrop] == .original, let tag = before.backdrops.first {
            originals[.backdrop] = try? await service.stored(.backdrop, tag: tag)
        }
        try await send(choice, .backdrop)
        let previous = current[.backdrop]
        guard count > 0 else {
            return await finish(.backdrop, from: nil, to: choice) { [self] in
                try await service.remove(.backdrop, at: 0)
                current[.backdrop] = nil
            }
        }
        let added = try await service.tags()
        guard added.backdrops.count == count + 1 else { throw APIError.invalidResponse }
        try await service.swapBackdrops(count, 0)
        let swapped = try await service.tags()
        // The server says nothing when it cannot swap two pictures.
        guard swapped.backdrops.count == count + 1, swapped.backdrops[0] != before.backdrops[0] else {
            try await service.remove(.backdrop, at: count)
            throw APIError.invalidResponse
        }
        let old = swapped.backdrops[count]
        await finish(.backdrop, from: before.backdrops[0], to: choice) { [self] in
            try await service.swapBackdrops(count, 0)
            try await service.remove(.backdrop, at: count)
            current[.backdrop] = previous
        }
        settling = { [service] in
            // Only if it is still the very picture that was replaced.
            guard let now = try? await service.tags(), now.backdrops.count > count, now.backdrops[count] == old else { return }
            try? await service.remove(.backdrop, at: count)
        }
    }

    private func finish(_ kind: ArtworkKind, from old: String?, to choice: Choice, undo: (() async throws -> Void)?) async {
        current[kind] = choice
        await spread(kind, from: old)
        note = .changed(kind)
        undoing = undo
        canUndo = undo != nil
        clock?.cancel()
        clock = Task { [weak self] in
            try? await Task.sleep(for: Self.undoTime)
            guard !Task.isCancelled else { return }
            await self?.settle()
            self?.note = nil
        }
    }

    /// Everything in the app that shows the old picture goes over to the new one.
    private func spread(_ kind: ArtworkKind, from old: String?) async {
        guard let new = try? await service.tags()[kind] else { return changes.note(itemID: itemID, type: kind.type, from: old, to: nil) }
        changes.note(itemID: itemID, type: kind.type, from: old, to: new)
        NotificationCenter.default.post(name: .artworkDidChange, object: itemID)
    }

    func undo() async {
        guard canUndo, saving == nil, let undoing, case .changed(let kind) = note else { return }
        saving = current[kind]
        canUndo = false
        self.undoing = nil
        settling = nil
        clock?.cancel()
        do {
            let tag = try await service.tags()[kind]
            try await undoing()
            await spread(kind, from: tag)
            show(.undone(kind))
        } catch { fail(error) }
        saving = nil
    }

    /// The time for Undo is over, or something else is chosen, or the page closes.
    func settle() async {
        clock?.cancel()
        canUndo = false
        undoing = nil
        let settling = settling
        self.settling = nil
        await settling?()
    }

    private func fail(_ error: any Error) {
        if case APIError.httpError(statusCode: 403, _) = error { return show(.notAllowed) }
        if case APIError.unauthorized = error { return show(.notAllowed) }
        show(.failed)
    }

    private func show(_ note: Note) {
        self.note = note
        clock?.cancel()
        clock = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { self?.note = nil }
        }
    }
}
