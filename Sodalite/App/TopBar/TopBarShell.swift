import SwiftUI

#if os(tvOS)

/// The tvOS navigation shell when the viewer keeps the top bar: the bar Sodalite draws itself, over
/// the selected tab's content. It does what the system `TabView` did, measured against it in the
/// tvOS 26 simulator, and only the bar's look changes:
///
/// - focus on a tab selects it, and an up-press from the content lands on the selected tab;
/// - the bar stays where it is and the page scrolls under it, fading out toward the screen's top
///   edge (DESIGN.md, "Glass"; before that it rode away with the page);
/// - a tab's page is built the first time it is selected and kept from then on, so walking the bar
///   does not rebuild what it passes, and a page keeps its scroll and its stack;
/// - Menu leaves the content for the bar, then the bar for Home, then the app (`SidebarExitPolicy`).
///
/// Walking the bar must cost the pages nothing: the bar's own tab is `barTab`, and `selectedTab`, which
/// the whole app listens to, follows once the viewer stops.
struct TopBarShell<Content: View>: View {
    let tabs: [ShellTab]
    /// The page on screen.
    @Binding var selectedTab: ShellTab
    @ViewBuilder let content: (ShellTab) -> Content

    @FocusState private var focus: TopBarFocus?
    @Environment(\.resetFocus) private var resetFocus
    /// Mirrors the focus, so the Menu policy and the bar can ask where it is without reading
    /// `@FocusState` mid-update.
    @State private var focusIsInBar = false
    /// When Menu last brought the focus up here (see `MenuReturn`).
    @State private var menuPressed: Date?
    @Namespace private var shellFocus
    /// Tabs whose page exists. A page is built on its first visit, the way `TabView` built it.
    @State private var builtTabs: Set<ShellTab> = []
    /// Per tab, because each page asks for itself: a detail left open in one tab must not hide the
    /// bar over another.
    @State private var chromeHidden: [ShellTab: Bool] = [:]
    /// Not `@State` values: pages write here as they scroll, and only the bar may redraw for it.
    @State private var ride = ShellBarRide()
    /// What each page is told. Not observed here, so telling a page something redraws only that page.
    @State private var pages = ShellPages()
    @State private var dissolve = PageDissolve()
    /// The tab the droplet stands on. The page trails it: every tab passed used to build and cross-fade
    /// its whole page, which is what made quick clicks along the bar stutter.
    @State private var barTab: ShellTab?
    @State private var pageTask: Task<Void, Never>?
    @State private var lastFocusMove = Date.now
    @State private var reach = TopBarReach()
    /// On the picture the page's tab goes back to being only the selected one.
    @State private var tabIsFocused = false
    @State private var pressKey = UUID()

    private var pickedTab: ShellTab { barTab ?? selectedTab }

    private var selectedHidesChrome: Bool { chromeHidden[selectedTab] ?? false }

    private var exitOutcome: SidebarExitPolicy.Outcome {
        SidebarExitPolicy.next(focusIsInRail: focusIsInBar, selectedTab: pickedTab)
    }

