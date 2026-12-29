import SwiftUI

/// What Menu promises on a tab's page: the focus is in the top bar and the page stands at its top.
///
/// One press used to ask for both once. Pressed while a fast scroll was still running out, the scroll's
/// last movement took the focus out of the bar again within 50 ms and the page's one request was lost.
/// So the bar holds on to the focus for a moment, and the page asks until it is there.
nonisolated enum MenuReturn {
    /// How long after Menu a move out of the bar still belongs to the scroll before it.
    static let barHolds: TimeInterval = 0.3
    /// The scroll to the top, and the time after which the page looks whether it got there.
    static let scroll: TimeInterval = 0.25
    static let look: Duration = .milliseconds(350)
    static let mostTries = 6

    /// Whether the focus, having just left the bar, goes back into it.
    static func takesFocusBack(sinceMenu: TimeInterval?) -> Bool {
        guard let sinceMenu else { return false }
        return sinceMenu >= 0 && sinceMenu < barHolds
    }

    /// Whether the page asks again. Not once the viewer has gone back down into it.
    static func asksAgain(isScrolled: Bool, barHasFocus: Bool, tries: Int) -> Bool {
        isScrolled && barHasFocus && tries < mostTries
    }
}

extension View {
    /// Takes the page that owns `position` to its top when Menu leaves it for the top bar. The page
    /// has to say how far it is scrolled as well (`reportsShellBarScroll`).
    @ViewBuilder
    func returnsToTopOnMenu(_ position: Binding<ScrollPosition>, isRoot: Bool = true) -> some View {
        #if os(tvOS)
        modifier(ReturnsToTopOnMenu(position: position, isRoot: isRoot))
        #else
        self
        #endif
    }
}

#if os(tvOS)
private struct ReturnsToTopOnMenu: ViewModifier {
    @Binding var position: ScrollPosition
    let isRoot: Bool
    @Environment(\.shellBarScrollToTop) private var request
    @Environment(\.shellBarScroll) private var shellBarScroll
    @State private var returning: Task<Void, Never>?

    func body(content: Content) -> some View {
        content.onChange(of: request) {
            guard isRoot else { return }
            returning?.cancel()
            returning = Task {
                var tries = 0
                repeat {
                    withAnimation(.easeOut(duration: MenuReturn.scroll)) { position.scrollTo(edge: .top) }
                    tries += 1
                    try? await Task.sleep(for: MenuReturn.look)
                } while !Task.isCancelled && MenuReturn.asksAgain(
                    isScrolled: shellBarScroll?.isScrolled ?? false,
                    barHasFocus: shellBarScroll?.barHasFocus ?? false, tries: tries)
            }
        }
    }
}
#endif
