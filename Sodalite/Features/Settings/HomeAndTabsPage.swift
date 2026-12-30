#if os(tvOS)
import SwiftUI

/// Home's rows, the top bar's tabs, the one switch people look for, and the way back to how it was.
struct HomeAndTabsPage: View {
    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @State private var combines = false
    @State private var confirmsReset = false
    @AppStorage(MoviesRowsTrial.key) private var triesNewRows = false

    private var scope: String { appState.profileKey?.storageScope ?? "" }

    var body: some View {
        SettingsTilePage(title: "settings.group.homeTabs") {
            SettingsGlassTile(page: .homeRows)
            SettingsGlassTile(page: .tabs)
            Button(action: toggleCombining) {
                HStack {
                    SettingsTileLabel(
                        icon: "arrow.triangle.merge", title: "home.customize.mergeCwNextUp",
                        detail: Text("home.customize.mergeCwNextUp.subtitle")
                    )
                    Text(combines
                        ? String(localized: "common.on", defaultValue: "On")
                        : String(localized: "common.off", defaultValue: "Off"))
                        .font(AppType.button)
                        .foregroundStyle(.white.opacity(combines ? 1 : 0.6))
                }
            }
            .buttonStyle(SettingsGlassTileStyle())
            // Only while the two versions are being compared, so its words are not translated.
            Button { triesNewRows.toggle() } label: {
                HStack {
                    SettingsTileLabel(
                        icon: "rectangle.grid.1x2", title: "New Movies Rows (Test)",
                        detail: Text(verbatim: "A second way of drawing the Movies page")
                    )
                    Text(triesNewRows
                        ? String(localized: "common.on", defaultValue: "On")
                        : String(localized: "common.off", defaultValue: "Off"))
                        .font(AppType.button)
                        .foregroundStyle(.white.opacity(triesNewRows ? 1 : 0.6))
                }
            }
            .buttonStyle(SettingsGlassTileStyle())
            Button { confirmsReset = true } label: {
                SettingsTileLabel(
                    icon: "arrow.counterclockwise", title: "settings.arrange.reset.action",
                    detail: Text("settings.homeTabs.reset.detail")
                )
            }
            .buttonStyle(SettingsGlassTileStyle())
        }
        .onAppear { combines = HomeRowConfig.mergeContinueWatchingNextUp(scope: scope) }
        .alert("settings.arrange.reset.title", isPresented: $confirmsReset) {
            Button("settings.arrange.reset.action", role: .destructive, action: reset)
            Button("common.cancel", role: .cancel) {}
        } message: {
            Text("settings.homeTabs.reset.message")
        }
    }

    private func toggleCombining() {
        combines.toggle()
        HomeRowConfig.setMergeContinueWatchingNextUp(combines, scope: scope)
        NotificationCenter.default.post(name: .homeConfigDidChange, object: nil)
    }

    /// Hiding a tab can be a parental measure, so a protected profile proves itself first, as it
    /// does for the tabs' own page.
    private func reset() {
        Task {
            if SettingsPage.tabs.needsPIN(dependencies) {
                // The alert is still on its way out, and nothing can go up before it is gone.
                try? await Task.sleep(for: .milliseconds(300))
                guard await dependencies.parentalGate.challenge(reason: .openParentalSettings) else { return }
            }
            HomeArrangementReset.home(scope: scope)
            HomeArrangementReset.tabs(dependencies.appearancePreferences)
            combines = false
            NotificationCenter.default.post(name: .homeConfigDidChange, object: nil)
        }
    }
}
#endif
