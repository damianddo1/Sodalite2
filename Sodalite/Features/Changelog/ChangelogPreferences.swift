import Foundation

/// Decides whether WhatsNewView fires after the splash via lastSeenVersion upgrade detection: no notes for the running version → no; same version → no; other version w/ non-empty stamp → show once; empty stamp + fresh install → silent stamp; empty stamp + existing user → show (pre-Changelog upgrade).
/// `isExistingUser` discriminator passed by AppRouter from appState.isAuthenticated, separates "first install" from "upgrade from pre-Changelog build".
enum ChangelogPreferences {
    private static let storeKey = "changelog.lastSeenVersion"

    private static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    }

    private static var lastSeenVersion: String {
        UserDefaults.standard.string(forKey: storeKey) ?? ""
    }

    /// Nexus's notes for the running version, nil when it has none.
    static var currentNotes: ChangelogEntry? { Changelog.notes(for: currentVersion) }

    /// Should WhatsNewView fire on this launch?
    /// - Parameter isExistingUser: authenticated when checked; discriminates empty `lastSeenVersion` as "first install" vs "pre-Changelog upgrade".
    static func shouldShowOnLaunch(isExistingUser: Bool) -> Bool {
        shouldShow(
            lastSeen: lastSeenVersion, current: currentVersion,
            hasNotes: currentNotes != nil, isExistingUser: isExistingUser)
    }

    static func shouldShow(lastSeen: String, current: String, hasNotes: Bool, isExistingUser: Bool) -> Bool {
        guard hasNotes, lastSeen != current else { return false }
        // No prior stamp: show only for upgraders, not fresh installs.
        return lastSeen.isEmpty ? isExistingUser : true
    }

    /// Stamps the current version so the modal won't show again until another upgrade. Also called when
    /// there was nothing to show: a stamp left over from Sodalite would hide the Nexus release that
    /// reaches the same number.
    static func markCurrentSeen() {
        UserDefaults.standard.set(currentVersion, forKey: storeKey)
    }
}
