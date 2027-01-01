import SwiftUI

/// Shown on cold launch when the user has multiple remembered
/// profiles for the active server. Picking a card re-uses the
/// cached token via `switchToUser`, no password re-entry.
///
/// Long-pressing a card opens a confirm-to-forget menu. The
/// "Add another profile" button jumps straight to LoginView for
/// the same server (server discovery is already done).
struct LaunchProfilePickerView: View {
    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @Environment(\.horizontalSizeClass) private var hSizeClass

    let server: JellyfinServer
    /// Cold-launch root, mid-session reprompt cover (issue #41), or the cover a server switch raises
    /// when the target holds no session this device may resume unasked (Sodalite#74). In reprompt
    /// context, picking the active profile must not switch or clear caches, just dismiss; in
    /// switchServer context every card belongs to another server, so every card is a real switch.
    /// `chooser`: opened on purpose, from the iOS profile badge or as the tvOS profile tab;
    /// dismissible, and the active card just closes it.
    enum Context { case launch, reprompt, switchServer, chooser }
    var context: Context = .launch
    /// Cover dismissal (reprompt + switchServer); nil in launch context.
    var onFinished: (() -> Void)? = nil

    @State private var rememberedUsers: [RememberedUser] = []
    @State private var navigateToAddProfile = false
    @State private var switchError: String?
    /// Sodalite#81: a profile with downloads on this device, waiting for the viewer to confirm.
    @State private var pendingForget: RememberedUser?
    /// Set when this picker is the screen a refused profile landed on; its own alert, because the
    /// switch-failed title would be describing something the user never did (Sodalite#90).
    @State private var rejectionNotice: String?
    @State private var showServerSwitchSheet = false
    @State private var showAddServerFlow = false

    /// Anchors the focus scope so cold-launch focus lands on a profile card, not the server-switch button (issue #25).
    @Namespace private var focusNamespace

