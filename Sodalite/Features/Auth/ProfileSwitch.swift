import Foundation

/// Switching to a remembered profile, PIN included. The Choose Profile page and the list under the top
/// bar's picture both go through here.
@MainActor
struct ProfileSwitch {
    let dependencies: DependencyContainer
    let appState: AppState
    let server: JellyfinServer

    /// The profile the active session points at. `AppState.activeUser` may not be populated at the picker,
    /// so the keychain is read for this server directly.
    var activeUserID: String? {
        try? dependencies.keychainService.loadString(for: KeychainKeys.userID(serverID: server.id))
    }

    /// An entry-locked profile always costs the PIN, a locked-in one enters free, and an open one costs it
    /// only as the far side of the leave-lock.
    func isAllowed(_ user: RememberedUser) async -> Bool {
        guard dependencies.parentalGateRequired(forActivatingUserID: user.id, serverID: server.id) else { return true }
        return await dependencies.parentalGate.challenge(
            reason: dependencies.parentalGateReason(forActivatingUserID: user.id, serverID: server.id))
    }

    /// Adding a profile or a server, which a child behind the PIN may not.
    func isAllowedToManage() async -> Bool {
        guard dependencies.parentalControlsActive() else { return true }
        return await dependencies.parentalGate.challenge(reason: .serverManagement)
    }

    /// `rejected` runs when the server turns the saved sign-in down later on.
    func perform(_ user: RememberedUser, rejected: @escaping () -> Void = {}) throws {
        // switchToUser drops the image cache itself; filter pages need no wipe, they carry the identity that fetched them.
        try dependencies.switchToUser(user, server: server)
        let jf = JellyfinUser(
            id: user.id,
            name: user.name,
            serverID: server.id,
            hasPassword: nil,
            primaryImageTag: user.imageTag,
            policy: nil
        )
        // Read the server back rather than reusing the captured copy: an iCloud record applied
        // since this view was built may have changed its URL slots (Sodalite#45).
        appState.setAuthenticated(server: dependencies.activeServer ?? server, user: jf)

        // Restore this profile's own remembered Seerr session (else Catalog shows the "set up Seerr" empty state).
        // allowLegacyFallback mirrors AppRouter launch-restore: a pre-0.3.0 install on the picker has only the legacy global Seerr entry, else it never bridges to a scoped copy here.
        Task {
            await dependencies.applySeerrSession(
                forJellyfinUserID: user.id, jellyfinServerID: server.id, allowLegacyFallback: true)
        }
        // Backfill missing PrimaryImageTag + the server-side Policy block (drives the File Management gate) from /Users/Me, else the delete button stays hidden after switching back.
        Task {
            // Fetch + persistence live in the container; only the refreshed user is applied here.
            switch await dependencies.refreshActiveUserDetails(expectedUserID: user.id, serverID: server.id) {
            case .kept(let fresh):
                if let fresh { appState.activeUser = fresh }
            case .rejected:
                // The picked profile's token is dead and no password could replace it, so the container
                // dropped it. Hand routing back to AppRouter, which lands on this server's picker again,
                // where the notice is shown (Sodalite#90).
                dependencies.requestSessionReroute()
                rejected()
            }
        }
    }
}
