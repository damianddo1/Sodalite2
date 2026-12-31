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
    @FocusState private var focus: CardButton?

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
                Button { appState.requestProfilePicker = true } label: {
                    label("settings.card.switchProfile", .profiles) { Image(systemName: "person.2") }
                }
                .focused($focus, equals: .profiles)
                SettingsPageLink(page: .servers) {
                    label(SettingsPage.servers.title, .servers) { Image(systemName: "server.rack") }
                }
                .focused($focus, equals: .servers)
                SettingsPageLink(page: .seerr) {
                    label(SettingsPage.seerr.title, .seerr) { SeerrMark(isColored: focus == .seerr) }
                }
                .focused($focus, equals: .seerr)
                Button(action: onSignOut) {
                    label("settings.logout", .signOut) { Image(systemName: "rectangle.portrait.and.arrow.right") }
                }
                .focused($focus, equals: .signOut)
                .disabled(isBusy)
            }
            .buttonStyle(PlainPressStyle())
            .loopsFocus(isBusy ? [.profiles, .servers, .seerr] : CardButton.allCases, $focus, axis: .horizontal)
        }
        .padding(.horizontal, 34)
        .padding(.vertical, 26)
        .appGlass(in: RoundedRectangle(cornerRadius: 34), shade: 0.12, isDrawn: true)
        .focusSection()
    }

    private func label(
        _ title: LocalizedStringKey, _ button: CardButton, @ViewBuilder icon: () -> some View
    ) -> some View {
        WideningIcon(title: Text(title), height: 72, isFocused: focus == button, icon: icon)
    }
}

private enum CardButton: Hashable, CaseIterable { case profiles, servers, seerr, signOut }

/// Seerr's own logo: its outline in white beside the other icons, its own colours when it is selected.
private struct SeerrMark: View {
    let isColored: Bool

    var body: some View {
        ZStack {
            Image("SeerrLogoWhite").resizable().opacity(isColored ? 0 : 0.94)
            Image("SeerrLogo").resizable().opacity(isColored ? 1 : 0)
        }
        .frame(width: 36, height: 36)
    }
}
#endif
