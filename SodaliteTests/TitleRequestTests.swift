import Foundation
import Testing
@testable import Sodalite

/// Asking for a title, against a made-up Seerr that lives in this file.
@MainActor
struct TitleRequestTests {
    /// Answers like Seerr does, and keeps every write it was sent.
    private final class MadeUpSeerr: HTTPClientProtocol, @unchecked Sendable {
        var writes: [(method: String, path: String, body: [String: Any])] = []
        var title: [String: Any] = [:]
        var requests: [[String: Any]] = []
        var refusal: Error?
        var pause: Duration?
        var approves = true
        var me = 1

        func request<T: Decodable>(
            baseURL: URL, endpoint: APIEndpoint, headers: [String: String], responseType: T.Type
        ) async throws -> T { throw APIError.invalidResponse }
        func request(baseURL: URL, endpoint: APIEndpoint, headers: [String: String]) async throws {}

        func requestData(
            baseURL: URL, endpoint: APIEndpoint, headers: [String: String]
        ) async throws -> (Data, HTTPURLResponse) {
            if endpoint.method != .get {
                let body = try endpoint.body.map { try JSONEncoder().encode($0) }
                writes.append((
                    endpoint.method.rawValue, endpoint.path,
                    body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]))
                if let pause { try await Task.sleep(for: pause) }
                if let refusal { throw refusal }
            }
            let answer: Any
            switch (endpoint.method, endpoint.path) {
            case (.post, "/api/v1/request"):
                let made = made(writes.last!.body)
                requests.append(made)
                answer = made
            case (.delete, _):
                requests.removeAll { endpoint.path.hasSuffix("/\($0["id"]!)") }
                answer = [String: Any]()
            case (.post, _): answer = requests.first ?? [:]
            case (_, "/api/v1/service/radarr"), (_, "/api/v1/service/sonarr"): answer = [server]
            case (_, "/api/v1/service/radarr/3"), (_, "/api/v1/service/sonarr/3"):
                answer = [
                    "server": server, "tags": [["id": 1, "label": "kids"]],
                    "profiles": [["id": 7, "name": "House Standard"], ["id": 8, "name": "Large"]],
                    "rootFolders": [["id": 1, "path": "/a"], ["id": 2, "path": "/b"]],
                ]
            default:
                var info = title["mediaInfo"] as? [String: Any] ?? ["id": 5, "status": 1]
                info["requests"] = requests
                if info["status"] as? Int == 1, let last = requests.last {
                    info["status"] = last["status"] as? Int == 1 ? 2 : 3
                }
                answer = title.merging(["mediaInfo": info]) { $1 }
            }
            let response = HTTPURLResponse(url: baseURL, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (try JSONSerialization.data(withJSONObject: answer), response)
        }

        private var server: [String: Any] {
            ["id": 3, "name": "Made Up", "isDefault": true, "is4k": false, "activeProfileId": 7, "activeDirectory": "/a"]
        }

        private func made(_ body: [String: Any]) -> [String: Any] {
            let status = approves ? 2 : 1
            return [
                "id": requests.count + 1, "status": status, "type": body["mediaType"] ?? "movie",
                "requestedBy": ["id": me],
                "seasons": (body["seasons"] as? [Int] ?? []).map { ["id": $0, "seasonNumber": $0, "status": status] },
            ]
        }
    }

    private let seerr = MadeUpSeerr()
    private let store = RequestStore()

    private func person(_ permissions: Int, id: Int = 1) -> SeerrUser {
        SeerrUser(
            id: id, email: nil, username: "somebody", displayName: nil, avatar: nil, userType: nil, requestCount: nil,
            permissions: permissions)
    }

    private func film() -> RequestTitle { RequestTitle(type: .movie, tmdbID: 42, name: "Film") }
    private func show() -> RequestTitle { RequestTitle(type: .tv, tmdbID: 43, name: "Show") }

    private func request(_ title: RequestTitle, by person: SeerrUser?) -> TitleRequest {
        let client = SeerrClient(httpClient: seerr)
        client.baseURL = URL(string: "https://seerr.example.test")
        if seerr.title.isEmpty {
            seerr.title = title.key.type == .movie ? ["id": 42, "title": "Film"] : [
                "id": 43, "name": "Show",
                "seasons": (0...4).map { ["id": 100 + $0, "seasonNumber": $0, "name": "Season \($0)"] },
            ]
        }
        return TitleRequest(title, services: .init(
            media: SeerrMediaService(client: client), requests: SeerrRequestService(client: client),
            config: SeerrServiceConfigService(client: client), library: CombinedSearchTests.FakeItems(), store: store,
            person: { person }, viewer: { nil }))
    }

