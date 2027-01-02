import Foundation
import Observation

@Observable
final class LoginViewModel {
    var username = ""
    var password = ""
    var isLoading = false
    var errorMessage: String?
    var loginSucceeded = false

    var quickConnectCode: String?
    var isPollingQuickConnect = false

    // savedPassword set only for regular (non-Quick-Connect) logins; cached in keychain so Seerr can reuse it.
    var authResult: (server: JellyfinServer, user: JellyfinUser, token: String, savedPassword: String?)?

    let server: JellyfinServer
    /// This sign-in's own client (see `DependencyContainer.makeSignInClient`); never the live one.
    let signInClient: JellyfinClient

    private let authService: JellyfinAuthServiceProtocol
    private let keychainService: KeychainServiceProtocol
    private let dependencies: DependencyContainer
    /// Kept to backfill `primaryImageTag` from `/Users/Public`: some Jellyfin omit the tag on the auth response, else the avatar disappears after login.
    private let preSelectedUser: JellyfinUser?
    private var quickConnectSecret: String?
    /// Counts the times a code was asked for, so an answer that comes late is not taken for the current one.
    private var quickConnectAttempt = 0
    private var quickConnectTask: Task<Void, Never>?

    init(
        server: JellyfinServer,
        preSelectedUser: JellyfinUser? = nil,
        dependencies: DependencyContainer
    ) {
        self.server = server
        let signInClient = dependencies.makeSignInClient(for: server)
        self.signInClient = signInClient
        self.authService = JellyfinAuthService(client: signInClient)
        self.keychainService = dependencies.keychainService
        self.dependencies = dependencies
        self.preSelectedUser = preSelectedUser
        // Pre-fill username when picked from `/Users/Public`, leaving only the password to enter.
        if let preSelectedUser {
            self.username = preSelectedUser.name
        }
    }

    func login() async {
        guard !username.trimmingCharacters(in: .whitespaces).isEmpty else { return }

        isLoading = true
        errorMessage = nil

        do {
            let response = try await authService.login(username: username, password: password)
            authResult = (server, enriched(response.user), response.accessToken, password)
            isLoading = false
            loginSucceeded = true
        } catch {
            errorMessage = Self.trouble(error)
            isLoading = false
        }
    }

    /// Jellyfin says "Error processing request." to a wrong password and to an account that is switched off.
    private static func trouble(_ error: any Error) -> String {
        switch error as? APIError {
        case .unauthorized: String(localized: "login.trouble.password")
        case .httpError(403, _): String(localized: "login.trouble.account")
        default: ErrorText.user(for: error)
        }
    }

    /// Backfills `primaryImageTag` from the picker's user, but only when the IDs match so we never mislabel an avatar.
    private func enriched(_ user: JellyfinUser) -> JellyfinUser {
        guard user.primaryImageTag == nil,
              let preSelectedUser,
              preSelectedUser.id == user.id,
              let tag = preSelectedUser.primaryImageTag
        else { return user }
        return JellyfinUser(
            id: user.id,
            name: user.name,
            serverID: user.serverID,
            hasPassword: user.hasPassword,
            primaryImageTag: tag,
            policy: user.policy
        )
    }

    func startQuickConnect() async {
        errorMessage = nil
        quickConnectAttempt += 1
        let attempt = quickConnectAttempt

        do {
            let response = try await authService.initiateQuickConnect()
            // Left, or asked again, while the code was on its way.
            guard attempt == quickConnectAttempt else { return }
            quickConnectCode = response.code
            quickConnectSecret = response.secret
            isPollingQuickConnect = true
            startPolling()
        } catch {
            guard attempt == quickConnectAttempt else { return }
            errorMessage = (error as? APIError)?.isUnauthorized == true
                ? String(localized: "login.trouble.quickConnectOff") : ErrorText.user(for: error)
        }
    }

    func stopQuickConnect() {
        quickConnectAttempt += 1
        quickConnectTask?.cancel()
        quickConnectTask = nil
        isPollingQuickConnect = false
        quickConnectCode = nil
        quickConnectSecret = nil
    }

    private func startPolling() {
        quickConnectTask?.cancel()
        quickConnectTask = Task { [weak self] in
            guard let self, let secret = self.quickConnectSecret else { return }

            // Hard cap for servers that keep answering "not authorized" without ever invalidating the secret, so the UI can't show a dead code forever.
            let deadline = Date().addingTimeInterval(6 * 60)

            while !Task.isCancelled && self.isPollingQuickConnect {
                guard Date() < deadline else {
                    self.expireQuickConnect()
                    return
                }
                try? await Task.sleep(for: .seconds(3))
                guard !Task.isCancelled else { return }

                do {
                    let isAuthorized = try await self.authService.checkQuickConnect(secret: secret)
                    if isAuthorized {
                        self.isPollingQuickConnect = false
                        await self.authenticateQuickConnect()
                        return
                    }
                } catch let error as APIError where error.isNotFound || error.isUnauthorized {
                    // Server no longer knows the secret (expired/consumed); polling can't succeed, so surface it.
                    self.expireQuickConnect()
                    return
                } catch {
                    // Transient network error: keep polling.
                }
            }
        }
    }

    private func expireQuickConnect() {
        stopQuickConnect()
        errorMessage = String(
            localized: "login.quickConnect.expired",
            defaultValue: "The code expired. Request a new one."
        )
    }

    private func authenticateQuickConnect() async {
        guard let secret = quickConnectSecret else { return }

        isLoading = true
        errorMessage = nil

        do {
            let response = try await authService.authenticateWithQuickConnect(secret: secret)
            authResult = (server, enriched(response.user), response.accessToken, String?.none)
            isLoading = false
            loginSucceeded = true
        } catch {
            // The code is used up. Without it the page offers a new one.
            stopQuickConnect()
            errorMessage = ErrorText.user(for: error)
            isLoading = false
        }
    }

    func finalizeAuth() throws {
        guard let result = authResult else { return }
        try dependencies.saveSession(
            server: result.server,
            user: result.user,
            token: result.token,
            password: result.savedPassword
        )
    }
}
