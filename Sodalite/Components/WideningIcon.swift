#if os(tvOS)
import SwiftUI

/// A round icon that turns white and widens to show its name while it is selected.
struct WideningIcon<Icon: View>: View {
    let title: Text
    let height: CGFloat
    let isFocused: Bool
    /// How visible it is at rest, on the card or on the bare page.
    var rest: (ground: Double, ink: Double) = (0.086, 0.94)
    @ViewBuilder let icon: Icon

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var titleWidth: CGFloat = 0

    static var ink: Color { Color(red: 0.043, green: 0.043, blue: 0.059) }

    var body: some View {
        HStack(spacing: 0) {
            icon
                .font(.system(size: height * 0.40, weight: .medium))
                .frame(width: height, height: height)
            title
                .font(AppType.font(size: height > 70 ? 27 : 25, weight: AppType.Weight.control))
                .fixedSize()
                .padding(.trailing, height * 0.42)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { titleWidth = $0 }
                .frame(width: isFocused ? titleWidth : 0, alignment: .leading)
                .clipped()
                .opacity(isFocused ? 1 : 0)
        }
        .foregroundStyle(isFocused ? Self.ink : .white.opacity(rest.ink))
        .background { Capsule().fill(.white.opacity(isFocused ? 0.95 : rest.ground)) }
        .contentShape(Capsule())
        // One movement for the icon and its neighbours. A new press turns it around from where it is.
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .timingCurve(0.3, 0.9, 0.25, 1, duration: 0.34), value: isFocused)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }
}

/// Draws the label as it is, which shows its own focus.
struct PlainPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.8 : 1)
    }
}
#endif
