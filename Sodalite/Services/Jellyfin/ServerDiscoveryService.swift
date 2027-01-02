import Foundation

protocol ServerDiscoveryServiceProtocol: Sendable {
    func discoverServer(input: String) async -> ServerDiscoveryResult
}

enum ServerDiscoveryResult: Sendable {
    case success(url: URL, serverInfo: ServerDiscoveryInfo)
    case failure(APIError)
}

extension APIError {
    /// Why an address that was typed or found leads to no server, for the setup pages.
    @MainActor var addressTrouble: String {
        switch self {
        case .httpError(let status, _) where status >= 500: String(localized: "setup.address.starting \(status)")
        case .httpError, .decodingError, .invalidResponse, .unauthorized: String(localized: "setup.address.notJellyfin")
        case .certificateUntrusted: String(localized: "setup.address.noSecure")
        default: ErrorText.user(for: self)
        }
    }
}

struct ServerDiscoveryInfo: Sendable {
    let id: String
    let serverName: String
    let version: String
}

private struct DiscoveredJellyfin: Sendable {
    let info: ServerDiscoveryInfo
    let url: URL
}

final class ServerDiscoveryService: ServerDiscoveryServiceProtocol {
    private let httpClient: HTTPClientProtocol

    nonisolated init(httpClient: HTTPClientProtocol = HTTPClient()) {
        self.httpClient = httpClient
    }

    func discoverServer(input: String) async -> ServerDiscoveryResult {
        let candidates = buildCandidateURLs(from: input)
        let started = ContinuousClock.now
        let infoPath = JellyfinEndpoint.publicInfo.path

        let verdicts = await DiscoveryProbeRace.run(candidates: candidates) { [httpClient] url in
            await DiscoveryProbeRace.attempt(
                label: "jellyfin",
                url: url,
                describe: { (found: DiscoveredJellyfin) in "\(found.info.serverName) v\(found.info.version)" }
            ) {
                let (data, response) = try await httpClient.requestData(
                    baseURL: url,
                    endpoint: JellyfinEndpoint.publicInfo,
                    headers: ["Accept": "application/json"]
                )
                let serverInfo: JellyfinPublicServerInfo
                do {
                    serverInfo = try JSONDecoder().decode(JellyfinPublicServerInfo.self, from: data)
                } catch {
                    throw APIError.decodingError(error)
                }
                // Only a decodable connection gates discovery; missing optional metadata must not.
                let info = ServerDiscoveryInfo(
                    id: serverInfo.id ?? "",
                    serverName: serverInfo.serverName ?? "Jellyfin",
                    version: serverInfo.version ?? ""
                )
                return DiscoveredJellyfin(
                    info: info,
                    url: DiscoveryCandidates.upgradedBaseURL(candidate: url, finalURL: response.url, endpointPath: infoPath)
                )
            }
        }

        for verdict in verdicts {
            guard case .success(let found) = verdict else { continue }
            LogTap.shared.note("[discovery] jellyfin resolved \(found.url.absoluteString) in \(DiscoveryProbeRace.elapsedText(since: started))")
            return .success(url: found.url, serverInfo: found.info)
        }

        DiscoveryProbeRace.logUnanswered(
            label: "jellyfin",
            candidates: candidates,
            verdicts: verdicts,
            since: started
        )
        LogTap.shared.note("[discovery] jellyfin failed after \(DiscoveryProbeRace.elapsedText(since: started)) over \(candidates.count) candidate(s)")
        return .failure(DiscoveryProbeRace.aggregateError(verdicts))
    }

    // Widened from private to internal so SodaliteTests can exercise the URL-candidate branches directly.
    func buildCandidateURLs(from input: String) -> [URL] {
        DiscoveryCandidates.build(from: Self.address(in: input), ports: .jellyfin)
    }

    /// The server's address out of what was typed or copied. No address has a space in it, and one copied from
    /// the browser ends in the page that was open: "http://server:8096/web/#/home".
    static func address(in input: String) -> String {
        var text = input.components(separatedBy: .whitespacesAndNewlines).joined()
        if let scheme = text.range(of: #"^https?://"#, options: [.regularExpression, .caseInsensitive]) {
            text.replaceSubrange(scheme, with: text[scheme].lowercased())
        }
        for pattern in [#"[?#].*$"#, #"(?<=[^/])/web(/.*)?$"#] {
            text = text.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }
        return text
    }
}
