import Foundation
import Testing
@testable import Sodalite

/// What the Jellyfin dashboard shows for this app.
struct ClientIdentityTests {

    @Test("the app reports itself as Nexus with its own version on an Apple TV")
    func header() {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        #expect(!version.isEmpty)
        #expect(ClientIdentity.authorizationHeader(deviceID: "id", token: "T")
            == "MediaBrowser Client=\"Nexus\", Device=\"Apple TV\", DeviceId=\"id\", Version=\"\(version)\", Token=\"T\"")
    }

    @Test("a request without a sign-in carries no token")
    func headerWithoutToken() {
        #expect(!ClientIdentity.authorizationHeader(deviceID: "id", token: nil).contains("Token"))
    }

    @Test("the model tells an iPad from an iPhone", arguments: [
        ("iPad16,1", "iPad"), ("iPhone18,2", "iPhone"),
    ])
    func handheldType(model: String, expected: String) {
        #expect(ClientIdentity.handheldType(model: model) == expected)
    }

    /// A new key would make every install a new device on the server.
    @MainActor
    @Test("the device ID stays under its original key")
    func deviceIDKey() {
        #expect(JellyfinClient().deviceID == UserDefaults.standard.string(forKey: "Sodalite_DeviceID"))
    }
}
