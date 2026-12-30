import Foundation

/// Which address the discovery service is looked for at.
nonisolated enum DiscoveryAddress {
    static let port = 8770
    /// Where a proxy in front of Jellyfin answers for the service, under Jellyfin's own address.
    static let proxiedPath = "/nexus-discovery"

    /// The address to try, or nil when discovery is off for this server.
    ///
    /// What was entered always wins. Without it the service is looked for beside a Jellyfin on a
    /// private IP address, and under the address of one that is reached over https. Anything else
    /// gets nothing: the sign-in must not cross the internet unencrypted.
    static func candidate(entered: String?, jellyfin: URL?) -> URL? {
        if let entered = entered?.trimmingCharacters(in: .whitespacesAndNewlines), !entered.isEmpty {
            return parse(entered)
        }
        guard let jellyfin, var parts = URLComponents(url: jellyfin, resolvingAgainstBaseURL: false)
        else { return nil }
        if ServerURLClassifier.isPrivateIPAddress(jellyfin) {
            parts.scheme = "http"
            parts.port = port
            parts.path = ""
        } else if parts.scheme?.lowercased() == "https", parts.host?.isEmpty == false {
            var path = parts.percentEncodedPath
            while path.hasSuffix("/") { path.removeLast() }
            parts.percentEncodedPath = path + proxiedPath
        } else {
            return nil
        }
        parts.query = nil
        parts.fragment = nil
        parts.user = nil
        parts.password = nil
        return parts.url
    }

    /// What a person types: `192.168.1.20`, `homeserver:8770`, `https://discovery.example.com`. The
    /// service's own port is filled in unless one is given or the address is https, where a proxy
    /// answers on the usual one. nil for anything that is not a plain web address.
    static func parse(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace) else { return nil }
        let full = trimmed.contains("://") ? trimmed : "http://\(trimmed)"
        guard var parts = URLComponents(string: full),
              let scheme = parts.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil
        else { return nil }
        parts.scheme = scheme
        if parts.port == nil, scheme == "http" { parts.port = port }
        while parts.path.hasSuffix("/") { parts.path.removeLast() }
        return parts.url
    }
}