    var body: some View {
        TopBarPages(
            tabs: tabs, builtTabs: builtTabs, shownTab: selectedTab, pages: pages, ride: ride,
            chromeHidden: $chromeHidden, shellFocus: shellFocus, content: content
        )
        .overlay { PageDissolveStage(dissolve: dissolve).ignoresSafeArea().accessibilityHidden(true) }
        .focusSectionCompat()
        .overlay(alignment: .top) {
            TopBarEdgeFade(ride: ride, tab: selectedTab)
                .opacity(selectedHidesChrome ? 0 : 1)
                .animation(.easeInOut(duration: SidebarMetrics.expandDuration), value: selectedHidesChrome)
                .ignoresSafeArea()
        }
        .overlay(alignment: .top) {
            bar
                .offset(y: selectedHidesChrome ? -TopBarMetrics.travel : 0)
                .padding(.top, TopBarMetrics.barTop)
                .opacity(selectedHidesChrome ? 0 : 1)
                .disabled(selectedHidesChrome)
                .animation(.easeInOut(duration: SidebarMetrics.expandDuration), value: selectedHidesChrome)
                .animation(.easeInOut(duration: SidebarMetrics.expandDuration), value: focusIsInBar)
                .ignoresSafeArea(edges: .top)
        }
        .onAppear {
            builtTabs.insert(selectedTab)
            pages.show(selectedTab)
            barTab = selectedTab
        }
        // Set from outside the bar: a deep link, a tab that went away.
        .onChange(of: selectedTab) { _, tab in
            guard !pages[tab].isShown else { return }
            barTab = tab
            show(tab)
        }
        .onAppear(perform: listenForPresses)
        .onChange(of: tabs) { listenForPresses() }
        .onDisappear { RemotePresses.shared.remove(pressKey) }
        .task { await preparePages() }
        .onReceive(NotificationCenter.default.publisher(for: UIFocusSystem.didUpdateNotification)) { _ in
            lastFocusMove = .now
        }
        .onChange(of: tabs) { _, now in
            builtTabs.formIntersection(now)
        }
        .onChange(of: focus) { _, newValue in
            guard !reach.listIsOpen else { return }
            ride.barHasFocus = newValue != nil
            if tabIsFocused != (newValue != nil && newValue != .profile) { tabIsFocused.toggle() }
            if focusIsInBar != (newValue != nil) { focusIsInBar = newValue != nil }
            // Told only when it changes, not for every tab passed.
            if pages[selectedTab].isEntered != (newValue == nil) { pages[selectedTab].isEntered = newValue == nil }
            // Focus selects, as it did in the system bar.
            if case .item(let tab) = newValue { pick(tab) }
            if newValue == nil, MenuReturn.takesFocusBack(sinceMenu: menuPressed.map { Date.now.timeIntervalSince($0) }) {
                // One turn later: set inside the engine's own move, it is dropped.
                Task { focus = .item(pickedTab) }
            }
        }
        // Menu is ours only while the bar is on screen and there is a step left in the chain; on the
        // last step the system's own handling has to see the press (see SidebarShell).
        .onExitCommandIfEnabled(!selectedHidesChrome && exitOutcome != .leaveApp) {
            switch exitOutcome {
            case .focusRail:
                // The system bar scrolled the page back to its top here. Left where it was, the bar
                // came down over a page still scrolled deep into its rows.
                pages.requestTop(selectedTab)
                menuPressed = .now
                focus = .item(selectedTab)
            case .selectHome:
                pick(.home)
                focus = .item(.home)
            case .leaveApp:
                break
            }
        }
        .focusScope(shellFocus)
    }

    /// The bar moves at once, the page once the viewer has stopped there.
    private func pick(_ tab: ShellTab) {
        guard tab != pickedTab else { return }
        barTab = tab
        pageTask?.cancel()
        pageTask = Task {
            try? await Task.sleep(for: TopBarMetrics.pageRest)
            guard !Task.isCancelled else { return }
            show(tab)
        }
    }

    private func show(_ tab: ShellTab) {
        pageTask?.cancel()
        if !pages[tab].isShown { dissolve.begin() }
        builtTabs.insert(tab)
        pages.show(tab)
        pages[tab].isEntered = !focusIsInBar
        if selectedTab != tab { selectedTab = tab }
    }

    /// Builds the main pages one by one while the viewer rests, see `ShellPagePreparation`.
    private func preparePages() async {
        try? await Task.sleep(for: ShellPagePreparation.firstWait)
        while !Task.isCancelled {
            if Date.now.timeIntervalSince(lastFocusMove) > ShellPagePreparation.quiet,
               !(chromeHidden[selectedTab] ?? false), UIApplication.shared.applicationState == .active {
                guard let tab = ShellPagePreparation.next(tabs: tabs, built: builtTabs) else { return }
                pages.prepare(tab)
                builtTabs.insert(tab)
            }
            try? await Task.sleep(for: ShellPagePreparation.wait)
        }
    }

    /// The ring of the bar: past the last tab and before the first stands the profile picture.
    private func listenForPresses() {
        let tabs = tabs
        RemotePresses.shared.add(pressKey, .init(down: { type in
            guard let step = type.step(along: .horizontal), focus != nil else { return false }
            reach.pressed(type, on: focus, last: tabs.last)
            if let next = TopBarRing.target(
                of: focus, by: step, tabs: tabs, sinceMove: RemotePresses.shared.sinceMove
            ) { focus = next }
            return true
        }, up: { reach.released() }))
    }

