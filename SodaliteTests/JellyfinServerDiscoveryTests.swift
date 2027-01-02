import Testing
import Foundation
@testable import Sodalite

@MainActor
struct JellyfinServerDiscoveryTests {
    private func data(_ json: String) -> Data { Data(json.utf8) }

    @Test func validReply_decodesAllFields() {
        let server = JellyfinServerDiscovery.decodeReply(
            from: data(#"{"Address":"http://192.168.1.10:8096","Id":"abc123","Name":"Wohnzimmer"}"#)
        )
        #expect(server?.id == "abc123")
        #expect(server?.name == "Wohnzimmer")
        #expect(server?.address.absoluteString == "http://192.168.1.10:8096")
    }

    @Test func emptyName_fallsBackToJellyfin() {
        let server = JellyfinServerDiscovery.decodeReply(
            from: data(#"{"Address":"http://192.168.1.10:8096","Id":"abc123","Name":""}"#)
        )
        #expect(server?.name == "Jellyfin")
    }

    @Test func missingID_returnsNil() {
        #expect(JellyfinServerDiscovery.decodeReply(
            from: data(#"{"Address":"http://192.168.1.10:8096","Name":"X"}"#)
        ) == nil)
    }

    @Test func emptyAddress_returnsNil() {
        #expect(JellyfinServerDiscovery.decodeReply(
            from: data(#"{"Address":"","Id":"abc123","Name":"X"}"#)
        ) == nil)
    }

    @Test func malformedJSON_returnsNil() {
        #expect(JellyfinServerDiscovery.decodeReply(from: data("not json")) == nil)
    }

    private let home = LocalSubnet(address: LocalSubnet.parseIPv4("192.168.1.23")!, mask: 0xFFFF_FF00)

    private func address(_ named: String, from sender: String) -> String? {
        JellyfinServerDiscovery.decodeReply(
            from: data(#"{"Address":"\#(named)","Id":"a","Name":"X"}"#),
            sender: LocalSubnet.parseIPv4(sender), subnets: [home]
        )?.address.absoluteString
    }

    @Test("a container's own address gives way to the one the reply came from")
    func containerAddress() {
        #expect(address("http://172.17.0.13:8096", from: "192.168.1.50") == "http://192.168.1.50:8096")
        #expect(address("http://127.0.0.1:8096/jellyfin", from: "192.168.1.50") == "http://192.168.1.50:8096/jellyfin")
    }

    @Test("an address that works, a name and a public address stay", arguments: [
        "http://192.168.1.50:8096", "http://192.168.1.60:8096", "https://media.example.com", "http://203.0.113.5:8096",
    ])
    func addressStays(named: String) {
        #expect(address(named, from: "192.168.1.50") == named)
    }

    @Test("every address nearby is asked, never this device, and a large network stays small")
    func neighbours() {
        let all = home.neighbours.map(LocalSubnet.format)
        #expect(all.count == 253 && all.first == "192.168.1.1" && all.last == "192.168.1.254")
        #expect(!all.contains("192.168.1.23"))
        let large = LocalSubnet(address: LocalSubnet.parseIPv4("10.0.7.9")!, mask: 0xFF00_0000)
        #expect(large.neighbours.count == 253 && large.neighbours.allSatisfy { $0 >> 8 == 0x0A0007 })
        #expect(LocalSubnet(address: 1, mask: .max).neighbours.isEmpty)
        #expect(LocalSubnet(address: LocalSubnet.parseIPv4("192.168.1.2")!, mask: 0xFFFF_FFFC).neighbours.count == 1)
    }
}
