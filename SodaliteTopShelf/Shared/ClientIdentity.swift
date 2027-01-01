import Foundation

/// How Nexus names itself to a Jellyfin server, for the app and the Top Shelf alike. The two share one
/// sign-in, and the server keeps the last device and version it saw on that sign-in, so they must agree.
///
/// Only the kind of device is sent, never the name its owner gave it.
nonisolated enum ClientIdentity {
    static let appName = "Nexus"

    static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"

    static let deviceType: String = {
        #if os(tvOS)
        "Apple TV"
        #elseif os(macOS)
        "Mac"
        #else
        ProcessInfo.processInfo.isiOSAppOnMac ? "Mac" : handheldType(model: hardwareModel)
        #endif
    }()

    /// "iPad16,1" is an iPad; every other model the iOS app runs on is an iPhone.
    static func handheldType(model: String) -> String {
        model.hasPrefix("iPad") ? "iPad" : "iPhone"
    }

    static func authorizationHeader(deviceID: String, token: String?) -> String {
        var parts = [
            "Client=\"\(appName)\"",
            "Device=\"\(deviceType)\"",
            "DeviceId=\"\(deviceID)\"",
            "Version=\"\(version)\"",
        ]
        if let token {
            parts.append("Token=\"\(token)\"")
        }
        return "MediaBrowser " + parts.joined(separator: ", ")
    }

    #if os(iOS)
    /// Not `UIDevice`, which is bound to the main actor; the Top Shelf client runs off it. A simulator
    /// reports the Mac's processor in `uname` and the model it stands for in its environment.
    private static var hardwareModel: String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] {
            return simulated
        }
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
    }
    #endif
}
