#if os(tvOS)
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Which arrow presses of a stored title act the moment the button goes down. A tap only counts once
/// the thumb lets go, which makes moving between the buttons feel late by the length of the click.
///
/// Up and Down have no hold, so they never need to wait. Left and Right do on the timeline, where a
/// hold browses, and there they still wait for the release.
enum TransportPressDown {
    static func acts(on type: UIPress.PressType, isQuiet: Bool, isOnButtons: Bool, isMenuOpen: Bool) -> Bool {
        guard isQuiet else { return false }
        switch type {
        case .upArrow, .downArrow: return true
        // In a menu a hold jumps a whole second on the timing row.
        case .leftArrow, .rightArrow: return isOnButtons && !isMenuOpen
        default: return false
        }
    }

    /// A thumb that slides while it clicks must not move twice.
    static let swipePause: TimeInterval = 0.3
}

/// Watches arrows go down. It never recognizes, so it cannot delay or cancel the taps and holds that
/// share the view, and it takes no touches, so a thumb left on the pad does not use it up.
final class PressDownGestureRecognizer: UIGestureRecognizer {
    private let onDown: @MainActor (UIPress.PressType) -> Void

    init(onDown: @escaping @MainActor (UIPress.PressType) -> Void) {
        self.onDown = onDown
        super.init(target: nil, action: nil)
        allowedTouchTypes = []
        allowedPressTypes = [UIPress.PressType.upArrow, .downArrow, .leftArrow, .rightArrow]
            .map { NSNumber(value: $0.rawValue) }
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent) {
        for press in presses { onDown(press.type) }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent) { fail() }
    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent) { fail() }

    private func fail() {
        if state == .possible { state = .failed }
    }
}
#endif
