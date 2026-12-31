#if os(tvOS)
import UIKit

/// The up and down movement of a page, for the focus engine alone. A scroll view would also bring the
/// system's own fast scrolling, which takes the focus off the cards while a button is held.
final class FocusPage: UIView, UIFocusItemScrollableContainer {
    var scrolled: () -> Void = {}
    /// A grid standing in the page, which draws only what is on the screen.
    var gridScrolled: () -> Void = {}

    var contentSize = CGSize.zero

    var visibleSize: CGSize { bounds.size }

    var contentOffset: CGPoint {
        get { bounds.origin }
        set {
            guard newValue != bounds.origin else { return }
            bounds.origin = newValue
            scrolled()
            gridScrolled()
        }
    }
}
#endif
