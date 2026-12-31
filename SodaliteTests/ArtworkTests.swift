#if os(tvOS)
import Foundation
import Testing
@testable import Sodalite

@MainActor
private final class MadeUpArtwork: ArtworkServing {
    var single: [ArtworkKind: StoredPicture]
    var backdrops: [StoredPicture]
    var refuses = false, canRead = true, canSwap = true
    var offered: Result<[RemotePicture], any Error> = .success([])

    init(single: [ArtworkKind: StoredPicture] = [:], backdrops: [StoredPicture] = []) {
        self.single = single
        self.backdrops = backdrops
    }

    static func picture(_ name: String) -> StoredPicture { StoredPicture(data: Data(name.utf8), type: "image/jpeg") }
    static func tag(_ picture: StoredPicture) -> String { String(decoding: picture.data, as: UTF8.self) }

    func tags() -> ArtworkTags { ArtworkTags(single: single.mapValues(Self.tag), backdrops: backdrops.map(Self.tag)) }
    func offers(_ kind: ArtworkKind) throws -> [RemotePicture] { try offered.get() }

    func stored(_ kind: ArtworkKind, tag: String) throws -> StoredPicture {
        guard canRead, let found = (kind == .backdrop ? backdrops.first : single[kind]), Self.tag(found) == tag else {
            throw APIError.invalidResponse
        }
        return found
    }

    func take(_ picture: RemotePicture, _ kind: ArtworkKind) throws { try put(Self.picture(picture.url), kind) }

    func put(_ picture: StoredPicture, _ kind: ArtworkKind) throws {
        if refuses { throw APIError.httpError(statusCode: 403, data: nil) }
        if kind == .backdrop { backdrops.append(picture) } else { single[kind] = picture }
    }

    func remove(_ kind: ArtworkKind, at index: Int) {
        if kind == .backdrop { backdrops.remove(at: index) } else { single[kind] = nil }
    }

    func swapBackdrops(_ index: Int, _ other: Int) { if canSwap { backdrops.swapAt(index, other) } }
}

@MainActor
struct ArtworkTests {
    private let b = RemotePicture(url: "b"), c = RemotePicture(url: "c")

    private func opened(_ service: MadeUpArtwork) async -> ArtworkModel {
        let model = ArtworkModel(itemID: "1", service: service, changes: ArtworkChanges(store: nil), language: "en-US")
        await model.open()
        return model
    }

    private func names(_ service: MadeUpArtwork) -> [String] { service.backdrops.map(MadeUpArtwork.tag) }

    @Test func aPosterIsReplacedAndPutBack() async {
        let service = MadeUpArtwork(single: [.poster: MadeUpArtwork.picture("a")])
        let model = await opened(service)
        #expect(model.current == [.poster: .original])
        await model.choose(.offer(b), .poster)
        #expect(service.single[.poster] == MadeUpArtwork.picture("b"))
        #expect(model.current[.poster] == .offer(b) && model.note == .changed(.poster) && model.canUndo)
        await model.undo()
        #expect(service.single[.poster] == MadeUpArtwork.picture("a"))
        #expect(model.current[.poster] == .original && model.note == .undone(.poster) && !model.canUndo)
    }

    @Test func undoGoesBackOneStepAndTheFirstPictureStays() async {
        let service = MadeUpArtwork(single: [.poster: MadeUpArtwork.picture("a")])
        let model = await opened(service)
        await model.choose(.offer(b), .poster)
        await model.choose(.offer(c), .poster)
        await model.undo()
        #expect(service.single[.poster] == MadeUpArtwork.picture("b"))
        #expect(model.current[.poster] == .offer(b))
        await model.choose(.original, .poster)
        #expect(service.single[.poster] == MadeUpArtwork.picture("a"))
    }

    @Test func aTitleWithoutALogoLosesItAgain() async {
        let service = MadeUpArtwork()
        let model = await opened(service)
        await model.choose(.offer(b), .logo)
        #expect(service.single[.logo] != nil)
        await model.undo()
        #expect(service.single[.logo] == nil && model.current[.logo] == nil)
    }