    var body: some View {
        ThemeNavigationStack {
            shownPage
            .focusScopeCompat(focusNamespace)
            // The reprompt cover cannot be dismissed (AppRouter), so Menu is the same "continue as
            // current" as tapping the active card, PIN included. On the root only: a pushed screen
            // keeps its own Menu press for popping.
            .onExitCommandIfEnabled(context == .reprompt) { continueAsCurrent() }
            #if os(iOS)
            .toolbar {
                if context == .chooser {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(role: .close) { onFinished?() }
                    }
                }
            }
            #endif
            #if !os(tvOS)
            .modifier(PickerFrame())
            #endif
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationDestination(isPresented: $navigateToAddProfile) {
                UserPickerView(server: server)
                    .themedNavigationDestination()
            }
            .alert(
                String(localized: "profile.switch.failed.title",
                       defaultValue: "Couldn't switch profile"),
                isPresented: Binding(
                    get: { switchError != nil },
                    set: { if !$0 { switchError = nil } }
                ),
                presenting: switchError
            ) { _ in
                Button(String(localized: "common.ok", defaultValue: "OK")) {
                    switchError = nil
                }
            } message: { message in
                Text(message)
            }
            .alert(
                String(localized: "profile.rejected.title",
                       defaultValue: "Profile removed"),
                isPresented: Binding(
                    get: { rejectionNotice != nil },
                    set: { if !$0 { rejectionNotice = nil } }
                ),
                presenting: rejectionNotice
            ) { _ in
                Button(String(localized: "common.ok", defaultValue: "OK")) {
                    rejectionNotice = nil
                }
            } message: { message in
                Text(message)
            }
            .confirmsForgettingDownloads($pendingForget, message: { user in
                dependencies.messageWithDownloadWarning(
                    "", scope: .profile(serverID: user.serverID, userID: user.id))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }, perform: { user in
                user.id == activeSessionUserID ? commitSignOutOfCurrentProfile() : commitForget(user)
            })
            .onAppear {
                reloadProfiles()
                showRejectionNoticeIfAny()
            }
            // Hold the cards against the server's own user table: a profile deleted there used to
            // keep its card in here forever, and picking it entered a session the server answers
            // nothing for (Sodalite#90).
            .task {
                guard dependencies.activeServer?.id == server.id else { return }
                let reconcile = await dependencies.reconcileRememberedProfiles()
                guard reconcile.dropped > 0 else { return }
                reloadProfiles()
                // The pass can find that the session this screen is sitting on top of is the one
                // the server dropped, which is what this picker is here to catch (Sodalite#90).
                if reconcile.endedActiveSession, appState.isAuthenticated {
                    // This cover is going away with the session, so the notice stays on AppState
                    // and is spent on the picker AppRouter raises in its place.
                    dependencies.requestSessionReroute()
                    onFinished?()
                } else {
                    showRejectionNoticeIfAny()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .cloudSyncDidApplyChanges)) { _ in
                reloadProfiles()
            }
            // Add-profile / add-server from inside the reprompt cover authenticates underneath
            // (setAuthenticated without a serverDidSwitch bump); drop the cover instead of
            // stranding the user on the picker until they tap the now-active card.
            .onReceive(NotificationCenter.default.publisher(for: .loginDidComplete)) { _ in
                if context != .launch { onFinished?() }
            }
            #if !os(tvOS)
            .menuPresentation(isPresented: $showServerSwitchSheet, panel: .plain) {
                ServerSwitchSheet(
                    onAddServer: {
                        showAddServerFlow = true
                    },
                    onSwitched: { switched in
                        // Only a switch that happened drops the cover: serverDidSwitch authenticates
                        // underneath it. One that deferred to another server's picker (Sodalite#74) must
                        // leave it standing, else this cover dismisses into the one AppRouter is about to
                        // raise. Launch context re-resolves through AppRouter's launchPickerServer.
                        if switched { onFinished?() }
                    }
                )
            }
            #endif
            .fullScreenCoverCompat(isPresented: $showAddServerFlow) {
                ServerDiscoveryView(addMode: true) {
                    showAddServerFlow = false
                }
                .themedPresentationBackground()
            }
        }
    }

    #if os(tvOS)
    @FocusState private var stop: ChooseProfilePage<AnyView>.Stop?
    @State private var chosen: RememberedUser?

    private func leave() {
        guard let user = chosen else { return }
        // A cover fades by itself, and what is under it was built long ago.
        if context == .launch { ProfileArrival.holdStill() }
        performSelect(user)
        if switchError != nil { chosen = nil }
    }

    private var page: some View {
        ChooseProfilePage(
            users: rememberedUsers, serverName: server.name, picture: picture(of:), focus: $stop,
            namespace: focusNamespace, openServers: openServers, addProfile: gateThenAddProfile,
            chosenID: chosen?.id, leave: leave
        ) { user in
            AnyView(card(for: user))
        }
        .defaultFocus($stop, preferredUserID.map { .profile($0) })
    }

    private func picture(of user: RememberedUser) -> URL? {
        // Against the card's own server, see `RememberedProfileCard`.
        dependencies.profileAvatarURL(userID: user.id, tag: user.imageTag, baseURL: dependencies.preferredURL(for: server))
    }

    @ViewBuilder
    private func card(for user: RememberedUser) -> some View {
        let isCurrent = user.id == activeSessionUserID, removal = removal(for: user, isCurrent: isCurrent)
        let button = Button { select(user) } label: {
            ChooseProfileCard(
                user: user, url: picture(of: user), isFocused: stop == .profile(user.id), isCurrent: isCurrent,
                isChosen: chosen?.id == user.id)
        }
        .buttonStyle(BareButtonStyle())
        if removal == .unavailable {
            button
        } else {
            button.holdMenu {
                GlassMenu(title: user.name, groups: [[
                    RememberedProfileCard.removalItem(removal) { isCurrent ? signOutOfCurrentProfile() : forget(user) },
                ]])
            }
        }
    }

    private var preferredUserID: String? {
        ProfilePickerOrdering.preferredFocusID(
            users: rememberedUsers,
            defaultID: dependencies.authPreferences.defaultUserID(serverID: server.id),
            activeID: activeSessionUserID
        )
    }

    /// The servers, over the pill that shows this one, and Add Server at the end.
    private func openServers(_ place: CGRect) {
        Task {
            guard await switching.isAllowedToManage() else { return }
            let servers = dependencies.listKnownServers()
            GlassMenu(title: String(localized: "multiServer.switchSheet.title"), groups: [
                servers.map { known in
                    GlassMenu.Item(known.name, symbol: "server.rack", isChecked: known.id == server.id) {
                        guard known.id != server.id else { return }
                        // One that deferred to another server's picker must leave this cover standing (Sodalite#74).
                        if ServerSwitch.perform(to: known, dependencies, appState) { onFinished?() }
                    }
                },
                [GlassMenu.Item(String(localized: "multiServer.row.add"), symbol: "plus") { showAddServerFlow = true }],
            ]).open(at: .above(place))
        }
    }
    private var shownPage: some View { page }
    #else
    @ViewBuilder
    private var shownPage: some View {
        #if os(iOS)
        if PhoneLayout.isOn { phonePage } else { page }
        #else
        page
        #endif
    }

    #if os(iOS)
    private var phonePage: some View {
        OnboardingScaffold(title: Text("profile.launch.subtitle"), subtitle: Text(verbatim: server.name)) {
            LazyVGrid(
                columns: Array(repeating: GridItem(.fixed(92), spacing: 16), count: max(1, min(3, rememberedUsers.count))),
                spacing: 24
            ) {
                ForEach(rememberedUsers) { card(for: $0) }
            }
            .padding(.vertical, 8)
        } actions: {
            OnboardingSecondaryButton(title: "profile.addAnother") { gateThenAddProfile() }
            OnboardingSecondaryButton(title: "multiServer.switchSheet.title") { gateThenServerSwitch() }
            if !rememberedUsers.isEmpty { OnboardingFootnote(text: Text("profile.launch.removeHint")) }
        }
    }
    #endif

    private var page: some View {
        VStack(spacing: 40) {
            header

            profileGrid

            serverSwitchButton

            addProfileButton
                .focusSectionCompat()
        }
    }
    #endif

    #if !os(tvOS)
    // MARK: - Header

    private var header: some View {
        VStack(spacing: 12) {
            Text(server.name)
                .font(.title2)
                .fontWeight(.semibold)

            Text(String(
                localized: "profile.launch.subtitle",
                defaultValue: "Who's Watching?"
            ))
            .font(.body)
            .foregroundStyle(.secondary)

            // The removal menu is a long press with nothing on screen pointing at it, which on tvOS
            // is a gesture nobody finds by accident (Sodalite#90).
            if !rememberedUsers.isEmpty {
                Text(String(
                    localized: "profile.launch.removeHint",
                    defaultValue: "Long-press a profile to remove it."
                ))
                .font(.caption)
                .foregroundStyle(.tertiary)
            }
        }
    }

    // MARK: - Server switch

    private var serverSwitchButton: some View {
        Button(action: { gateThenServerSwitch() }) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("multiServer.picker.header.label", bundle: .main)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(server.name)
                        .font(.headline)
                    Text(server.url.host() ?? server.url.absoluteString)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 12)
                Image(systemName: "arrow.left.arrow.right")
                    .font(.callout)
                    .foregroundStyle(.tint)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        #if os(tvOS)
        .buttonStyle(.card)
        #else
        .buttonStyle(.plain)
        #endif
        .frame(maxWidth: 560)
    }

    // MARK: - Grid

    private var profileGrid: some View {
        #if os(tvOS)
        let maxCols = 5
        #else
        let maxCols = hSizeClass == .compact ? 2 : 4
        #endif
        let columnCount = max(1, min(rememberedUsers.count, maxCols))
        let m = LayoutMetrics.current(hSizeClass)
        return HStack(spacing: 0) {
            Spacer(minLength: 0)
            LazyVGrid(
                columns: Array(
                    repeating: GridItem(.fixed(m.profileCardSize.width), spacing: 28),
                    count: columnCount
                ),
                spacing: 32
            ) {
                ForEach(rememberedUsers) { card(for: $0) }
            }
            Spacer(minLength: 0)
        }
        .focusSectionCompat()
    }

    private func card(for user: RememberedUser) -> some View {
        let isCurrent = user.id == activeSessionUserID
        return RememberedProfileCard(
            user: user,
            server: server,
            isCurrent: isCurrent,
            // The signed-in profile takes the session with it, so its menu says so
            // (Sodalite#90). A plain forget would leave the active token behind and
            // SessionRestorer's migration block would resurrect the entry next launch.
            removal: removal(for: user, isCurrent: isCurrent),
            onSelect: { select(user) },
            onLongPress: {
                if isCurrent {
                    signOutOfCurrentProfile()
                } else {
                    forget(user)
                }
            }
        )
        // Pre-focus default profile, else the active-session profile, else the first card (issues #25, #41).
        .prefersDefaultFocusCompat(isPreferredDefault(user), in: focusNamespace)
    }

    private func isPreferredDefault(_ user: RememberedUser) -> Bool {
        user.id == ProfilePickerOrdering.preferredFocusID(
            users: rememberedUsers,
            defaultID: dependencies.authPreferences.defaultUserID(serverID: server.id),
            activeID: activeSessionUserID
        )
    }

    // MARK: - Add Profile

    private var addProfileButton: some View {
        Button {
            gateThenAddProfile()
        } label: {
            Label {
                Text(String(
                    localized: "profile.addAnother",
                    defaultValue: "Add Profile"
                ))
            } icon: {
                Image(systemName: "plus.circle")
            }
            .font(.body)
            .padding(.horizontal, 28)
            .padding(.vertical, 14)
        }
        // Same SettingsTileButtonStyle tint trap as ProfileSettingsView addProfileButton: default tvOS bordered style fills with tint and bleeds it into the Label; tile style keeps the label in primary foreground.
        .buttonStyle(SettingsTileButtonStyle())
    }
    #endif

    // MARK: - Actions

    private func continueAsCurrent() {
        guard let current = rememberedUsers.first(where: { $0.id == activeSessionUserID }) else { return }
        select(current)
    }

    private func select(_ user: RememberedUser) {
        // Reprompt context, active profile tapped (or Menu pressed): continue as current.
        // Nothing is activated, so an open or locked-in profile continues free, as before. An
        // entry-locked one does not: the reprompt asks because the person at the TV may have
        // changed, and waving the last active card through is the one way in that lock is for.
        // Legitimate exits stay open, their own card is a normal free select, and the pad offers
        // recovery.
        // Chooser: the viewer opened this to look, and staying who they are costs nothing.
        if context == .chooser, user.id == activeSessionUserID {
            onFinished?()
            return
        }
        if context == .reprompt, user.id == activeSessionUserID {
            guard dependencies.parentalGateRequired(forActivatingUserID: user.id,
                                                    serverID: server.id) else {
                onFinished?()
                return
            }
            let reason = dependencies.parentalGateReason(forActivatingUserID: user.id,
                                                         serverID: server.id)
            Task {
                if await dependencies.parentalGate.challenge(reason: reason) { onFinished?() }
            }
            return
        }
        Task {
            guard await switching.isAllowed(user) else { return }
            #if os(tvOS)
            if chosen == nil { chosen = user }
            #else
            performSelect(user)
            #endif
        }
    }

    private var switching: ProfileSwitch {
        ProfileSwitch(dependencies: dependencies, appState: appState, server: server)
    }

    private func performSelect(_ user: RememberedUser) {
        do {
            try switching.perform(user, rejected: { onFinished?() })
            onFinished?()
        } catch {
            switchError = ErrorText.user(for: error)
        }
    }

    private func gateThenServerSwitch() {
        Task { if await switching.isAllowedToManage() { showServerSwitchSheet = true } }
    }

    private func gateThenAddProfile() {
        Task { if await switching.isAllowedToManage() { navigateToAddProfile = true } }
    }

    private var activeSessionUserID: String? { switching.activeUserID }

    private func reloadProfiles() {
        rememberedUsers = ProfilePickerOrdering.orderedForPicker(
            dependencies.listRememberedUsers(serverID: server.id),
            activeID: activeSessionUserID
        )
    }

    /// A profile the server refused is dropped wherever the refusal was noticed, which is rarely
    /// this screen. The notice travels on AppState and is spent here, on the picker the session
    /// lands on (Sodalite#90).
    private func showRejectionNoticeIfAny() {
        guard let name = appState.rejectedProfileName else { return }
        appState.rejectedProfileName = nil
        rejectionNotice = String(
            format: String(
                localized: "profile.rejected.detail %@",
                defaultValue: "The server refused the saved sign-in for %@, so the profile was removed from this device. Sign in again if the account still exists."
            ),
            name
        )
    }

    /// What long-pressing a card offers. The signed-in profile can go too, it just takes the session
    /// with it; a card that is another server's current pointer cannot (this device would keep that
    /// server's token with nothing remembering it, and the next launch there would resurrect the
    /// entry through SessionRestorer's migration).
    private func removal(for user: RememberedUser, isCurrent: Bool) -> RememberedProfileCard.Removal {
        guard isCurrent else { return .forget }
        return dependencies.activeServer?.id == server.id ? .signOut : .unavailable
    }

    private func signOutOfCurrentProfile() {
        guard dependencies.activeServer?.id == server.id else { return }
        // Same question the forget paths ask when the profile has downloads (audit review R-W2-2).
        if let current = rememberedUsers.first(where: { $0.id == activeSessionUserID }),
           DownloadCleanup.usage(.profile(serverID: server.id, userID: current.id), store: dependencies.downloadStore).items > 0 {
            pendingForget = current
            return
        }
        commitSignOutOfCurrentProfile()
    }

    private func commitSignOutOfCurrentProfile() {
        guard dependencies.activeServer?.id == server.id else { return }
        Task {
            await dependencies.signOutOfActiveProfileAndPurgeDownloads()
            reloadProfiles()
            onFinished?()
        }
    }

    private func forget(_ user: RememberedUser) {
        // The signed-in profile goes through signOutOfActiveProfile instead: a plain forget would
        // leave the active token in the keychain and SessionRestorer's migration block would
        // resurrect the entry on the next launch.
        guard user.id != activeSessionUserID else { return }
        // Not an escape route, the card cannot be re-entered without its password either way, but
        // without this a child at the picker can delete the cards they are being kept out of.
        guard dependencies.parentalControlsActive() else { performForget(user); return }
        Task {
            if await dependencies.parentalGate.challenge(reason: .serverManagement) {
                performForget(user)
            }
        }
    }

    private func performForget(_ user: RememberedUser) {
        if DownloadCleanup.usage(.profile(serverID: server.id, userID: user.id), store: dependencies.downloadStore).items > 0 {
            pendingForget = user
            return
        }
        commitForget(user)
    }

    private func commitForget(_ user: RememberedUser) {
        Task {
            do {
                try await dependencies.forgetUserAndPurgeDownloads(id: user.id, serverID: server.id)
                reloadProfiles()
            } catch {
                switchError = ErrorText.user(for: error)
            }
        }
    }
}

