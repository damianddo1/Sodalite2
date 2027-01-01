#if os(tvOS) || os(iOS)
import AetherEngine
import SwiftUI

/// Every page Settings opens on Apple TV and the iPhone, with what its tile says. One list, so a page is named,
/// guarded and opened the same way wherever its tile stands.
enum SettingsPage: Hashable {
    // The profile card
    case servers, seerr
    // The grid
    case general, appearance, playback, subtitlesAndAudio, homeAndTabs, stats, data, about
    // Inside the groups
    case profile, parental, cloudSync, trakt
    case playerControls
    case homeRows, tabs
    case storedData, log
    case changelog, licenses
    #if os(iOS)
    case downloads
    #else
    case privacy
    #endif

    var icon: String {
        switch self {
        case .servers: "server.rack"
        case .seerr: "tray.and.arrow.down"
        case .general: "gearshape"
        case .appearance: "paintpalette"
        case .playback: "play.circle"
        case .subtitlesAndAudio: "captions.bubble"
        case .homeAndTabs: "square.grid.2x2"
        case .stats: "chart.bar.xaxis"
        case .data: "internaldrive"
        case .about: "info.circle"
        case .profile: "person.2"
        case .parental: "lock.shield"
        case .cloudSync: "icloud"
        case .trakt: "arrow.triangle.2.circlepath"
        case .playerControls: "slider.horizontal.below.rectangle"
        case .homeRows: "rectangle.grid.1x2"
        case .tabs: "rectangle.3.group"
        case .storedData: "internaldrive"
        case .log: "text.alignleft"
        case .changelog: "sparkles"
        case .licenses: "doc.text"
        #if os(iOS)
        case .downloads: "arrow.down.circle"
        #else
        case .privacy: "hand.raised"
        #endif
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .servers: "settings.card.servers"
        case .seerr: "settings.seerr.title"
        case .general: "settings.group.general"
        case .appearance: "settings.appearance.title"
        case .playback: "settings.section.playback"
        case .subtitlesAndAudio: "settings.group.subtitlesAudio"
        case .homeAndTabs: "settings.group.homeTabs"
        case .stats: "settings.stats.title"
        case .data: "settings.group.data"
        case .about: "settings.group.about"
        case .profile: "settings.profile.title"
        case .parental: "settings.parental.title"
        case .cloudSync: "settings.cloudSync.title"
        case .trakt: "settings.trakt.title"
        case .playerControls: "settings.playerControls.title"
        case .homeRows: "settings.homeRows.title"
        #if os(iOS)
        case .tabs: "settings.shownPages.title"
        #else
        case .tabs: "settings.tabs.title"
        #endif
        case .storedData: "settings.cachedData.title"
        case .log: "settings.log.title"
        case .changelog: "settings.changelog.title"
        case .licenses: "settings.licenses.title"
        #if os(iOS)
        case .downloads: "settings.downloads.title"
        #else
        case .privacy: "settings.privacy.title"
        #endif
        }
    }

    func detail(isSeerrConnected: Bool, isTraktConnected: Bool) -> LocalizedStringKey {
        switch self {
        case .servers: "multiServer.settings.entry.subtitle"
        case .seerr: isSeerrConnected ? "settings.seerr.subtitle.connected" : "settings.seerr.subtitle.notConnected"
        case .general: "settings.group.general.detail"
        case .appearance: "settings.appearance.subtitle.short"
        case .playback: "settings.group.playback.detail"
        case .subtitlesAndAudio: "settings.group.subtitlesAudio.detail"
        case .homeAndTabs: "settings.group.homeTabs.detail"
        case .stats: "settings.stats.subtitle"
        case .data: "settings.group.data.detail"
        case .about: "settings.group.about.detail"
        case .profile: "settings.profile.subtitle"
        case .parental: "settings.parental.subtitle"
        case .cloudSync: "settings.cloudSync.subtitle"
        case .trakt: isTraktConnected ? "settings.trakt.subtitle.connected" : "settings.trakt.subtitle.notConnected"
        case .playerControls: "settings.playerControls.subtitle"
        case .homeRows: "settings.homeRows.detail"
        #if os(iOS)
        case .tabs: "settings.shownPages.subtitle"
        #else
        case .tabs: "settings.tabs.subtitle.order"
        #endif
        case .storedData: "settings.cachedData.subtitle"
        case .log: "settings.log.subtitle"
        case .changelog: "settings.changelog.subtitle"
        case .licenses: "settings.licenses.subtitle"
        #if os(iOS)
        case .downloads: "settings.downloads.subtitle"
        #else
        case .privacy: "settings.privacy.subtitle"
        #endif
        }
    }

