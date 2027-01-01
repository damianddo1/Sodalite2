#if !os(tvOS)
import SwiftUI

/// Settings > Downloads (Sodalite#81): Wi-Fi only, storage used, delete this profile's downloads.
struct DownloadSettingsView: View {
    @Environment(\.dependencies) private var dependencies
    #if os(iOS)
    @Environment(\.phonePlaces) private var phonePlaces
    #endif
    @State private var confirmsDeleteAll = false
    /// Measured once per change, not per body pass (a directory walk).
    @State private var usage = DownloadStore.Usage(items: 0, bytes: 0)

    /// The ACTIVE profile only, like the Downloads tab: on a shared iPad one profile must not delete
    /// another's downloads from here.
    private var scope: DownloadCleanupScope? {
        dependencies.downloadStore.activeProfile.map { .profile(serverID: $0.serverID, userID: $0.userID) }
    }

    var body: some View {
        let prefs = dependencies.downloadPreferences
        ScrollView {
            SettingsRows(spacing: 8) {
                SettingsSubpageTitle("settings.downloads.title")
                    .padding(.bottom, 24)

                ValuePickerRow(
                    icon: "wifi",
                    title: "settings.downloads.wifiOnly",
                    subtitle: "settings.downloads.wifiOnly.subtitle",
                    options: [false, true],
                    selection: Binding(get: { prefs.wifiOnly }, set: { prefs.wifiOnly = $0 }),
                    label: { on in
                        on ? String(localized: "settings.playback.on", defaultValue: "On")
                           : String(localized: "settings.playback.off", defaultValue: "Off")
                    }
                )
                .settingsValueScope(.device)

                #if os(iOS)
                if PhoneLayout.isOn {
                    PhoneSettingsRow(title: Text("settings.downloads.storage")) {
                        PhoneSettingsValue(text: usage.bytes.formatted(.byteCount(style: .file)))
                    }
                    .accessibilityElement(children: .combine)
                    if let phonePlaces, phonePlaces.places.contains(.downloads) {
                        Button { phonePlaces.open(.downloads) } label: {
                            PhoneSettingsRow(title: Text("settings.downloads.titles")) { PhoneSettingsChevron() }
                        }
                        .buttonStyle(PhoneSettingsPress())
                    }
                } else {
                    storage
                }
                #else
                storage
                #endif

                Button(role: .destructive) { confirmsDeleteAll = true } label: {
                    Text("downloads.deleteAll").padding(.horizontal, 32).padding(.vertical, 12)
                }
                .buttonStyle(SettingsTileButtonStyle(isProminent: false))
                .frame(maxWidth: .infinity)
                .padding(.top, PhoneLayout.isOn ? 18 : 0)
                .disabled(usage.items == 0)
                #if os(iOS)
                .environment(\.isInPhoneSettingsCard, false)
                #endif
                .containerValue(\.isOutsideSettingsCard, true)
            }
            .modifier(DownloadSettingsInset())
        }
        // A running task keeps the network access it started with, so a change restarts them.
        .onChange(of: prefs.wifiOnly) { _, _ in
            Task { await dependencies.downloadManager?.applyNetworkPolicy() }
        }
        .task(id: dependencies.downloadStore.items.count) { measure() }
        .alert("downloads.deleteAll.confirm.title", isPresented: $confirmsDeleteAll) {
            Button("downloads.deleteAll", role: .destructive) {
                guard let scope else { return }
                Task {
                    await DownloadCleanup.perform(scope, store: dependencies.downloadStore,
                                                  manager: dependencies.downloadManager)
                    measure()
                }
            }
            Button("common.cancel", role: .cancel) {}
        } message: {
            Text("downloads.deleteAll.confirm.body \(usage.items) \(usage.bytes.formatted(.byteCount(style: .file)))")
        }
    }

    private var storage: some View {
        HStack {
            Label("settings.downloads.storage", systemImage: "internaldrive")
            Spacer()
            Text(usage.bytes.formatted(.byteCount(style: .file)))
                .foregroundStyle(.secondary)
        }
        .padding()
    }

    private func measure() {
        guard let scope else { usage = .init(items: 0, bytes: 0); return }
        usage = DownloadCleanup.usage(scope, store: dependencies.downloadStore)
    }
}

private struct DownloadSettingsInset: ViewModifier {
    func body(content: Content) -> some View {
        if PhoneLayout.isOn { content.screenContentInset() } else { content.padding() }
    }
}
#endif