// MARK: - Card

/// Circular avatar + name card with long-press-to-forget. Matches UserPickerCard for consistency between the two pickers.
struct RememberedProfileCard: View {
    /// What the long-press menu offers for this card. The signed-in profile can be removed too, it
    /// just ends the session with it; `unavailable` draws no menu at all, which is what a card whose
    /// removal would leave a half-torn-down session behind gets (Sodalite#90). Before that it drew a
    /// "Remove profile" item whose action the callers dropped on the floor.
    enum Removal { case forget, signOut, unavailable }

    let user: RememberedUser
    let server: JellyfinServer
    /// Marks the active session: green checkmark badge + idle ring so the current login is spottable in an otherwise-identical grid.
    var isCurrent: Bool = false
    var removal: Removal = .forget
    let onSelect: () -> Void
    let onLongPress: () -> Void
    /// Adds "Sign out on all devices" below the removal item; nil leaves the menu as it was.
    var onSignOutEverywhere: (() -> Void)? = nil

    @Environment(\.dependencies) private var dependencies
    @Environment(\.horizontalSizeClass) private var hSizeClass
    @FocusState private var isFocused: Bool

    private var diameter: CGFloat { PhoneLayout.isOn ? 76 : hSizeClass == .compact ? 110 : 160 }

    var body: some View {
        // The menu is attached or it is not; no branch inside it, so a card never swaps identity
        // (and its focus with it) while the picker is on screen.
        if removal == .unavailable {
            card
        } else {
            card
                // Long-press opens a context menu; tapping the item is the explicit confirm against accidental deletion.
                #if os(tvOS)
                .holdMenu {
                    var items = [Self.removalItem(removal, run: onLongPress)]
                    if let onSignOutEverywhere {
                        items.append(.init(
                            "profile.signOutEverywhere.action", "person.crop.circle.badge.xmark", isDestructive: true,
                            run: onSignOutEverywhere))
                    }
                    return GlassMenu(title: user.name, groups: [items])
                }
                #else
                .contextMenu {
                    RemovalButton(removal: removal, action: onLongPress)
                    if let onSignOutEverywhere {
                        Button(role: .destructive, action: onSignOutEverywhere) {
                            Label(
                                String(localized: "profile.signOutEverywhere.action",
                                       defaultValue: "Sign out on all devices"),
                                systemImage: "person.crop.circle.badge.xmark"
                            )
                        }
                    }
                }
                #endif
        }
    }