    /// What the Guardian PIN prompt says for the pages it stands in front of; nil for the open ones.
    var pinReason: PINReason? {
        switch self {
        case .servers, .cloudSync: .serverManagement
        case .profile, .parental, .seerr, .trakt, .tabs: .openParentalSettings
        default: nil
        }
    }

    /// Parental controls ask whatever profile is active: the one screen that can switch the lock off
    /// must not be open just because an adult's profile is on screen. The others ask only for a
    /// protected profile.
    @MainActor
    func needsPIN(_ dependencies: DependencyContainer) -> Bool {
        guard pinReason != nil else { return false }
        return self == .parental ? dependencies.isGuardianPINSet() : dependencies.parentalGateRequiredForSessionAction()
    }

    @MainActor @ViewBuilder
    var destination: some View {
        switch self {
        case .servers: ServerManagementView()
        case .seerr: SeerrSettingsView()
        case .general: SettingsGeneralPage()
        case .appearance: AppearanceSettingsView()
        case .playback: PlaybackSettingsView(part: .playback)
        case .subtitlesAndAudio: PlaybackSettingsView(part: .subtitlesAndAudio)
        #if os(tvOS)
        case .homeAndTabs: HomeAndTabsPage()
        case .tabs: TabVisibilitySettingsView()
        case .privacy: PrivacyPolicyPage()
        #else
        case .homeAndTabs: HomeCustomizeView()
        case .tabs: PhoneShownPages()
        case .downloads: DownloadSettingsView()
        #endif
        case .stats: WatchStatsView()
        case .data: SettingsDataPage()
        case .about: SettingsAboutPage()
        case .profile: ProfileSettingsView()
        case .parental: ParentalControlsSettingsView()
        case .cloudSync: CloudSyncSettingsView()
        case .trakt: TraktSettingsView()
        case .playerControls: PlayerControlsSettingsView()
        case .homeRows: HomeCustomizeView()
        case .storedData: CachedDataView()
        case .log: DiagnosticLogView()
        case .changelog: ChangelogListView()
        case .licenses: LicensesView()
        }
    }
}

#if os(tvOS)
// MARK: - Tiles

/// Opens a settings page, past the PIN where the page has one.
struct SettingsPageLink<Label: View>: View {
    let page: SettingsPage
    @ViewBuilder let label: () -> Label

    @Environment(\.dependencies) private var dependencies
    @State private var isOpen = false

    var body: some View {
        Button(action: open, label: label)
            .navigationDestination(isPresented: $isOpen) {
                Group {
                    // Appearance is where the background is chosen, so it shows the chosen one.
                    if page == .appearance { page.destination } else { page.destination.settingsBackdrop() }
                }
                    .hidesShellTabBar()
                    .themedNavigationDestination()
            }
    }

    private func open() {
        guard let reason = page.pinReason, page.needsPIN(dependencies) else { isOpen = true; return }
        Task {
            if await dependencies.parentalGate.challenge(reason: reason) { isOpen = true }
        }
    }
}

/// A glass tile: an icon, a title and one line about it.
struct SettingsGlassTile: View {
    let page: SettingsPage

    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies

    var body: some View {
        SettingsPageLink(page: page) {
            SettingsTileLabel(
                icon: page.icon, title: page.title,
                detail: Text(page.detail(
                    isSeerrConnected: appState.isSeerrConnected,
                    isTraktConnected: dependencies.trakt.isConnected
                ))
            )
        }
        .buttonStyle(SettingsGlassTileStyle())
    }
}

struct SettingsTileLabel: View {
    let icon: String
    let title: LocalizedStringKey
    let detail: Text

