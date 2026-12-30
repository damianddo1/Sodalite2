import Foundation

/// A launch option for scripted tests: `-readOnly`. It is not a setting and is never stored, so an
/// ordinary launch is always an ordinary launch.
///
/// While it is on, nothing that would change a server leaves the app: no request to Seerr, no watched mark,
/// no favorite, no resume position. It is refused in the one place all requests pass.
nonisolated enum ReadOnlyMode {
    static let argument = "-readOnly"
    static let isOn = ProcessInfo.processInfo.arguments.contains(argument)

    static func refuses(_ method: HTTPMethod) -> Bool { method != .get }

    private static let file = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
        .appendingPathComponent("read-only.txt")

    /// Says that the option took, so a script can check it before it presses anything.
    static func begin() {
        guard isOn, let file else { return }
        try? FileManager.default.removeItem(at: file)
        note("ready")
    }

    /// What was held back.
    static func note(_ line: String) {
        guard isOn, let file else { return }
        let line = Data("\(Int(Date.now.timeIntervalSince1970)) \(line)\n".utf8)
        guard let handle = try? FileHandle(forWritingTo: file) else {
            try? line.write(to: file)
            return
        }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: line)
    }
}