    private var bar: some View {
        ZStack {
            TopBarCapsule(
                tabs: tabs, selectedTab: pickedTab, barIsFocused: focusIsInBar, tabIsFocused: tabIsFocused, ride: ride,
                focus: $focus, onClick: handFocusToPage
            )
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { dissolve.bar = $0 }
            TopBarCorner(barIsFocused: focusIsInBar, reach: reach, focus: $focus)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, TopBarMetrics.cornerInset)
        }
        // Screen-wide, like the system bar's frame: a focus section only catches a move whose path
        // crosses it, and an up-press from a card at the leading edge passes left of the capsule.
        .frame(maxWidth: .infinity)
        .focusSectionCompat()
        .onMoveCommand { if $0 == .down { enterArrivingPage() } }
    }

    /// Down, pressed before the page of the tab just picked has arrived: there is nothing to focus
    /// yet, so the press used to be lost. The page comes at once and takes focus when it is there. On
    /// a page already standing the press has moved focus by itself, and this does nothing.
    private func enterArrivingPage() {
        let tab = pickedTab
        show(tab)
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard focusIsInBar, pickedTab == tab else { return }
            handFocusToPage(tab)
        }
    }

    /// A click hands focus to the page under it. Clearing the binding alone left focus on the tab
    /// (measured); a reset in the shell's scope lands on the page that prefers default focus, which
    /// is the selected one.
    private func handFocusToPage(_ tab: ShellTab) {
        show(tab)
        resetFocus(in: shellFocus)
        pages.requestFocus(tab)
    }
}

/// Every page built so far, one shown. A view of its own, so the bar's focus and droplet do not reach it.
private struct TopBarPages<Content: View>: View {
    let tabs: [ShellTab]
    let builtTabs: Set<ShellTab>
    let shownTab: ShellTab
    let pages: ShellPages
    let ride: ShellBarRide
    @Binding var chromeHidden: [ShellTab: Bool]
    let shellFocus: Namespace.ID
    let content: (ShellTab) -> Content

    var body: some View {
        ZStack(alignment: .top) {
            ForEach(tabs.filter { builtTabs.contains($0) }, id: \.self) { tab in
                let isShown = tab == shownTab
                TopBarPageContent(tab: tab, content: content)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    // The room the bar takes, which the page's ROOT claims (see `reservesShellBar`).
                    .environment(\.shellBarInset, TopBarMetrics.contentInset)
                    .environment(\.shellBarScroll, ShellBarScroll(ride: ride, tab: tab))
                    .environment(\.shellPage, pages[tab])
                    .onPreferenceChange(ShellChromeHiddenKey.self) { hidden in
                        if chromeHidden[tab] != hidden { chromeHidden[tab] = hidden }
                    }
                    // A kept page stays mounted but leaves the screen and the focus engine. It does so
                    // at once, see `PageDissolve`.
                    .opacity(isShown ? 1 : 0)
                    .animation(nil, value: isShown)
                    .transition(.identity)
                    .allowsHitTesting(isShown)
                    .accessibilityHidden(!isShown)
                    // The shell opens on the content, as it did under the system bar.
                    .prefersDefaultFocus(isShown, in: shellFocus)
            }
        }
    }
}

/// Keeps a page from being put together again when another one is shown.
private struct TopBarPageContent<Content: View>: View {
    let tab: ShellTab
    let content: (ShellTab) -> Content

    var body: some View { content(tab) }
}

/// The capsule: one piece of glass, the tabs on it, and the droplet that slides between them. Split
/// from the shell so the light of the page changes this and nothing else.
private struct TopBarCapsule: View {
    let tabs: [ShellTab]
    let selectedTab: ShellTab
    let barIsFocused: Bool
    /// Not while the focus is on the profile picture.
    let tabIsFocused: Bool
    let ride: ShellBarRide
    @FocusState.Binding var focus: TopBarFocus?
    let onClick: (ShellTab) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var frames: [ShellTab: CGRect] = [:]
    /// The bar's width with every title showing, off a copy that is never on screen.
    @State private var fullWidth: CGFloat = 0
    /// How far the droplet is travelling, which is what it stretches by.
    @State private var travel: CGFloat = 0

    private static let space = NamedCoordinateSpace.named("topBar")

    private var isCompact: Bool { fullWidth > TopBarMetrics.widestCapsule }
    private var light: ArtworkLight { ride.light(for: selectedTab) }