    var body: some View {
        HStack(spacing: 26) {
            Image(systemName: icon)
                .font(.system(size: 36, weight: .medium))
                .frame(width: 56)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(AppType.button)
                detail.font(AppType.cardSubtitle).foregroundStyle(.white.opacity(0.66))
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
    }
}

struct SettingsGlassTileStyle: ButtonStyle {
    static let height: CGFloat = 122
    @Environment(\.isFocused) private var isFocused
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white.opacity(isEnabled ? 1 : 0.4))
            .padding(.horizontal, 30)
            .frame(maxWidth: .infinity, minHeight: Self.height, alignment: .leading)
            .background { RoundedRectangle(cornerRadius: 26).fill(.white.opacity(isFocused ? 0.16 : 0)) }
            .appGlass(in: RoundedRectangle(cornerRadius: 26), shade: 0.12, isDrawn: true)
            .overlay(MediaFocusRing(cornerRadius: 26, isFocused: isFocused))
            .focusResponse(.row, isFocused: isFocused)
    }
}

// MARK: - Page

/// A page of settings tiles: its name, then the tiles, on the backdrop the browse pages have.
struct SettingsTilePage<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                SettingsPageTitle(title)
                content()
            }
            .screenContentInset()
        }
        .scrollClipDisabled()
        .hidesNavigationBarChrome()
    }
}

private struct SettingsBackdrop: ViewModifier {
    @State private var stage = ArtworkStage()

    func body(content: Content) -> some View {
        content.background {
            HomeBackdrop(stage: stage, heroURL: nil, isDeep: true, backdropURL: { _ in nil }, onLight: { _ in })
                .ignoresSafeArea()
        }
    }
}

extension View {
    func settingsBackdrop() -> some View { modifier(SettingsBackdrop()) }
}

#endif

// MARK: - Groups

struct SettingsGeneralPage: View {
    @Environment(\.dependencies) private var dependencies

    var body: some View {
        SettingsTilePage(title: "settings.group.general") {
            SettingsGlassTile(page: .profile)
            SettingsGlassTile(page: .parental)
            if dependencies.cloudSync != nil { SettingsGlassTile(page: .cloudSync) }
            if dependencies.trakt.isAvailable { SettingsGlassTile(page: .trakt) }
            #if os(iOS)
            SettingsGlassTile(page: .tabs)
            #endif
        }
    }
}

struct SettingsDataPage: View {
    @Environment(\.dependencies) private var dependencies
    @Environment(\.settingsReset) private var reset
    @State private var state = RefreshState.idle

    private enum RefreshState { case idle, running, done, unreachable }

    var body: some View {
        SettingsTilePage(title: "settings.group.data") {
            Button(action: refresh) {
                SettingsTileLabel(icon: "arrow.clockwise", title: "settings.refresh.title", detail: Text(refreshDetail))
            }
            .buttonStyle(SettingsGlassTileStyle())
            SettingsGlassTile(page: .storedData)
            SettingsGlassTile(page: .log)
            Button { reset?.ask() } label: {
                SettingsTileLabel(
                    icon: "arrow.counterclockwise", title: "settings.reset.button",
                    detail: Text(PhoneLayout.isPad ? "settings.reset.detail.phone.ipad" : PhoneLayout.isOn ? "settings.reset.detail.phone" : "settings.reset.detail")
                )
            }
            .buttonStyle(SettingsGlassTileStyle())
            .disabled(reset?.isRunning ?? true)
        }
    }

    private var refreshDetail: LocalizedStringKey {
        switch state {
        case .idle: "settings.refresh.detail"
        case .running: "settings.refresh.running"
        case .done: "settings.refresh.done"
        case .unreachable: "settings.refresh.unreachable"
        }
    }

    /// Not disabled while it runs: a tile that goes dead under the focus sends the focus elsewhere.
    private func refresh() {
        guard state != .running else { return }
        state = .running
        Task { state = await dependencies.refreshLibrary() ? .done : .unreachable }
    }
}

struct SettingsAboutPage: View {
    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @Environment(\.openURL) private var openURL

