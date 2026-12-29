import SwiftUI

/// Settings > Servers > Discovery Address: where the discovery service answers, for one Jellyfin server.
struct DiscoveryAddressView: View {
    let server: JellyfinServer

    @Environment(\.dependencies) private var dependencies
    @State private var text = ""
    @State private var hasLoaded = false

    /// Something was typed that is not an address. An empty field is fine: it means automatic.
    private var isUnreadable: Bool {
        !text.trimmingCharacters(in: .whitespaces).isEmpty && DiscoveryAddress.parse(text) == nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("settings.discovery.title")
                    .font(.largeTitle.bold())
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 8)
                Text(verbatim: server.name)
                    .font(.headline)
                TextField("192.168.1.2:8770", text: $text)
                    .textContentType(.URL)
                    .verbatimTextEntry(.url)
                Text(isUnreadable ? "settings.discovery.invalid" : "settings.discovery.footer")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .screenContentInset()
        }
        .onAppear {
            guard !hasLoaded else { return }
            hasLoaded = true
            text = dependencies.discoveryStore.enteredAddress(serverID: server.id)
        }
        // Applied on the way out, like the tab settings: typing passes through a lot of half addresses.
        .onDisappear {
            guard hasLoaded, !isUnreadable else { return }
            dependencies.discoveryStore.setAddress(text, serverID: server.id)
        }
    }
}