    var body: some View {
        HStack(spacing: TopBarMetrics.itemSpacing) {
            ForEach(tabs, id: \.self) { tab in
                TopBarItem(
                    tab: tab, isSelected: tab == selectedTab, barIsFocused: barIsFocused, isCompact: isCompact,
                    focus: $focus, onClick: { onClick(tab) }
                )
                .onGeometryChange(for: CGRect.self) { $0.frame(in: Self.space) } action: { frames[tab] = $0 }
            }
        }
        .background(alignment: .topLeading) { droplet }
        .coordinateSpace(Self.space)
        .padding(TopBarMetrics.panelPadding)
        .appGlass(in: Capsule(), light: light, shade: ride.isOverContent(selectedTab) ? 0.24 : 0.04, isFrosted: ride.isOverContent(selectedTab))
        .background {
            HStack(spacing: TopBarMetrics.itemSpacing) {
                ForEach(tabs, id: \.self) { TopBarItemLabel(tab: $0, isSelected: false, isCompact: false) }
            }
            .fixedSize()
            .hidden()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: {
                fullWidth = $0 + 2 * TopBarMetrics.panelPadding
            }
        }
        .animation(.easeOut(duration: 0.18), value: selectedTab)
        .animation(.easeOut(duration: 0.25), value: ride.isOverContent(selectedTab))
        .onChange(of: selectedTab) { old, new in
            travel = abs((frames[new]?.midX ?? 0) - (frames[old]?.midX ?? 0))
        }
    }

    @ViewBuilder
    private var droplet: some View {
        if let frame = frames[selectedTab] {
            TopBarDroplet(light: light, isFocused: tabIsFocused)
                .keyframeAnimator(initialValue: CGSize(width: 1, height: 1), trigger: selectedTab) { view, scale in
                    view.scaleEffect(reduceMotion ? CGSize(width: 1, height: 1) : scale)
                } keyframes: { _ in
                    // A drop pulled along: longer and a touch flatter on the way, then settling.
                    KeyframeTrack(\.width) {
                        CubicKeyframe(1 + min(0.22, travel / 2400), duration: 0.16)
                        CubicKeyframe(0.97, duration: 0.20)
                        CubicKeyframe(1, duration: 0.12)
                    }
                    KeyframeTrack(\.height) {
                        CubicKeyframe(0.92, duration: 0.16)
                        CubicKeyframe(1.03, duration: 0.20)
                        CubicKeyframe(1, duration: 0.12)
                    }
                }
                .frame(width: frame.width, height: frame.height)
                .offset(x: frame.minX, y: frame.minY)
                .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.38, dampingFraction: 0.78), value: selectedTab)
                .animation(.easeOut(duration: 0.18), value: tabIsFocused)
        }
    }
}

/// The page fading out under the bar, only while something is scrolled there.
private struct TopBarEdgeFade: View {
    let ride: ShellBarRide
    let tab: ShellTab

    var body: some View {
        LinearGradient(
            stops: [
                // Nearly closed behind the bar: the clock has no container, and a card's own title
                // sliding through it left two texts on one line.
                .init(color: Self.ground.opacity(0.96), location: 0),
                .init(color: Self.ground.opacity(0.90), location: 0.50),
                .init(color: Self.ground.opacity(0.45), location: 0.75),
                .init(color: Self.ground.opacity(0), location: 1),
            ],
            startPoint: .top, endPoint: .bottom
        )
        .frame(height: 200)
        .frame(maxHeight: .infinity, alignment: .top)
        .opacity(ride.isOverContent(tab) ? 1 : 0)
        .animation(.easeOut(duration: 0.25), value: ride.isOverContent(tab))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private static let ground = Color(.sRGB, red: 8 / 255, green: 8 / 255, blue: 11 / 255)
}
#endif

/// What each tab's page tells the top bar: whether it is scrolled under it, and the light it stands
/// in. Only a change is stored, so a scroll costs the bar nothing beyond the moment it starts.
@MainActor @Observable
final class ShellBarRide {
    private var overContent: [ShellTab: Bool] = [:]
    private var lights: [ShellTab: ArtworkLight] = [:]
    /// For a page that has to know at one moment; nothing redraws for it.
    @ObservationIgnored var barHasFocus = false

    func isOverContent(_ tab: ShellTab) -> Bool {
        overContent[tab] ?? false
    }

    /// `offset` is how far the page is scrolled from its top.
    func report(_ offset: CGFloat, for tab: ShellTab) {
        let isOver = offset > 24
        if overContent[tab, default: false] != isOver {
            overContent[tab] = isOver
        }
    }