    #if os(tvOS)
    static func removalItem(_ removal: Removal, run: @escaping () -> Void) -> GlassMenu.Item {
        removal == .signOut
            ? .init("profile.signOut.confirm.short", "rectangle.portrait.and.arrow.right", isDestructive: true, run: run)
            : .init("profile.forget.confirm.short", "trash", isDestructive: true, run: run)
    }
    #endif

    struct RemovalButton: View {
        let removal: Removal
        let action: () -> Void

        var body: some View {
            Button(role: .destructive, action: action) {
                if removal == .signOut {
                    Label(
                        String(localized: "profile.signOut.confirm.short",
                               defaultValue: "Sign out and remove"),
                        systemImage: "rectangle.portrait.and.arrow.right"
                    )
                } else {
                    Label(
                        String(localized: "profile.forget.confirm.short",
                               defaultValue: "Remove profile"),
                        systemImage: "trash"
                    )
                }
            }
        }
    }

    private var card: some View {
        Button(action: onSelect) {
            VStack(spacing: 16) {
                avatar
                Text(user.name)
                    .font(.body)
                    .fontWeight(.medium)
                    .lineLimit(1)
            }
        }
        // BareButtonStyle suppresses tvOS' default thick white focus halo; the avatar overlay draws our tint (or green-when-current) ring instead.
        .buttonStyle(BareButtonStyle())
        .focused($isFocused)
    }