    var body: some View {
        SettingsTilePage(title: "settings.group.about") {
            SettingsGlassTile(page: .changelog)
            SettingsGlassTile(page: .licenses)
            #if os(tvOS)
            SettingsGlassTile(page: .privacy)
            facts.padding(.top, 28)
            Text("settings.about.tmdbAttribution")
                .font(AppType.cardSubtitle)
                .foregroundStyle(.white.opacity(0.5))
                .frame(maxWidth: 900, alignment: .leading)
            #else
            Button { openURL(PrivacyPolicy.url) } label: {
                PhoneSettingsRow(title: Text("settings.privacy.title"), detail: Text("settings.privacy.subtitle")) {
                    Image(systemName: "arrow.up.right").font(.system(size: 13, weight: .semibold)).opacity(0.5)
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(PhoneSettingsPress())
            .accessibilityAddTraits(.isLink)
            Color.clear.frame(height: 18).containerValue(\.isOutsideSettingsCard, true)
            facts
            Text("settings.about.tmdbAttribution")
                .phoneText(.cardDetail)
                .foregroundStyle(.white.opacity(0.55))
                .padding(.top, 14)
                .padding(.horizontal, 4)
                .containerValue(\.isOutsideSettingsCard, true)
            #endif
        }
    }

    #if os(iOS)
    @ViewBuilder
    private var facts: some View {
        fact("settings.about.version", "Nexus \(Self.info("CFBundleShortVersionString")) (\(Self.info("CFBundleVersion")))")
        fact("settings.about.engine", "AetherEngine \(AetherEngine.version)")
        if let server = appState.activeServer {
            if let version = server.version { fact("settings.about.serverVersion", version) }
            fact("settings.about.serverAddress", server.url.host ?? "")
        }
    }

    private func fact(_ label: LocalizedStringKey, _ value: String) -> some View {
        PhoneSettingsRow(title: Text(label)) { PhoneSettingsValue(text: value) }
            .accessibilityElement(children: .combine)
    }
    #else
    private var facts: some View {
        HStack(alignment: .top, spacing: 64) {
            Image("Logo")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 92, height: 92)
                .accessibilityHidden(true)
            fact("settings.about.version", "Nexus \(Self.info("CFBundleShortVersionString")) (\(Self.info("CFBundleVersion")))")
            // A playback report is read against the engine's version, not the app's (AetherPlayer#7).
            fact("settings.about.engine", "AetherEngine \(AetherEngine.version)")
            if let server = appState.activeServer {
                if let version = server.version { fact("settings.about.serverVersion", version) }
                fact("settings.about.serverAddress", server.url.host ?? "")
            }
        }
    }

    private func fact(_ label: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(AppType.cardSubtitle).foregroundStyle(.white.opacity(0.5))
            Text(verbatim: value).font(AppType.cardTitle).monospacedDigit()
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    #endif

    private static func info(_ key: String) -> String {
        Bundle.main.infoDictionary?[key] as? String ?? "1"
    }
}

/// Apple asks for a way to the policy inside the app (rule 5.1.1).
enum PrivacyPolicy {
    static let url = URL(string: "https://github.com/damianddo1/Nexus-for-Jellyfin/blob/main/PRIVACY.md")!
}

#if os(tvOS)
/// Apple TV has no browser, so the policy opens on the phone.
struct PrivacyPolicyPage: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 36) {
            SettingsSubpageTitle("settings.privacy.title")
            Text("settings.privacy.scan")
                .font(AppType.cardTitle)
                .multilineTextAlignment(.center)
            if let code = TraktSettingsView.qrImage(for: PrivacyPolicy.url.absoluteString) {
                Image(uiImage: code)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 380, height: 380)
                    .padding(28)
                    .background(.white, in: RoundedRectangle(cornerRadius: 24))
                    .accessibilityHidden(true)
            }
            Text(verbatim: PrivacyPolicy.url.absoluteString.replacingOccurrences(of: "https://", with: ""))
                .font(AppType.cardSubtitle)
                .foregroundStyle(.white.opacity(0.66))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Something has to hold the focus, or Back would leave the app.
        .focusable()
        .hidesNavigationBarChrome()
        .onExitCommandCompat { dismiss() }
    }
}
#endif

/// The app reset, which the root page asks about and runs: it has to outlive the page it starts on.
struct SettingsReset {
    let isRunning: Bool
    let ask: () -> Void
}

extension EnvironmentValues {
    @Entry var settingsReset: SettingsReset?
}
#endif