    /// Neutral for a page that never says.
    func light(for tab: ShellTab) -> ArtworkLight {
        lights[tab] ?? .neutral
    }

    func report(_ light: ArtworkLight, for tab: ShellTab) {
        if lights[tab] != light {
            lights[tab] = light
        }
    }
}

/// Hands a tab's root scroll offset and light to the top bar. Equatable by identity,
/// so the environment value stays the same across the shell's updates and no page redraws for it.
struct ShellBarScroll: Equatable {
    let ride: ShellBarRide
    let tab: ShellTab

    @MainActor var isScrolled: Bool { ride.isOverContent(tab) }
    @MainActor var barHasFocus: Bool { ride.barHasFocus }

    @MainActor
    func report(_ offset: CGFloat) {
        ride.report(offset, for: tab)
    }

    @MainActor
    func report(_ light: ArtworkLight) {
        ride.report(light, for: tab)
    }

    static func == (lhs: ShellBarScroll, rhs: ShellBarScroll) -> Bool {
        lhs.ride === rhs.ride && lhs.tab == rhs.tab
    }
}

extension EnvironmentValues {
    @Entry var shellBarScroll: ShellBarScroll?
    /// How Home's banner says which backdrop the page should wear.
    @Entry var showsHeroBackdrop: (URL?) -> Void = { _ in }
    /// How tall Home's banner is. The page that holds it knows how much of the screen it has.
    @Entry var homeHeroHeight: CGFloat = 0
    /// The room the top bar takes above a tab's root page, zero everywhere else. Claimed once, by
    /// the page's root, and zeroed for everything inside it, so a pushed screen, a sheet or a cover
    /// never inherits it.
    @Entry var shellBarInset: CGFloat = 0
}

extension View {
    /// Claims the top bar's room for a tab root that has no navigation stack of its own.
    /// `ThemeNavigationStack` does this for every root that has one: a safe-area inset applied
    /// OUTSIDE a navigation stack never reaches its root on tvOS, where the stack is UIKit (measured
    /// in the tvOS 26 simulator, the root page started at the top as if nothing were there).
    func reservesShellBar() -> some View {
        modifier(ReservesShellBar())
    }

    /// The inset itself, for a caller that read `shellBarInset` outside the content it pads.
    @ViewBuilder
    func shellBarInset(_ inset: CGFloat) -> some View {
        if inset > 0 {
            safeAreaInset(edge: .top, spacing: 0) {
                Color.clear.frame(height: inset)
            }
        } else {
            self
        }
    }

    /// For a tab root that keeps its own scroll position: only tells the bar whether something is
    /// scrolled under it.
    @ViewBuilder
    func reportsShellBarScroll(_ isRoot: Bool = true) -> some View {
        #if os(tvOS)
        modifier(ReportsShellBarScroll(isRoot: isRoot))
        #else
        self
        #endif
    }

    /// Marks the scroll view under the top bar: a tab's ROOT page. The bar darkens and the page fades
    /// at the top while it is scrolled, and Menu sends it back to its top.
    func drivesShellBar() -> some View {
        modifier(DrivesShellBar())
    }
}

private struct ReservesShellBar: ViewModifier {
    @Environment(\.shellBarInset) private var inset

    func body(content: Content) -> some View {
        content
            .environment(\.shellBarInset, 0)
            .shellBarInset(inset)
    }
}

#if os(tvOS)
private struct ReportsShellBarScroll: ViewModifier {
    let isRoot: Bool
    @Environment(\.shellBarScroll) private var shellBarScroll

    func body(content: Content) -> some View {
        // Clamped, so the action stops firing once the page is clearly under the bar.
        content.onScrollGeometryChange(for: CGFloat.self) { geometry in
            min(max(geometry.contentOffset.y + geometry.contentInsets.top, 0), TopBarMetrics.travel)
        } action: { _, offset in
            if isRoot { shellBarScroll?.report(offset) }
        }
    }
}
#endif

private struct DrivesShellBar: ViewModifier {
    @State private var position = ScrollPosition(edge: .top)

    func body(content: Content) -> some View {
        #if os(tvOS)
        content
            .scrollPosition($position)
            .reportsShellBarScroll()
            .returnsToTopOnMenu($position)
        #else
        content
        #endif
    }
}