    private var avatar: some View {
        ProfileAvatar(
            name: user.name, url: profileImageURL, diameter: diameter,
            font: .system(size: PhoneLayout.isOn ? 28 : 52, weight: .semibold, design: .rounded)
        )
        .overlay(
            // Green idle ring on the active profile; suppressed when focused (focus-tint ring takes over).
            Circle()
                .strokeBorder(.green, lineWidth: 4)
                .padding(-3)
                .opacity(isCurrent && !isFocused ? 0.85 : 0)
        )
        .overlay(
            // Not `.focusStroke`: padded outward, so it rings the avatar rather than sitting on its
            // edge. A circle offset outward is still a circle, so there is no radius to keep in step.
            Circle()
                .strokeBorder(.tint, lineWidth: FocusStroke.width)
                .padding(-FocusStroke.width)
                .opacity(isFocused ? 1 : 0)
        )
        .overlay(alignment: .bottomTrailing) {
            if isCurrent {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: PhoneLayout.isOn ? 22 : 36, weight: .bold))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .green)
                    .background(Circle().fill(.black.opacity(0.6)).blur(radius: 4))
                    .offset(x: 4, y: 4)
            }
        }
        .focusResponse(.card, isFocused: isFocused)
    }

    private var profileImageURL: URL? {
        // Against the card's own server: switchServer returns before it writes jellyfinClient.baseURL
        // when the target has no token slot on this device, which is exactly when this picker opens,
        // so the active client can still be pointing at the previous server (Sodalite#119).
        dependencies.profileAvatarURL(userID: user.id, tag: user.imageTag, baseURL: dependencies.preferredURL(for: server))
    }
}

/// The iPhone's page brings its own frame.
private struct PickerFrame: ViewModifier {
    func body(content: Content) -> some View {
        if PhoneLayout.isOn { content } else { content.screenContentInset().scrollsWhenTooTall() }
    }
}

/// iOS: centred while it fits, scrollable once it does not. The picker is a fixed column, and in phone
/// landscape it is taller than the screen, so it was clipped at the top and the bottom.
private struct ScrollsWhenTooTall: ViewModifier {
    func body(content: Content) -> some View {
        #if os(iOS)
        GeometryReader { geo in
            ScrollView(.vertical) {
                content.frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        #else
        content
        #endif
    }
}

private extension View {
    func scrollsWhenTooTall() -> some View { modifier(ScrollsWhenTooTall()) }
}
