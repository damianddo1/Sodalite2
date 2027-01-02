#if os(iOS)
import SwiftUI

extension EnvironmentValues {
    @Entry var phoneSettingsPath: PhoneSettingsPath?
    @Entry var phoneSettingsLevel = 0
    @Entry var signsOut: (() -> Void)?
    /// Left and right of a settings page on the iPhone; nil anywhere else.
    @Entry var phoneSettingsMargin: CGFloat?
    /// On every page of a stack, and so in the sheets they open.
    @Entry var isInsideStack = false
}

/// Settings opens as a page of whichever tab the profile's picture was tapped in.
struct PhoneSettingsOpening: ViewModifier {
    /// False for the stack of a sheet: opened from Settings, it would open Settings again on top of itself.
    let isTabRoot: Bool
    @Environment(\.phoneTab) private var tab

    func body(content: Content) -> some View {
        if isTabRoot, let tab {
            content.navigationDestination(isPresented: Binding(
                get: { tab.showsSettings }, set: { tab.showsSettings = $0 }
            )) { SettingsView() }
        } else {
            content
        }
    }
}

/// Settings on the iPhone: who is watching, then everything in three cards.
struct PhoneSettingsPage: View {
    @State private var path = PhoneSettingsPath()

    /// The list, and the gap before the page beside it. An iPad held upright has less room for both.
    private static func listWidth(_ space: PhonePageSpace) -> CGFloat {
        space.metrics.isPad ? min(446, max(330, (space.size.width * 0.42).rounded())) : 446
    }

    var body: some View {
        GeometryReader { geometry in
            let space = PhonePageSpace(geometry)
            let isSplit = space.metrics.splitsSettings
            HStack(spacing: 0) {
                PhoneSettingsList(isNarrow: space.metrics.shape == .padTall)
                    .modifier(PhoneSettingsScroll())
                    .frame(width: isSplit ? Self.listWidth(space) + space.metrics.margin : nil)
                    // The list keeps the page's margin at both sides, which an iPad held upright has no room for.
                    .padding(.trailing, space.metrics.shape == .padTall ? -22 : 0)
                if isSplit {
                    PhoneSettingsBeside(path: path)
                        .frame(maxWidth: .infinity)
                        .padding(.leading, 6)
                        // Its own margin is 12; on an iPad it ends as far from the edge as the list begins.
                        .padding(.trailing, PhoneLayout.isPad ? space.metrics.margin - 12 : 0)
                }
            }
            .onChange(of: isSplit, initial: true) { _, split in path.isSplit = split }
        }
        .modifier(PhoneSettingsFrame())
        .modifier(PhoneSettingsNext(path: path, level: 0))
        .environment(\.phoneSettingsPath, path)
    }
}

/// The page at the right of the list.
private struct PhoneSettingsBeside: View {
    let path: PhoneSettingsPath

    var body: some View {
        let level = max(path.pages.count, 1)
        path.beside.destination
            .id(path.pages)
            .environment(\.phoneSettingsLevel, level)
            .environment(\.phoneSettingsMargin, 12)
            .safeAreaInset(edge: .top, alignment: .leading, spacing: 0) {
                if level > 1 {
                    Button { path.back(to: level - 1) } label: {
                        Label("common.back", systemImage: "chevron.left").phoneText(.control).frame(minHeight: PhoneMetrics.touch)
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, 12)
                }
            }
    }
}

/// Opens the page one level further in, where there is one.
struct PhoneSettingsNext: ViewModifier {
    let path: PhoneSettingsPath
    let level: Int

    func body(content: Content) -> some View {
        content.navigationDestination(isPresented: Binding(
            get: { !path.isSplit && path.pages.count > level },
            set: { if !$0, !path.isSplit { path.back(to: level) } }
        )) {
            if let page = path.last[level] { PhoneSettingsDestination(path: path, page: page, level: level + 1) }
        }
    }
}

private struct PhoneSettingsDestination: View {
    let path: PhoneSettingsPath
    let page: SettingsPage
    let level: Int

    var body: some View {
        page.destination
            .modifier(PhoneSettingsFrame())
            .modifier(PhoneSettingsNext(path: path, level: level))
            .environment(\.phoneSettingsPath, path)
            .environment(\.phoneSettingsLevel, level)
    }
}

/// The ground of every settings page, and how tall its rows are.
struct PhoneSettingsFrame: ViewModifier {
    @State private var metrics = PhoneMetrics(size: PhoneLayout.screen)
    @Environment(\.phoneSettingsPath) private var path