    private func ready(_ request: TitleRequest) async {
        await request.load()
        for _ in 0..<200 where request.draft.options.details == nil { try? await Task.sleep(for: .milliseconds(5)) }
        request.prepare()
    }

    private let manager = 16, plain = 32

    // MARK: - What is sent

    @Test func theDefaultIsPickedByNameAndNotSent() async {
        let request = request(film(), by: person(plain))
        await ready(request)
        let options = request.draft.options
        #expect(options.profileID == 7)
        #expect(options.details?.profiles.first { $0.id == options.profileID }?.name == "House Standard")
        #expect(await request.send())
        #expect(seerr.writes.count == 1)
        #expect(Set(seerr.writes[0].body.keys) == ["mediaType", "mediaId"])
    }

    @Test func aChangedQualityIsSentAndNothingElse() async {
        let request = request(film(), by: person(plain))
        await ready(request)
        request.draft.options.profileID = 8
        #expect(await request.send())
        #expect(seerr.writes[0].body["profileId"] as? Int == 8)
        #expect(Set(seerr.writes[0].body.keys) == ["mediaType", "mediaId", "profileId"])
    }

    @Test func aFilmCanBeAskedForBeforeSeerrHasAnswered() async {
        #expect(await request(film(), by: person(plain)).send())
        #expect(seerr.writes[0].body["mediaId"] as? Int == 42)
    }

    @Test func missingSeasonsStartPickedAndAllSeasonsLeavesOwnedOnesAlone() async {
        seerr.title = [
            "id": 43, "name": "Show", "seasons": (0...4).map { ["id": 100 + $0, "seasonNumber": $0] },
            "mediaInfo": ["id": 5, "status": 4, "seasons": [["id": 1, "seasonNumber": 1, "status": 5]]],
        ]
        let request = request(show(), by: person(plain))
        await ready(request)
        #expect(request.state == .partlyAvailable)
        #expect(request.hasMissingSeasons)
        #expect(request.draft.selectedSeasons == [2, 3, 4])
        #expect(request.draft.allSeasonsSelected)
        request.draft.clearSelection()
        #expect(!request.draft.canSubmit)
        request.draft.selectAll()
        request.draft.toggle(3)
        #expect(await request.send())
        #expect(seerr.writes[0].body["seasons"] as? [Int] == [2, 4])
        #expect(request.state == .partlyAvailable)
    }

    // MARK: - Once

    @Test func aDoublePressSendsOnce() async {
        seerr.pause = .milliseconds(60)
        let request = request(film(), by: person(plain))
        async let first = request.send()
        async let second = request.send()
        let went = await [first, second]
        #expect(went.filter { $0 }.count == 1)
        #expect(seerr.writes.count == 1)
    }

    @Test func theSameTitleFromTwoPlacesIsSentOnce() async {
        seerr.pause = .milliseconds(60)
        let page = request(film(), by: person(plain)), menu = request(film(), by: person(plain))
        async let first = page.send()
        async let second = menu.send()
        let went = await [first, second]
        #expect(went.filter { $0 }.count == 1)
        #expect(seerr.writes.count == 1)
    }

    // MARK: - Afterwards

