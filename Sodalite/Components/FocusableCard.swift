import SwiftUI

/// Focusable card avoiding tvOS's default white focus border; use instead of Button for media cards and settings tiles.
struct FocusableCard<Content: View>: View {
    /// Set on a card carrying a context menu, so the hold opens the menu and not the card (Sodalite#75).
    /// Declared before `action` so a call can set it and still pass the action as a trailing closure.
    var opensMenuOnHold = false
    let action: () -> Void
    var highlightsOnPress = false
    var exposesButtonSemantics = false
    /// Apple TV only: the card has no `MediaFocusRing`, which otherwise brings the lift's shadow along
    /// as a finished picture, so the shadow has to be drawn live.
    var castsLiveShadow = false
    /// Apple TV only, for a card without a menu: pressed as a `Button`. On a title page the gesture of
    /// `stableTap` missed about one press in three (measured 2027-01-01), a button none.
    var pressesAsButton = false
    @ViewBuilder let content: (_ isFocused: Bool) -> Content

    @FocusState private var isFocused: Bool
    /// For the lift, which is a distance: a wide card scales less than a poster.
    /// Boxed: as plain state it drew every card a second time the moment a scroll brought it in.
    @State private var measured = MeasuredSize()
    @GestureState private var isPressed = false
    @Environment(\.holdsMenu) private var holdsMenu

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

    @ViewBuilder
    private var baseCard: some View {
        #if os(tvOS)
        if pressesAsButton {
            Button {
                // The drift guard of `stableTap`.
                guard let since = measured.focusedSince,
                      Date().timeIntervalSince(since) >= StableTapModifier.stableFocusWindow else { return }
                action()
            } label: {
                card
            }
            .buttonStyle(BareCardStyle())
            .focused($isFocused)
            .onChange(of: isFocused, initial: true) { _, focused in measured.focusedSince = focused ? Date() : nil }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { measured.size = $0 }
            .focusResponse(response, isFocused: isHighlighted)
        } else {
            tappedCard
        }
        #else
        tappedCard
        #endif
    }

    private var tappedCard: some View {
        card
            .focusableSurface()
            .focused($isFocused)
            .stableTap(isFocused: isFocused, longPressOpensMenu: opensMenuOnHold) { action() }
            #if os(tvOS)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { measured.size = $0 }
            #endif
            .focusResponse(response, isFocused: isHighlighted)
    }

    private var response: FocusResponse {
        let lifted = FocusResponse.card.lifted(width: measured.size.width)
        #if os(tvOS)
        return castsLiveShadow ? lifted : lifted.flat
        #else
        return lifted
        #endif
    }

    private var card: some View {
        content(isHighlighted)
            #if os(tvOS)
            .environment(\.ringCastsShadow, !castsLiveShadow)
            #endif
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
        isFocused || holdsMenu
        #endif
    }
}

/// Read when focus changes, which redraws the card anyway.
@MainActor private final class MeasuredSize {
    var size: CGSize = .zero
    var focusedSince: Date?
}

#if os(tvOS)
/// Nothing of the system's: the card draws its own focus.
private struct BareCardStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}
#endif

extension EnvironmentValues {
    /// Whether a `MediaFocusRing` also draws the shadow its card lifts over (Apple TV).
    @Entry var ringCastsShadow = false
}

extension View {
    /// The lift of a card that wears a `MediaFocusRing` but has its own button style. On Apple TV the
    /// ring brings the shadow along as a finished picture.
    @ViewBuilder
    func ringedCardLift(isFocused: Bool) -> some View {
        #if os(tvOS)
        focusResponse(.card.flat, isFocused: isFocused).environment(\.ringCastsShadow, true)
        #else
        focusResponse(.card, isFocused: isFocused)
        #endif
    }
}
