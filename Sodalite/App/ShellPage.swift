import SwiftUI

/// What a shell tells one tab's page. An object, not plain environment values: a changed value there
/// makes SwiftUI look through everything the page holds, which at a tab switch took longer than the
/// switch itself. This way only a view that asks for the changed thing is looked at.
@MainActor @Observable
final class ShellPage {
    fileprivate(set) var isShown = false
    /// Shown, and the focus is in it and not in the bar above.
    var isEntered = true
    /// Bumped when Menu brings the viewer up to the bar; the page answers by scrolling to its top.
    fileprivate(set) var toTopRequests = 0
    /// Bumped when a click on the bar hands the focus to the page. The shell's focus reset only reaches
    /// SwiftUI views, so a page whose first stop is UIKit (the search keyboard) takes it here.
    fileprivate(set) var focusRequests = 0
    /// Built ahead of its first visit, so it fetches what it shows although nobody sees it yet.
    @ObservationIgnored fileprivate(set) var isPrepared = false
}

/// The pages of one shell, by tab.
@MainActor
final class ShellPages {
    private var pages: [ShellTab: ShellPage] = [:]

    subscript(tab: ShellTab) -> ShellPage {
        if let page = pages[tab] { return page }
        let page = ShellPage()
        pages[tab] = page
        return page
    }

    func show(_ tab: ShellTab) {
        let arriving = self[tab]
        for page in pages.values where page !== arriving && page.isShown { page.isShown = false }
        if !arriving.isShown { arriving.isShown = true }
    }

    func prepare(_ tab: ShellTab) { self[tab].isPrepared = true }
    func requestTop(_ tab: ShellTab) { self[tab].toTopRequests += 1 }
    func requestFocus(_ tab: ShellTab) { self[tab].focusRequests += 1 }
}

extension EnvironmentValues {
    @Entry var shellPage: ShellPage?
    /// The same for a shell that keeps no `ShellPage` (the sidebar, iOS and the Mac).
    @Entry var shellPageIsShown = true
}

/// False while a kept tab page sits hidden behind the one on screen. Kept pages stay mounted, so
/// anything that animates on a clock (the Home banner's dwell line) has to stop by itself: it otherwise
/// drew every frame under the other tabs, about 7% of the main thread while idle on Settings in a tvOS
/// simulator trace.
@propertyWrapper
struct ShellPageIsShown: DynamicProperty {
    @Environment(\.shellPage) private var page
    @Environment(\.shellPageIsShown) private var flag

    var wrappedValue: Bool { page?.isShown ?? flag }
}

/// How much of a page is worth keeping. Every focus move, in the bar or in a page, costs time for each
/// card that exists anywhere, so a page behind another holds only what it would show first, and gets the
/// rest back once the viewer goes into it.
enum ShellPageReadiness: Hashable {
    case behind, passing, entered

    /// Longer than a walk along the bar takes to come back.
    static let letsGoAfter: Duration = .milliseconds(1500)

    init(isShown: Bool, isEntered: Bool) {
        self = !isShown ? .behind : isEntered ? .entered : .passing
    }
}

@propertyWrapper
struct ShellPageReady: DynamicProperty {
    @Environment(\.shellPage) private var page
    @ShellPageIsShown private var isShown

    var wrappedValue: ShellPageReadiness { .init(isShown: isShown, isEntered: page?.isEntered ?? true) }
}

/// Which pages the top bar builds before anyone asks for them, so that a first visit is as quick as a
/// second one. Only those that everyone walks through; the others wait to be opened.
enum ShellPagePreparation {
    /// After the app has opened, and between two pages.
    static let firstWait: Duration = .seconds(3)
    static let wait: Duration = .milliseconds(700)
    /// Building one takes a moment, which a viewer who is moving around would see.
    static let quiet: TimeInterval = 1.2

    static func next(tabs: [ShellTab], built: Set<ShellTab>) -> ShellTab? {
        tabs.first { tab in
            guard !built.contains(tab) else { return false }
            switch tab {
            case .browse, .discover, .home, .app(.search), .app(.catalog), .app(.settings): return true
            default: return false
            }
        }
    }
}
