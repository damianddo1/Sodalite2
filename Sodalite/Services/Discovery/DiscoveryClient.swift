import Foundation

/// Talks to the discovery service on the home server. It only reads.
@MainActor
final class DiscoveryClient {
    /// Long enough for a page built on the spot, and all a dead address may cost.
    nonisolated static let timeout: TimeInterval = 10

    private let http: HTTPClientProtocol

    init(http: HTTPClientProtocol = DiscoveryClient.makeHTTPClient()) {
        self.http = http
    }

    /// Asked first and without the sign-in: whether the discovery service is what answers here.
    func isDiscovery(at base: URL) async throws -> Bool {
        try await http.request(
            baseURL: base,
            endpoint: Endpoint(path: "/health"),
            headers: ["Accept": "application/json"],
            responseType: DiscoveryHealth.self
        ).ok
    }

    func page(_ name: String, at base: URL, authorization: String) async throws -> DiscoveryPage {
        try await get(Endpoint(path: "/v1/pages/\(name)"), at: base, authorization: authorization)
    }

    func row(
        _ id: String, offset: Int, limit: Int, at base: URL, authorization: String
    ) async throws -> DiscoveryRowPage {
        var endpoint = Endpoint(path: "/v1/rows/", name: id)
        endpoint.queryItems = [
            URLQueryItem(name: "offset", value: String(offset)),
            URLQueryItem(name: "limit", value: String(limit)),
        ]
        return try await get(endpoint, at: base, authorization: authorization)
    }

    func title(_ key: String, at base: URL, authorization: String) async throws -> DiscoveryTitle {
        try await get(Endpoint(path: "/v1/titles/", name: key), at: base, authorization: authorization)
    }

    func similar(_ key: String, at base: URL, authorization: String) async throws -> DiscoverySimilar {
        try await get(Endpoint(path: "/v1/similar/", name: key), at: base, authorization: authorization)
    }

    func person(_ tmdbID: Int, at base: URL, authorization: String) async throws -> DiscoveryPerson {
        try await get(Endpoint(path: "/v1/people/\(tmdbID)"), at: base, authorization: authorization)
    }

    private func get<T: Decodable>(_ endpoint: Endpoint, at base: URL, authorization: String) async throws -> T {
        try await http.request(
            baseURL: base,
            endpoint: endpoint,
            headers: ["Accept": "application/json", "Authorization": authorization],
            responseType: T.self
        )
    }

    private struct Endpoint: APIEndpoint {
        let path: String
        var method: HTTPMethod { .get }
        var queryItems: [URLQueryItem]?
        var percentEncodedPath: String?
        var timeoutInterval: TimeInterval? { DiscoveryClient.timeout }

        init(path: String) { self.path = path }

        /// The last part of the path comes from the service, so it is escaped.
        init(path: String, name: String) {
            self.path = path + name
            percentEncodedPath = path
                + (name.addingPercentEncoding(
                    withAllowedCharacters: HTTPClient.queryValueAllowed.union(CharacterSet(charactersIn: ":"))) ?? name)
        }
    }

    /// A connection of its own: nothing kept on disk, no cookies, nothing waiting behind Home's
    /// requests to Jellyfin, and no redirect followed, since the sign-in would go along with it.
    nonisolated static func makeHTTPClient(protocolClasses: [AnyClass]? = nil) -> HTTPClient {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.waitsForConnectivity = false
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout
        if let protocolClasses { config.protocolClasses = protocolClasses }
        return HTTPClient(session: URLSession(
            configuration: config, delegate: StaysPutDelegate(), delegateQueue: nil))
    }
}

/// Refuses every redirect, and answers certificates the way the rest of the app does.
private nonisolated final class StaysPutDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        ServerTrustDelegate.shared.urlSession(
            session, didReceive: challenge, completionHandler: completionHandler)
    }
}
