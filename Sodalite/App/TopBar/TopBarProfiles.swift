#if os(tvOS)
import SwiftUI

/// Whether the focus may go from the tabs to the profile picture. A direction held down stops at the last
/// tab, so the picture steps aside for as long as a press that began on another tab lasts.
@MainActor @Observable
final class TopBarReach {
    private(set) var isOpen = true
    /// The profiles are open, and the bar only lent them the focus.
    @ObservationIgnored var listIsOpen = false

    func pressed(_ type: UIPress.PressType, on focus: TopBarFocus?, last: ShellTab?) {
        guard type == .rightArrow, case .item(let tab) = focus, tab != last else { return }
        isOpen = false
    }

    func released() { if !isOpen { isOpen = true } }
}

/// Where a new press past an end of the bar leads. The profile picture closes the ring.
enum TopBarRing {
    static func target(of focus: TopBarFocus?, by step: Int, tabs: [ShellTab], sinceMove: TimeInterval) -> TopBarFocus? {
        let stops = tabs.map(TopBarFocus.item) + [.profile]
        guard let focus, let index = stops.firstIndex(of: focus) else { return nil }
        // From the last tab the engine would get there by itself, but not where the picture stands higher
        // or lower than the tabs. Both come out at the same place.
        if focus == tabs.last.map(TopBarFocus.item), step > 0, sinceMove >= MenuLoop.sameMove { return .profile }
        return MenuLoop.target(of: index, by: step, count: stops.count, sinceMove: sinceMove).map { stops[$0] }
    }
}

/// The time and who is watching, in the screen's corner without a container. The picture opens the list
/// of profiles; it is not a tab, so the page behind stays.
struct TopBarCorner: View {
    let barIsFocused: Bool
    let reach: TopBarReach
    @FocusState.Binding var focus: TopBarFocus?

    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @State private var listIsOpen = false
    @State private var addsProfile = false
    @State private var failure: String?
    /// Read when the list opens, and nothing redraws for it.
    @State private var place = Place()

    private final class Place { var frame = CGRect.zero }

    private var isFocused: Bool { focus == .profile || listIsOpen }

    var body: some View {
        HStack(spacing: 18) {
            TimelineView(.everyMinute) { context in
                if let clock = TopBarShadows.clock(context.date.formatted(.dateTime.hour().minute())) {
                    Image(uiImage: clock).padding(-TopBarShadows.margin)
                }
            }
            .accessibilityHidden(true)
            if let user = appState.activeUser {
                picture(of: user)
            }
        }
        .frame(height: TopBarMetrics.barHeight)
        .fullScreenCover(isPresented: $addsProfile) {
            if let server = appState.activeServer {
                ThemeNavigationStack { UserPickerView(server: server) }
                    .themedPresentationBackground()
                    .onExitCommand { addsProfile = false }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .loginDidComplete)) { _ in addsProfile = false }
        .alert(
            String(localized: "profile.switch.failed.title", defaultValue: "Couldn't switch profile"),
            isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } }), presenting: failure
        ) { _ in
            Button(String(localized: "common.ok", defaultValue: "OK")) { failure = nil }
        } message: { Text($0) }
    }

    private func picture(of user: JellyfinUser) -> some View {
        // A button and not the bar's own press, which something that reads the screen swallows.
        Button(action: openList) {
            ProfilePicture(
                userID: user.id, name: user.name,
                url: dependencies.activeProfileAvatarURL(userID: user.id, tag: user.primaryImageTag),
                diameter: TopBarMetrics.avatarDiameter
            )
            .overlay { Circle().strokeBorder(.white.opacity(0.14), lineWidth: 1) }
        }
        .buttonStyle(PlainPressStyle())
        .overlay { Circle().strokeBorder(.white, lineWidth: 2.4).padding(-2.4).opacity(isFocused ? 1 : 0) }
        .background {
            if let glow = TopBarShadows.avatarGlow { Image(uiImage: glow).opacity(isFocused ? 1 : 0) }
        }
        .background {
            if let shadow = TopBarShadows.avatar { Image(uiImage: shadow) }
        }
        .focused($focus, equals: .profile)
        // Only from the bar: an up-press from the page lands on the selected tab.
        .disabled(!(isFocused || (barIsFocused && reach.isOpen)))
        .scaleEffect(isFocused ? 1.3 : 1)
        .animation(FocusResponse.card.animation, value: isFocused)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { place.frame = $0 }
        .accessibilityLabel(Text("topBar.profile.accessibility \(user.name)"))
    }

    private func openList() {
        guard let server = appState.activeServer else { return }
        let switching = ProfileSwitch(dependencies: dependencies, appState: appState, server: server)
        let active = appState.activeUser?.id ?? switching.activeUserID
        let users = ProfilePickerOrdering.orderedForPicker(
            dependencies.listRememberedUsers(serverID: server.id), activeID: active)
        let profiles = users.map { user in
            GlassMenu.Item(
                user.name,
                icon: .picture(AnyView(ProfilePicture(
                    userID: user.id, name: user.name,
                    url: dependencies.profileAvatarURL(
                        userID: user.id, tag: user.imageTag, baseURL: dependencies.preferredURL(for: server)),
                    diameter: 44
                ).environment(\.dependencies, dependencies).environment(\.appState, appState))),
                isChecked: user.id == active
            ) { if user.id != active { choose(user, switching) } }
        }
        let adding = GlassMenu.Item(String(localized: "profile.addAnother"), symbol: "plus") {
            Task { if await switching.isAllowedToManage() { addsProfile = true } }
        }
        let menu = GlassMenu(
            title: String(localized: "settings.card.switchProfile"),
            groups: [profiles, users.count < 2 ? [adding] : []])
        // The picture as it stands selected, a third larger than at rest.
        let frame = place.frame.insetBy(dx: -place.frame.width * 0.15, dy: -place.frame.height * 0.15)
        // Before it opens, because the bar hears of the focus leaving while it does.
        reach.listIsOpen = true
        listIsOpen = menu.open(at: .below(frame)) {
            focus = .profile
            listIsOpen = false
            reach.listIsOpen = false
        }
        reach.listIsOpen = listIsOpen
    }

    private func choose(_ user: RememberedUser, _ switching: ProfileSwitch) {
        Task {
            guard await switching.isAllowed(user) else { return }
            do { try switching.perform(user) } catch { failure = ErrorText.user(for: error) }
        }
    }
}
#endif
