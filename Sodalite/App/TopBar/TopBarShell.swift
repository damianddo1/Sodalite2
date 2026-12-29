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
struct TopBarShell<Content: View>: View {
    let tabs: [ShellTab]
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
    /// Bumped per tab when Menu brings the viewer up to the bar, which the page answers by
    /// scrolling to its top (see `drivesShellBar`).
    @State private var scrollToTopRequests: [ShellTab: Int] = [:]
    /// Bumped per tab when a click on the bar hands focus to the page (see `shellPageFocusRequest`).
    @State private var pageFocusRequests: [ShellTab: Int] = [:]
    /// The page on screen. It trails `selectedTab`: while the viewer walks the bar only the droplet
    /// moves, and the page follows once they stop. Every tab passed used to build and cross-fade its
    /// whole page, which is what made quick clicks along the bar stutter.
    @State private var shownTab: ShellTab?
    @State private var pageTask: Task<Void, Never>?
    /// Longer than the gap between two quick clicks.
    private var pageRest: Duration { .milliseconds(280) }
    /// Where the arriving page comes from, see `ShellPageSwitch`.
    @State private var switchDirection: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var selectedHidesChrome: Bool { chromeHidden[selectedTab] ?? false }

    private var exitOutcome: SidebarExitPolicy.Outcome {
        SidebarExitPolicy.next(focusIsInRail: focusIsInBar, selectedTab: selectedTab)
    }