    @Test func theButtonAndEveryCardChangeAtOnce() async throws {
        let request = request(film(), by: person(plain))
        await ready(request)
        #expect(request.state == .request)
        #expect(await request.send())
        #expect(request.state == .requested)
        #expect(store.status(of: film()) == .processing)
        #expect(RequestMenu.entry(for: film(), person: person(plain), store: store) == .remove)
        let item = try JSONDecoder().decode(DiscoveryItem.self, from: Data(
            #"{"key":"k","type":"movie","title":"Film","tmdbId":42,"status":"available"}"#.utf8))
        #expect(DiscoveryMark.text(for: item, asked: store) == String(localized: "discovery.mark.requested"))
    }

    @Test func aRequestThatNeedsApprovalSaysSo() async {
        seerr.approves = false
        let request = request(film(), by: person(plain))
        #expect(await request.send())
        #expect(request.state == .waiting)
        await request.refresh()
        #expect(request.state == .waiting)
    }

    // MARK: - Refused

    @Test("why it failed is said in plain words, and the choices stay", arguments: [
        (403, "You do not have permission to make movie requests.", "request.error.notAllowed"),
        (403, "Movie Quota exceeded.", "request.error.limitReached"),
        (409, "Request for this media already exists.", "request.error.alreadyRequested"),
        (502, "", "request.error.notAnswering"),
    ])
    func refusals(code: Int, message: String, key: String) async {
        seerr.refusal = APIError.httpError(statusCode: code, data: Data(#"{"message":"\#(message)"}"#.utf8))
        let request = request(show(), by: person(plain))
        await ready(request)
        request.draft.toggle(1)
        request.draft.options.profileID = 8
        #expect(await !request.send())
        #expect(request.draft.error == String(localized: String.LocalizationValue(key)))
        #expect(request.draft.selectedSeasons == [2, 3, 4])
        #expect(request.draft.options.profileID == 8)
        #expect(store.status(of: show()) == nil)
        // And it can be tried again.
        seerr.refusal = nil
        #expect(await request.send())
    }

    @Test(arguments: [APIError.networkError(URLError(.notConnectedToInternet)), .timeout, .serverUnreachable])
    func aSilentSeerr(error: APIError) {
        #expect(RequestFailure.text(for: error) == String(localized: "request.error.notAnswering"))
    }

    // MARK: - Taking back

    @Test func removingTakesItOffEverywhere() async {
        let request = request(film(), by: person(plain))
        #expect(await request.send())
        await request.refresh()
        #expect(request.removable.count == 1)
        #expect(await request.remove())
        #expect(seerr.writes.last?.method == "DELETE")
        #expect(seerr.requests.isEmpty)
        #expect(request.state == .request)
        #expect(store.status(of: RequestTitle(type: .movie, tmdbID: 42, name: "", listed: .processing)) == nil)
    }

    @Test func somebodyElsesRequestIsOnlyForThoseWhoManageThem() async {
        seerr.requests = [["id": 9, "status": 2, "type": "movie", "requestedBy": ["id": 7]]]
        let mine = request(film(), by: person(plain)), managers = request(film(), by: person(manager))
        await mine.load()
        await managers.load()
        #expect(mine.state == .requested)
        #expect(mine.removable.isEmpty)
        #expect(managers.removable.map(\.id) == [9])
        let listed = RequestTitle(type: .movie, tmdbID: 42, name: "Film", listed: .processing)
        #expect(RequestMenu.entry(for: listed, person: person(plain), store: store) == nil)
        #expect(RequestMenu.entry(for: listed, person: person(manager), store: store) == .remove)
    }

    @Test func aFailedRequestCanBeTriedAgainByThoseWhoManageThem() async {
        seerr.title = ["id": 42, "title": "Film", "mediaInfo": ["id": 5, "status": 3]]
        seerr.requests = [["id": 9, "status": 4, "type": "movie", "requestedBy": ["id": 1]]]
        let plainOne = request(film(), by: person(plain)), manager = request(film(), by: person(manager))
        await plainOne.load()
        await manager.load()
        #expect(plainOne.state == .failed)
        #expect(!plainOne.canRetry)
        #expect(manager.canRetry)
        await manager.retry()
        #expect(seerr.writes.last?.path == "/api/v1/request/9/retry")
    }

    // MARK: - Who may

    @Test func signedOutOfSeerrThereIsNothingToAskFor() async {
        #expect(RequestMenu.entry(for: film(), person: nil, store: store) == nil)
        seerr.requests = [["id": 9, "status": 2, "type": "movie", "requestedBy": ["id": 7]]]
        let request = request(film(), by: nil)
        await request.load()
        #expect(request.removable.isEmpty)
    }

    @Test func permissions() {
        #expect(person(32).canRequest(.movie) && person(32).canRequest(.tv))
        #expect(person(262_144).canRequest(.movie) && !person(262_144).canRequest(.tv))
        #expect(!person(0).canRequest(.movie))
        #expect(RequestMenu.entry(for: film(), person: person(0), store: store) == nil)
        #expect(RequestMenu.entry(for: film(), person: person(plain), store: store) == .request)
    }

    // MARK: - Where it stands

    @Test func howFarADownloadIs() {
        let files = [SeerrDownload(size: 100, sizeLeft: 40), SeerrDownload(size: 100, sizeLeft: 60)]
        #expect(RequestState(.processing, downloads: files) == .downloading(50))
        #expect(RequestState(.processing, downloads: [SeerrDownload(size: nil, sizeLeft: nil)]) == .downloading(nil))
        #expect(RequestState(.processing) == .requested)
        #expect(RequestState(.available) == .inLibrary)
        #expect(RequestState(.deleted) == .request)
    }

    @Test func whatIsInTheLibraryStandsAndOldNewsIsForgotten() {
        var now = Date(timeIntervalSince1970: 0)
        let store = RequestStore(now: { now })
        store.requested(film().key, status: .processing)
        #expect(store.status(of: film().key, listed: .available) == .available)
        #expect(store.status(of: film().key, listed: nil) == .processing)
        now += 31 * 60
        #expect(store.status(of: film().key, listed: nil) == nil)
        store.requested(film().key, status: .pending)
        store.forget()
        #expect(store.status(of: film()) == nil)
        #expect(!store.isMine(film().key))
    }
}
