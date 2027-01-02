import Foundation
import Testing
@testable import Sodalite

/// What the sign-in page says when the server refuses, and that Quick Connect never waits for nothing.
@Suite("Signing in")
@MainActor
struct LoginViewModelTests {
    /// Answers each path with a body or an error; a path it doesn't know is refused.
    private final class Server: HTTPClientProtocol, @unchecked Sendable {
        nonisolated(unsafe) var answers: [String: Result<String, APIError>] = [:]
        nonisolated(unsafe) var pause: Duration = .zero

        private func answer(_ endpoint: APIEndpoint) async throws -> Data {
            if pause > .zero { try? await Task.sleep(for: pause) }
            return try Data((answers[endpoint.path] ?? .failure(.unauthorized(message: nil))).get().utf8)
        }

        func request<T: Decodable>(
            baseURL: URL, endpoint: APIEndpoint, headers: [String: String], responseType: T.Type
        ) async throws -> T {
            try JSONDecoder().decode(T.self, from: await answer(endpoint))
        }

        func request(baseURL: URL, endpoint: APIEndpoint, headers: [String: String]) async throws {
            _ = try await answer(endpoint)
        }

        func requestData(
            baseURL: URL, endpoint: APIEndpoint, headers: [String: String]
        ) async throws -> (Data, HTTPURLResponse) {
            (try await answer(endpoint), HTTPURLResponse(url: baseURL, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
    }

    private let code = #"{"Code":"482913","Secret":"made-up","Authenticated":false}"#

    private func page(_ http: Server) -> LoginViewModel {
        let container = DependencyContainer(
            keychainService: InMemoryKeychain(), httpClient: http,
            defaults: UserDefaults(suiteName: "login-\(UUID().uuidString)")!
        )
        container.verifiesServerIdentity = false
        return LoginViewModel(
            server: JellyfinServer(id: "one", name: "Home", url: URL(string: "https://media.example.com")!),
            dependencies: container
        )
    }

    @Test func aRefusedPasswordIsNamed() async {
        let http = Server()
        http.answers["/Users/AuthenticateByName"] = .failure(.unauthorized(message: "Error processing request."))
        let login = page(http)
        login.username = "someone"
        await login.login()
        #expect(login.errorMessage == String(localized: "login.trouble.password"))
        #expect(!login.isLoading && !login.loginSucceeded)
    }

    @Test func anAccountThatIsOffIsNamed() async {
        let http = Server()
        http.answers["/Users/AuthenticateByName"] = .failure(.httpError(statusCode: 403, data: Data("Error processing request.".utf8)))
        let login = page(http)
        login.username = "someone"
        await login.login()
        #expect(login.errorMessage == String(localized: "login.trouble.account"))
    }

    @Test func quickConnectThatIsOffSaysSo() async {
        let login = page(Server())
        await login.startQuickConnect()
        #expect(login.errorMessage == String(localized: "login.trouble.quickConnectOff"))
        #expect(login.quickConnectCode == nil && !login.isPollingQuickConnect)
    }

    @Test func aCodeThatComesAfterLeavingIsDropped() async {
        let http = Server()
        http.answers["/QuickConnect/Initiate"] = .success(code)
        http.pause = .milliseconds(200)
        let login = page(http)
        let asked = Task { await login.startQuickConnect() }
        try? await Task.sleep(for: .milliseconds(50))
        login.stopQuickConnect()
        await asked.value
        #expect(login.quickConnectCode == nil && !login.isPollingQuickConnect)
    }

    @Test func anEmptyOrHTMLBodyIsNotShown() {
        #expect(APIError.httpError(statusCode: 502, data: Data("<html><body>Bad Gateway</body></html>".utf8)).errorDescription?.contains("<") == false)
    }
}