    var body: some View {
        ZStack(alignment: .top) {
            ForEach(tabs.filter { builtTabs.contains($0) }, id: \.self) { tab in
                page(for: tab)
            }
        }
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
            shownTab = selectedTab
        }
        .onChange(of: selectedTab) { _, tab in
            pageTask?.cancel()
            guard focus == .item(tab) else { return show(tab) }
            pageTask = Task {
                try? await Task.sleep(for: pageRest)
                guard !Task.isCancelled else { return }
                show(tab)
            }
        }
        .onChange(of: tabs) { _, now in
            builtTabs.formIntersection(now)
        }
        .onChange(of: focus) { _, newValue in
            ride.barHasFocus = newValue != nil
            focusIsInBar = newValue != nil
            // Focus selects, as it did in the system bar.
            if case .item(let tab) = newValue, tab != selectedTab {
                selectedTab = tab
            }
            if newValue == nil, MenuReturn.takesFocusBack(sinceMenu: menuPressed.map { Date.now.timeIntervalSince($0) }) {
                // One turn later: set inside the engine's own move, it is dropped.
                Task { focus = .item(selectedTab) }
            }
        }
        // Menu is ours only while the bar is on screen and there is a step left in the chain; on the
        // last step the system's own handling has to see the press (see SidebarShell).
        .onExitCommandIfEnabled(!selectedHidesChrome && exitOutcome != .leaveApp) {
            switch exitOutcome {
            case .focusRail:
                // The system bar scrolled the page back to its top here. Left where it was, the bar
                // came down over a page still scrolled deep into its rows.
                scrollToTopRequests[selectedTab, default: 0] += 1
                menuPressed = .now
                focus = .item(selectedTab)
            case .selectHome:
                selectedTab = .home
                focus = .item(.home)
            case .leaveApp:
                break
            }
        }
        .focusScope(shellFocus)
    }

    private func show(_ tab: ShellTab) {
        pageTask?.cancel()
        guard shownTab != tab else { return }
        switchDirection = shownTab.map { ShellPageSwitch.direction(from: $0, to: tab, in: tabs) } ?? 0
        withAnimation(ShellPageSwitch.fadeIn) {
            builtTabs.insert(tab)
            shownTab = tab
        }
    }

    private func page(for tab: ShellTab) -> some View {
        let isSelected = tab == selectedTab
        let isShown = tab == shownTab
        return content(tab)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // The room the bar takes, which the page's ROOT claims (see `reservesShellBar`).
            .environment(\.shellBarInset, TopBarMetrics.contentInset)
            .environment(\.shellBarScroll, ShellBarScroll(ride: ride, tab: tab))
            .environment(\.shellBarScrollToTop, scrollToTopRequests[tab] ?? 0)
            .environment(\.shellPageFocusRequest, pageFocusRequests[tab] ?? 0)
            .environment(\.shellPageIsShown, isShown)
            .onPreferenceChange(ShellChromeHiddenKey.self) { hidden in
                chromeHidden[tab] = hidden
            }
            // A kept page stays mounted but leaves the screen and the focus engine. It fades out
            // towards the side it lies on, and the arriving one fades in from the other.
            .opacity(isShown ? 1 : 0)
            .offset(x: slideDistance * ShellPageSwitch.restingSide(of: tab, shown: shownTab, in: tabs))
            .transition(
                AnyTransition.opacity.combined(with: .offset(x: slideDistance * switchDirection))
                    .animation(ShellPageSwitch.fadeIn)
            )
            .animation(ShellPageSwitch.animation(isShown: isShown), value: isShown)
            .allowsHitTesting(isSelected)
            .accessibilityHidden(!isSelected)
            // The shell opens on the content, as it did under the system bar.
            .prefersDefaultFocus(isSelected, in: shellFocus)
    }

    private var slideDistance: CGFloat {
        reduceMotion ? 0 : TopBarMetrics.pageSlide
    }

    private var barTabs: [ShellTab] { tabs.filter { $0 != .profiles } }

    private var bar: some View {
        ZStack {
            TopBarCapsule(
                tabs: barTabs, selectedTab: selectedTab, barIsFocused: focusIsInBar, ride: ride,
                focus: $focus, onClick: handFocusToPage
            )
            TopBarCorner(
                switchesProfiles: tabs.contains(.profiles), isSelected: selectedTab == .profiles,
                barIsFocused: focusIsInBar, focus: $focus, onClick: { handFocusToPage(.profiles) }
            )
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
        let tab = selectedTab
        show(tab)
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard focusIsInBar, selectedTab == tab else { return }
            handFocusToPage(tab)
        }
    }

    /// A click hands focus to the page under it. Clearing the binding alone left focus on the tab
    /// (measured); a reset in the shell's scope lands on the page that prefers default focus, which
    /// is the selected one.
    private func handFocusToPage(_ tab: ShellTab) {
        show(tab)
        resetFocus(in: shellFocus)
        pageFocusRequests[tab, default: 0] += 1
    }
}

/// The capsule: one piece of glass, the tabs on it, and the droplet that slides between them. Split
/// from the shell so the light of the page changes this and nothing else.
private struct TopBarCapsule: View {
    let tabs: [ShellTab]
    let selectedTab: ShellTab
    let barIsFocused: Bool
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
            TopBarDroplet(light: light, isFocused: barIsFocused)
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
                .animation(.easeOut(duration: 0.18), value: barIsFocused)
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
    /// Changes when the top bar asks the page under it to scroll back to its top.
    @Entry var shellBarScrollToTop = 0
    /// Changes when a click on the top bar hands focus to the page. The shell's focus reset only
    /// reaches SwiftUI views, so a page whose first stop is UIKit (the search keyboard) takes it here.
    @Entry var shellPageFocusRequest = 0
    /// The room the top bar takes above a tab's root page, zero everywhere else. Claimed once, by
    /// the page's root, and zeroed for everything inside it, so a pushed screen, a sheet or a cover
    /// never inherits it.
    @Entry var shellBarInset: CGFloat = 0
    /// False while a kept tab page sits hidden behind the one on screen. Kept pages stay mounted,
    /// so anything that animates on a clock (the Home banner's dwell line) has to stop by itself:
    /// it otherwise drew every frame under the other tabs, about 7% of the main thread while idle
    /// on Settings in a tvOS simulator trace.
    @Entry var shellPageIsShown = true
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