    @Test func aBackdropTakesTheFirstPlaceAndTheOthersStay() async {
        let service = MadeUpArtwork(backdrops: ["a", "x", "y"].map(MadeUpArtwork.picture))
        let model = await opened(service)
        await model.choose(.offer(b), .backdrop)
        #expect(names(service) == ["b", "x", "y", "a"])
        await model.settle()
        #expect(names(service) == ["b", "x", "y"] && !model.canUndo)
    }

    @Test func anUndoneBackdropLeavesTheRowAsItWas() async {
        let service = MadeUpArtwork(backdrops: ["a", "x"].map(MadeUpArtwork.picture))
        let model = await opened(service)
        await model.choose(.offer(b), .backdrop)
        await model.undo()
        await model.settle()
        #expect(names(service) == ["a", "x"])
        #expect(model.current[.backdrop] == .original)
    }

    @Test func nothingIsRemovedThatSomeoneElseChanged() async {
        let service = MadeUpArtwork(backdrops: ["a", "x"].map(MadeUpArtwork.picture))
        let model = await opened(service)
        await model.choose(.offer(b), .backdrop)
        service.backdrops[2] = MadeUpArtwork.picture("z")
        await model.settle()
        #expect(names(service) == ["b", "x", "z"])
    }

    @Test func aServerThatCannotSwapKeepsWhatItHad() async {
        let service = MadeUpArtwork(backdrops: ["a", "x"].map(MadeUpArtwork.picture))
        service.canSwap = false
        let model = await opened(service)
        await model.choose(.offer(b), .backdrop)
        #expect(names(service) == ["a", "x"])
        #expect(model.current[.backdrop] == .original && model.note == .failed)
    }

    @Test func aPictureThatCannotBeReadIsOnlyReplacedAfterAYes() async throws {
        let service = MadeUpArtwork(single: [.poster: MadeUpArtwork.picture("a")])
        service.canRead = false
        let model = await opened(service)
        await model.choose(.offer(b), .poster)
        #expect(service.single[.poster] == MadeUpArtwork.picture("a"))
        let yes = try #require(model.question)
        yes()
        while model.note == nil { await Task.yield() }
        #expect(service.single[.poster] == MadeUpArtwork.picture("b") && !model.canUndo)
    }

    @Test func aRefusalSaysSo() async {
        let service = MadeUpArtwork(single: [.poster: MadeUpArtwork.picture("a")])
        service.refuses = true
        let model = await opened(service)
        await model.choose(.offer(b), .poster)
        #expect(model.note == .notAllowed && model.current[.poster] == .original && model.saving == nil)
    }

    @Test func noPicturesAndNoAnswerAreToldApart() async {
        let service = MadeUpArtwork()
        let model = await opened(service)
        await model.load(.poster)
        #expect(model.offers[.poster] == .empty)
        service.offered = .failure(APIError.serverUnreachable)
        await model.load(.logo)
        #expect(model.offers[.logo] == .noAnswer)
    }

    @Test func readablePicturesComeFirstAndThenTheBestRated() {
        let pictures = [
            RemotePicture(url: "french", language: "fr", communityRating: 9.9),
            RemotePicture(url: "low", language: "en", communityRating: 3),
            RemotePicture(url: "plain", communityRating: 8, voteCount: 2),
            RemotePicture(url: "voted", language: "en", communityRating: 8, voteCount: 9),
            RemotePicture(url: "low", language: "en", communityRating: 3),
        ]
        #expect(RemotePicture.sorted(pictures, language: "en-US").map(\.url) == ["voted", "plain", "low", "french"])
    }

    @Test func oldTagsLeadToTheNewPicture() {
        let changes = ArtworkChanges(store: nil)
        let a = String(repeating: "a", count: 32), b = String(repeating: "b", count: 32), c = String(repeating: "c", count: 32)
        #expect(changes.tag(a, itemID: "1", type: .primary) == a)
        changes.note(itemID: "1", type: .primary, from: a, to: b)
        changes.note(itemID: "1", type: .primary, from: b, to: c)
        #expect(changes.tag(a, itemID: "1", type: .primary) == c)
        #expect(changes.tag(nil, itemID: "1", type: .primary) == c)
        #expect(changes.tag("discovery", itemID: "1", type: .primary) == c)
        #expect(changes.tag("discovery", itemID: "2", type: .primary) == "discovery")
        changes.note(itemID: "1", type: .primary, from: c, to: a)
        #expect(changes.current(b) == a && changes.current(a) == a)
    }
}
#endif
