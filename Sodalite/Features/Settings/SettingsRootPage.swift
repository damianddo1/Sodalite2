#if os(tvOS)
import SwiftUI

/// Settings on Apple TV: who is watching at the top, then the groups in two columns.
///
/// It all fits on one screen, so there is nothing to scroll and nothing that can bounce.
struct SettingsRootPage: View {
    let onSignOut: () -> Void
    let isBusy: Bool

    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies

    private static let groups: [[SettingsPage]] = [
        [.general, .appearance],
        [.playback, .subtitlesAndAudio],
        [.homeAndTabs, .stats],
        [.data, .about],
    ]

    var body: some View {
        VStack(spacing: 40) {
            profileCard
            VStack(spacing: 24) {
                ForEach(Self.groups, id: \.self) { pair in
                    HStack(spacing: 24) {
                        ForEach(pair, id: \.self) { SettingsGlassTile(page: $0) }
                    }
                    .focusSection()
                }
            }
        }
        .padding(.top, 20)
        .screenContentInset()
        .frame(maxHeight: .infinity, alignment: .top)
        .settingsBackdrop()
    }

    private var profileCard: some View {
        HStack(spacing: 32) {
            ProfileAvatar(
                name: appState.activeUser?.name ?? "",
                url: appState.activeUser.flatMap {
                    dependencies.activeProfileAvatarURL(userID: $0.id, tag: $0.primaryImageTag)
                }
            )
            .frame(width: 112, height: 112)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 14) {
                    Text(appState.activeUser?.name ?? "").font(AppType.rowTitle)
                    if dependencies.storeKitService.isSupporter {
                        Image("PremiumBadge")
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 44, height: 44)
                            .accessibilityLabel(Text(String(localized: "support.pack.unlocked", defaultValue: "Unlocked")))
                    }
                }
                Text(appState.activeServer?.name ?? "")
                    .font(AppType.cardSubtitle)
                    .foregroundStyle(.white.opacity(0.66))
            }
            .lineLimit(1)

            Spacer(minLength: 24)

            HStack(spacing: 14) {
                Button { appState.requestProfilePicker = true } label: { Text("settings.card.switchProfile") }
                SettingsPageLink(page: .servers) { Text(SettingsPage.servers.title) }
                SettingsPageLink(page: .seerr) { Text(SettingsPage.seerr.title) }
                Button(action: onSignOut) { Text("settings.logout") }
                    .disabled(isBusy)
            }
            .buttonStyle(SettingsCardButtonStyle())
        }
        .padding(.horizontal, 34)
        .padding(.vertical, 26)
        .appGlass(in: RoundedRectangle(cornerRadius: 34), shade: 0.12)
        .focusSection()
    }
}

/// A plain word on the card until it is focused: the card is the glass, and glass does not go on glass.
private struct SettingsCardButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppType.button)
            .lineLimit(1)
            .foregroundStyle(isFocused ? Color(red: 0.043, green: 0.043, blue: 0.059) : .white.opacity(0.9))
            .padding(.horizontal, 28)
            .frame(height: 66)
            .background { Capsule().fill(.white.opacity(isFocused ? 0.95 : 0.08)) }
            .focusResponse(.chip, isFocused: isFocused)
    }
}
#endif
