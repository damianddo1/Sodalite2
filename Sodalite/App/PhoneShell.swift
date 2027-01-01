import SwiftUI

/// A page the iPhone's bar has no tab for. Settings leads to it.
enum PhonePlace: String, Identifiable {
    case liveTV, music, downloads, catalog

    var id: Self { self }
    var tab: AppTab {
        switch self {
        case .liveTV: .liveTV
        case .music: .music
        case .downloads: .downloads
        case .catalog: .catalog
        }
    }

    init?(_ tab: AppTab) {
        switch tab {
        case .liveTV: self = .liveTV
        case .music: self = .music
        case .downloads: self = .downloads
        case .catalog: self = .catalog
        default: return nil
        }
    }
}

/// The ways in that Settings shows on the iPhone, and what a tap on one does.
struct PhonePlaces {
    let places: [PhonePlace]
    let open: (PhonePlace) -> Void
}

extension EnvironmentValues {
    @Entry var phonePlaces: PhonePlaces?
}

enum PhoneShell {
    /// Discover is the discovery service's page, or the catalog where there is no such service. A viewer
    /// the catalog is hidden from gets neither.
    static func tabs(hidesCatalog: Bool) -> [ShellTab] {
        [.home] + (hidesCatalog ? [] : [.discover]) + [.browse(.library), .search]
    }

    static func places(available: [AppTab], hasDownloads: Bool, hasDiscover: Bool, isHidden: (AppTab) -> Bool) -> [PhonePlace] {
        var places: [PhonePlace] = []
        if available.contains(.liveTV) { places.append(.liveTV) }
        if available.contains(.music) { places.append(.music) }
        // Otherwise it is the Discover tab itself.
        if hasDiscover { places.append(.catalog) }
        if hasDownloads { places.append(.downloads) }
        return places.filter { !isHidden($0.tab) }
    }
}

#if os(iOS)
/// The profile's picture in the upper right corner, under the clock where a folding phone keeps that at
/// the side. It opens Settings.
struct PhoneAvatarButton: View {
    let name: String
    let url: URL?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ProfileAvatar(
                name: name, url: url, diameter: 34, font: AppType.font(size: 13, weight: 700),
                fill: AnyShapeStyle(LinearGradient(
                    colors: [Color.Theme.nexusAmber, RGBColor(hex: NexusPalette.ember).color],
                    startPoint: .topLeading, endPoint: .bottomTrailing)),
                textStyle: AnyShapeStyle(Color.Theme.nexusInk))
                .frame(width: PhoneMetrics.touch, height: PhoneMetrics.touch)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("tab.settings"))
    }

    /// Where its touch area starts, from the top and the right of the screen.
    static func place(on screen: CGSize, insets: EdgeInsets) -> CGSize {
        switch PhoneMetrics.shape(of: screen) {
        case .tall: return CGSize(width: 16, height: max(insets.top - 4, 20))
        case .openTall: return CGSize(width: 22, height: max(insets.top, 46))
        // On a line with the tabs, which are at the top.
        case .padTall, .padWide: return CGSize(width: 28, height: max(insets.top - 44, 32))
        case .short, .openWide:
            // In the column of the clock and the signal, below both.
            // A phone on its side keeps both edges clear instead.
            guard PhoneMetrics.keepsClockAside(insets) else { return CGSize(width: insets.trailing + 12, height: max(insets.top, 8)) }
            return CGSize(width: 26, height: PhoneMetrics.shape(of: screen) == .short ? 158 : 106)
        }
    }
}
#endif

#if os(iOS)
/// The iPad keyboard's way around: a number for each tab, Command-F for Search, and Escape for one step back.
/// iPadOS lists them while Command is held and in the menus at the top of the screen.
struct PadCommands: Commands {
    let appState: AppState

    var body: some Commands {
        CommandMenu(Text("pad.menu.go")) {
            ForEach(Array(appState.barTabs.enumerated()), id: \.element) { index, tab in
                Button { PadKeys.open(tab, appState) } label: { tab.title }
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
            }
            Divider()
            if appState.barTabs.contains(.search) {
                Button("pad.menu.find") {
                    PadKeys.open(.search, appState)
                    if appState.requestedBarTab != nil { appState.wantsSearchField = true }
                }
                .keyboardShortcut("f", modifiers: .command)
            }
            Button("common.back") { PadKeys.back() }.keyboardShortcut(.escape, modifiers: [])
        }
    }
}

@MainActor
enum PadKeys {
    /// Under a film, a sheet or a page that covers the screen, a tab would change out of sight.
    static func open(_ tab: ShellTab, _ appState: AppState) {
        guard root?.presentedViewController == nil else { return }
        appState.requestedBarTab = tab
    }

    /// The keyboard goes first, then the page on top, then the sheet it is in.
    static func back() {
        guard let root, let window = root.view.window else { return }
        var top = root
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        // The film has its own Escape.
        if PlayerLauncherHostVC.isPlayer(top) { return }
        // Asked first: without a keyboard `endEditing` says yes as well.
        if isTyping { window.endEditing(true); return }
        if let pages = pages(in: top) { pages.popViewController(animated: true); return }
        if top !== root, !top.isModalInPresentation { top.dismiss(animated: true) }
    }

    private static var isTyping: Bool {
        PadFirstResponder.found = nil
        UIApplication.shared.sendAction(#selector(UIResponder.padReportsItself), to: nil, from: nil, for: nil)
        return PadFirstResponder.found is UITextInput
    }

    private static var root: UIViewController? {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }.first
    }

    /// The stack on screen that has a page to leave.
    private static func pages(in controller: UIViewController) -> UINavigationController? {
        for child in controller.children.reversed() where child.viewIfLoaded?.window != nil {
            if let found = pages(in: child) { return found }
        }
        guard let stack = controller as? UINavigationController, stack.viewControllers.count > 1 else { return nil }
        return stack
    }
}

@MainActor
private enum PadFirstResponder {
    static weak var found: UIResponder?
}

private extension UIResponder {
    /// Sent to nobody in particular, which iPadOS hands to whoever has the keyboard.
    @objc func padReportsItself() { PadFirstResponder.found = self }
}
#endif
