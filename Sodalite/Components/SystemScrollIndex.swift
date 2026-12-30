import SwiftUI

extension View {
    /// Hides tvOS's own fast-scroll index (the column of dots UIKit draws at the trailing edge
    /// during a fast swipe) on the enclosing ScrollView. Apply it to that ScrollView's CONTENT.
    /// For a page that draws an index of its own, where the system one stacks a second rail
    /// beside it (Sodalite#203). No-op on iOS, which has no such index.
    func hidesSystemScrollIndex(_ hidden: Bool) -> some View {
        #if os(tvOS)
        background(SystemScrollIndexProbe(hidden: hidden).allowsHitTesting(false))
        #else
        self
        #endif
    }

    /// Keeps tvOS from switching the enclosing ScrollView to its own fast scrolling on a held button or
    /// a turn of the ring. On a long page that took the focus off the cards, flew past them grey, and
    /// came down in the first column. Without it the focus steps row by row, as on Home.
    /// Apply it to that ScrollView's CONTENT.
    func scrollsWithFocusOnly() -> some View {
        #if os(tvOS)
        background(FocusOnlyScrollProbe().allowsHitTesting(false))
        #else
        self
        #endif
    }
}

#if os(tvOS)
private struct SystemScrollIndexProbe: UIViewRepresentable {
    let hidden: Bool

    func makeUIView(context: Context) -> ProbeView { ProbeView() }

    func updateUIView(_ view: ProbeView, context: Context) {
        view.hidesIndex = hidden
    }

    final class ProbeView: UIView {
        var hidesIndex = false { didSet { apply() } }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            apply()
        }

        private func apply() {
            enclosingScrollView?.indexDisplayMode = hidesIndex ? .alwaysHidden : .automatic
        }
    }
}

private struct FocusOnlyScrollProbe: UIViewRepresentable {
    func makeUIView(context: Context) -> ProbeView { ProbeView() }
    func updateUIView(_ view: ProbeView, context: Context) {}

    final class ProbeView: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { enclosingScrollView?.scrollsWithFocusOnly() }
        }
    }
}

extension UIScrollView {
    /// Not public: UIKit has no other switch for it. Where a system no longer has this one, the
    /// page scrolls the system's way again.
    private static let disableFastScrolling = NSSelectorFromString("_setFocusFastScrollingDisabled:")

    /// `View.scrollsWithFocusOnly()` for a page UIKit draws.
    func scrollsWithFocusOnly() {
        let disable = Self.disableFastScrolling
        guard let method = class_getInstanceMethod(UIScrollView.self, disable) else { return }
        typealias Setter = @convention(c) (UIScrollView, Selector, Bool) -> Void
        unsafeBitCast(method_getImplementation(method), to: Setter.self)(self, disable, true)
    }
}

private extension UIView {
    var enclosingScrollView: UIScrollView? {
        var ancestor = superview
        while let view = ancestor, !(view is UIScrollView) { ancestor = view.superview }
        return ancestor as? UIScrollView
    }
}
#endif
