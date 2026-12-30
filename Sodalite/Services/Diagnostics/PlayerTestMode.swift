import Foundation

/// A launch option for scripted player tests: `-playerTest`. It is not a setting and is never stored,
/// so an ordinary launch is always an ordinary launch.
///
/// While it is on, nothing about a playback leaves the app. Every write to a server is refused where
/// all requests pass, except the two that playing needs and that keep no history. Trakt does not
/// sync at all: a sync moves its cursors on even when single writes in it failed, so a refused write
/// would be a lost one.
nonisolated enum PlayerTestMode {
    static let argument = "-playerTest"
    static let isOn = ProcessInfo.processInfo.arguments.contains(argument)
    /// `-playerTestFromStart`: titles start at 0:00, so runs compare however far a title has been watched since.
    static let startsOver = isOn && ProcessInfo.processInfo.arguments.contains("-playerTestFromStart")

    /// Whether a request must not go out during a test.
    static func refuses(method: HTTPMethod, path: String) -> Bool {
        switch method {
        case .get: false
        // Asks how a title can be played.
        case .post: !path.hasSuffix("/PlaybackInfo")
        // Ends this device's own transcode.
        case .delete: !path.hasSuffix("/Videos/ActiveEncodings")
        default: true
        }
    }
}
