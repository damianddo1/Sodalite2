import SwiftUI

/// Focusable card avoiding tvOS's default white focus border; use instead of Button for media cards and settings tiles.
struct FocusableCard<Content: View>: View {
    /// Set on a card carrying a context menu, so the hold opens the menu and not the card (Sodalite#75).
    /// Declared before `action` so a call can set it and still pass the action as a trailing closure.
    var opensMenuOnHold = false
    let action: () -> Void
    var highlightsOnPress = false
    var exposesButtonSemantics = false
    @ViewBuilder let content: (_ isFocused: Bool) -> Content

    @Environment(\.cardMenuWillOpen) private var cardMenuWillOpen
    @FocusState private var isFocused: Bool
    /// For the lift, which is a distance: a wide card scales less than a poster.
    /// Boxed: as plain state it drew every card a second time the moment a scroll brought it in.
    @State private var measured = MeasuredWidth()
    @GestureState private var isPressed = false

    @ViewBuilder
    var body: some View {
        if exposesButtonSemantics {
            pressAwareCard
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { action() }
        } else {
            pressAwareCard
        }
    }

    private var baseCard: some View {
        content(isHighlighted)
            .focusableSurface()
            .focused($isFocused)
            .stableTap(isFocused: isFocused, longPressOpensMenu: opensMenuOnHold, onHold: opensMenuOnHold ? cardMenuWillOpen : nil) { action() }
            #if os(tvOS)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { measured.width = $0 }
            #endif
            .focusResponse(.card.lifted(width: measured.width), isFocused: isHighlighted)
    }

    @ViewBuilder
    private var pressAwareCard: some View {
        #if os(iOS)
        if highlightsOnPress {
            baseCard.simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .updating($isPressed) { value, pressed, _ in
                        pressed = abs(value.translation.width) <= 24
                            && abs(value.translation.height) <= 24
                    }
            )
        } else {
            baseCard
        }
        #else
        baseCard
        #endif
    }

    private var isHighlighted: Bool {
        #if os(iOS)
        isFocused || (highlightsOnPress && isPressed)
        #else
        isFocused
        #endif
    }
}

/// Read when focus changes, which redraws the card anyway.
@MainActor private final class MeasuredWidth {
    var width: CGFloat = 0
}