    private static let light = ArtworkLight(
        one: .init(red: 1, green: 0.416, blue: 0.075), two: .init(red: 0.27, green: 0.31, blue: 0.58))

    func body(content: Content) -> some View {
        content
            .environment(\.phoneSettingsIsShort, metrics.shape == .short)
            .environment(\.phoneSettingsMargin, metrics.margin)
            .scrollIndicators(.hidden)
            .background { PhonePicturedGround(art: nil, light: Self.light, height: 0, isDimmed: false) }
            .onGeometryChange(for: PhoneMetrics.self) {
                let insets = $0.safeAreaInsets
                return PhoneMetrics(size: CGSize(
                    width: $0.size.width + insets.leading + insets.trailing,
                    height: $0.size.height + insets.top + insets.bottom))
            } action: {
                metrics = $0
                // The list is not measured while a page covers it, so the page in front tells it of an unfolding.
                path?.isSplit = $0.splitsSettings
            }
            .themedNavigationDestination()
    }
}

private struct PhoneSettingsScroll: ViewModifier {
    func body(content: Content) -> some View {
        ScrollView { content.screenContentInset() }
    }
}

// MARK: - The list

private struct PhoneSettingsList: View {
    /// Too narrow for the name beside the button, as on an iPad held upright.
    var isNarrow = false
    @Environment(\.dynamicTypeSize) private var textSize
    /// Large text leaves the name no room beside the button either.
    private var standsBelow: Bool { isNarrow || textSize >= .xxLarge }
    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @Environment(\.phonePlaces) private var phonePlaces
    @Environment(\.settingsReset) private var reset
    @Environment(\.signsOut) private var signOut
    @State private var downloads = 0

    /// Downloads has its own line.
    private var places: [PhonePlace] { (phonePlaces?.places ?? []).filter { $0 != .downloads } }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsPageTitle("tab.settings")
            profile
            PhoneSettingsCards {
                PhoneSettingsLink(page: .servers, value: appState.activeServer?.name)
                PhoneSettingsLink(page: .seerr, value: appState.isSeerrConnected
                    ? String(localized: "settings.value.connected", defaultValue: "Connected")
                    : String(localized: "settings.value.notConnected", defaultValue: "Not Connected"))
            }
            PhoneSettingsCards {
                PhoneSettingsLink(page: .general, hasDetail: true)
                PhoneSettingsLink(page: .appearance, hasDetail: true)
                PhoneSettingsLink(page: .playback, hasDetail: true)
                PhoneSettingsLink(page: .subtitlesAndAudio, hasDetail: true)
                PhoneSettingsLink(page: .homeRows, hasDetail: true)
            }
            if let phonePlaces, !places.isEmpty {
                PhoneSettingsCards {
                    ForEach(places) { place in
                        Button { phonePlaces.open(place) } label: {
                            PhoneSettingsRow(icon: place.tab.systemImage, title: Text(place.tab.labelKey)) { chevron }
                        }
                        .buttonStyle(PhoneSettingsPress())
                    }
                }
            }
            PhoneSettingsCards {
                PhoneSettingsLink(page: .downloads, value: downloads > 0 ? downloads.formatted(.byteCount(style: .file)) : nil)
                PhoneSettingsLink(page: .stats)
                PhoneSettingsLink(page: .data, hasDetail: true)
                PhoneSettingsLink(page: .about)
            }
            PhoneSettingsCard {
                Button { signOut?() } label: {
                    PhoneSettingsRow(title: Text("settings.logout").foregroundStyle(Color.Theme.destructive)) {}
                }
                .buttonStyle(PhoneSettingsPress())
                .disabled(reset?.isRunning ?? false)
            }
        }
        .task(id: dependencies.downloadStore.items.count) {
            downloads = dependencies.downloadStore.activeProfile.map {
                DownloadCleanup.usage(.profile(serverID: $0.serverID, userID: $0.userID), store: dependencies.downloadStore).bytes
            }.map(Int.init) ?? 0
        }
    }

    private var chevron: some View { PhoneSettingsChevron() }

    private var switchProfile: some View {
        Button { appState.requestProfilePicker = true } label: {
            Text("settings.card.switchProfile")
                .phoneText(.facts)
                .lineLimit(1)
                .padding(.horizontal, 15)
                .frame(minHeight: 38)
                .background(.white.opacity(0.14), in: Capsule())
                .frame(minHeight: PhoneMetrics.touch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
    }

    private var profile: some View {
        HStack(spacing: 14) {
            ProfileAvatar(
                name: appState.activeUser?.name ?? "",
                url: appState.activeUser.flatMap {
                    dependencies.activeProfileAvatarURL(userID: $0.id, tag: $0.primaryImageTag)
                },
                diameter: 54, font: AppType.font(size: 20, weight: 700),
                fill: AnyShapeStyle(LinearGradient(
                    colors: [Color.Theme.nexusAmber, RGBColor(hex: NexusPalette.ember).color],
                    startPoint: .topLeading, endPoint: .bottomTrailing)),
                textStyle: AnyShapeStyle(Color.Theme.nexusInk))
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: appState.activeUser?.name ?? "").phoneText(.wideTitle)
                Text(verbatim: appState.activeServer?.name ?? "").phoneText(.cardDetail).opacity(0.66)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            if !standsBelow { switchProfile }
        }
        .padding(15)
        .padding(.bottom, standsBelow ? PhoneMetrics.touch + 4 : 0)
        .overlay(alignment: .bottomLeading) { if standsBelow { switchProfile.padding(.leading, 83).padding(.bottom, 11) } }
        .background { PhoneSettingsGlass(radius: 26) }
    }
}

