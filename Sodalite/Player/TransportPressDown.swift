#if os(tvOS)
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Which presses of a stored title act the moment the button goes down. A tap only counts once
/// the thumb lets go, which makes moving between the buttons feel late by the length of the click.
///
/// Up and Down have no hold, so they never need to wait. Left and Right skip on the timeline, where a
/// hold browses: the skip is then the hold's first step.
enum TransportPressDown {
    ///
    /// `isMenuPress` is a Select that opens a menu or picks a row, or a Back inside one. Every other Select
    /// and Back waits: a hold may mean something else, or the press may leave the player.
    static func acts(on type: UIPress.PressType, isQuiet: Bool, isOnButtons: Bool, isOnTimeline: Bool = false,
                     isMenuPress: Bool = false) -> Bool {
        guard isQuiet else { return false }
        switch type {
        case .upArrow, .downArrow: return true
        // The menus above the buttons too.
        case .leftArrow, .rightArrow: return isOnButtons || isOnTimeline
        case .select, .menu: return isMenuPress
        default: return false
        }
    }

    /// How long a held Up or Down waits before it moves again: once to be sure it is a hold, then
    /// steadily, then a row with every picture the screen shows, for a list of forty languages.
    static func repeatDelay(after repeats: Int) -> Duration {
        switch repeats {
        case 0: .milliseconds(350)
        case ..<9: .milliseconds(90)
        default: .milliseconds(45)
        }
    }

    /// Rows a swipe has moved after this much travel. The first comes early, so a short swipe answers;
    /// the next take longer, because the touch surface reports more travel than the thumb made.
    static func swipeSteps(_ travel: CGFloat) -> Int {
        let distance = abs(travel)
        guard distance >= 110 else { return 0 }
        return (travel < 0 ? -1 : 1) * (1 + Int((distance - 110) / 230))
    }

    /// A thumb that slides while it clicks must not move twice.
    static let swipePause: TimeInterval = 0.3
}

/// Watches buttons go down and up. It never recognizes, so it cannot delay or cancel the taps and holds that
/// share the view, and it takes no touches, so a thumb left on the pad does not use it up.
final class PressDownGestureRecognizer: UIGestureRecognizer {
    private let onDown: @MainActor (UIPress.PressType) -> Void
    private let onUp: @MainActor () -> Void

    init(onDown: @escaping @MainActor (UIPress.PressType) -> Void, onUp: @escaping @MainActor () -> Void) {
        self.onDown = onDown
        self.onUp = onUp
        super.init(target: nil, action: nil)
        allowedTouchTypes = []
        allowedPressTypes = [UIPress.PressType.upArrow, .downArrow, .leftArrow, .rightArrow, .select, .menu]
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

    /// Every way a press can end comes through here, so a repeat never outlives it.
    override func reset() {
        super.reset()
        onUp()
    }

    private func fail() {
        onUp()
        if state == .possible { state = .failed }
    }
}
#endif
