import Foundation
import Testing
@testable import Sodalite

/// A scripted test must not leave a trace on anybody's server.
@MainActor
struct ReadOnlyModeTests {
    @Test("only reading goes through", arguments: [(HTTPMethod.get, false), (.post, true), (.put, true), (.delete, true)])
    func methods(method: HTTPMethod, isRefused: Bool) {
        #expect(ReadOnlyMode.refuses(method) == isRefused)
    }

    @Test("an ordinary launch is not a test")
    func offByDefault() { #expect(!ReadOnlyMode.isOn) }

    @Test("every Seerr call that sends, changes or removes a request is one that is refused")
    func requests() {
        let writes: [SeerrEndpoint] = [
            .createRequest(body: SeerrCreateRequestBody(mediaType: .movie, mediaId: 1)), .deleteRequest(requestID: 1),
            .retryRequest(requestID: 1), .approveRequest(requestID: 1), .declineRequest(requestID: 1),
            .mediaFileDelete(seerrMediaID: 1),
        ]
        for endpoint in writes { #expect(ReadOnlyMode.refuses(endpoint.method)) }
    }
}