struct PhoneSettingsChevron: View {
    var body: some View {
        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).opacity(0.5).accessibilityHidden(true)
    }
}

/// A row that opens a settings page, past the PIN where the page has one.
struct PhoneSettingsLink: View {
    let page: SettingsPage
    var value: String?
    var hasDetail = false
    var hasIcon = true

    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @Environment(\.phoneSettingsPath) private var path
    @Environment(\.phoneSettingsLevel) private var level

    var body: some View {
        Button(action: open) {
            PhoneSettingsRow(
                icon: hasIcon ? page.icon : nil, title: Text(page.title),
                detail: hasDetail ? Text(page.detail(
                    isSeerrConnected: appState.isSeerrConnected, isTraktConnected: dependencies.trakt.isConnected)) : nil
            ) {
                HStack(spacing: 8) {
                    if let value { PhoneSettingsValue(text: value).lineLimit(1) }
                    PhoneSettingsChevron()
                }
            }
        }
        .buttonStyle(PhoneSettingsPress(isSelected: isSelected))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var isSelected: Bool {
        guard let path, path.isSplit, level == 0 else { return false }
        return (path.pages.first ?? path.beside) == page
    }

    private func open() {
        guard let reason = page.pinReason, page.needsPIN(dependencies) else { path?.open(page, at: level); return }
        Task {
            if await dependencies.parentalGate.challenge(reason: reason) { path?.open(page, at: level) }
        }
    }
}

// MARK: - The same names Apple TV's pages are written with

struct SettingsTilePage<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SettingsPageTitle(title)
                PhoneSettingsCards { content() }
            }
            .screenContentInset()
        }
    }
}

struct SettingsGlassTile: View {
    let page: SettingsPage
    var body: some View { PhoneSettingsLink(page: page, hasDetail: true, hasIcon: false) }
}

struct SettingsTileLabel: View {
    let icon: String
    let title: LocalizedStringKey
    let detail: Text
    var body: some View { PhoneSettingsRow(title: Text(title), detail: detail) {} }
}

struct SettingsGlassTileStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { PhoneSettingsPress().makeBody(configuration: configuration) }
}

// MARK: - Small pages

/// Pages the bar has no tab for, and Discover, each of which a profile can do without. Hiding Discover is
/// also how a child's profile is kept to the library (Sodalite#62), which is why a PIN stands in front.
struct PhoneShownPages: View {
    @Environment(\.dependencies) private var dependencies

    var body: some View {
        let appearance = dependencies.appearancePreferences
        SettingsTilePage(title: "settings.shownPages.title") {
            ForEach(AppTab.hideableCases.filter { PhonePlace($0) != nil }, id: \.self) { tab in
                PhoneSettingsPicker(
                    title: Text(tab == .catalog ? "settings.shownPages.discover" : tab.labelKey),
                    detail: Text(tab == .catalog ? "settings.shownPages.discover.detail" : "settings.shownPages.detail"),
                    options: [false, true],
                    selection: Binding(
                        get: { !appearance.isTabHidden(tab) },
                        set: { shows in
                            var hidden = appearance.hiddenTabs
                            if shows { hidden.remove(tab) } else { hidden.insert(tab) }
                            appearance.setHiddenTabs(hidden)
                        }),
                    label: { _ in "" })
            }
        }
    }
}
#endif
