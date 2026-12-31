#if os(tvOS)
import SwiftUI

extension EnvironmentValues {
    /// Set by `TitleButtonBar`: its buttons are drawn as one bar instead of separate pills.
    @Entry var isInTitleBar = false
}

/// The buttons of a title page: Play in white, and every other action as an icon in one glass bar
/// beside it. The name of the selected icon stands under it, outside the layout, so moving along the
/// bar never shifts a button.
struct TitleButtonBar<Primary: View, Actions: View>: View {
    @ViewBuilder let primary: () -> Primary
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        HStack(spacing: 22) {
            primary()
            HStack(spacing: 4) { actions() }
                .padding(.horizontal, 6)
                .frame(height: TitleBarButtonStyle.height)
                .background { Color.clear.appGlass(in: Capsule()) }
        }
        .environment(\.isInTitleBar, true)
    }
}

struct TitleBarButtonStyle: ButtonStyle {
    var isPrimary = false
    var subtitle: String?
    /// How far through the title the viewer is, drawn along the foot of Play.
    var progress: Double?
    var isLoading = false

    static let height: CGFloat = 68
    private static let icon: CGFloat = 56
    private static let ink = Color(red: 0.043, green: 0.043, blue: 0.059)

    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        Group {
            if isPrimary { play(configuration) } else { action(configuration) }
        }
        .focusResponse(
            FocusResponse(
                scale: isPrimary ? 1.05 : 1.12,
                shadow: .init(opacity: 0.3, radius: 14, y: 6),
                animation: FocusResponse.card.animation
            ),
            isFocused: isFocused, isPressed: configuration.isPressed, pressedScale: 0.96
        )
    }

    private func play(_ configuration: Configuration) -> some View {
        HStack(spacing: 14) {
            if isLoading {
                NexusLoader(.button(.light)).tint(Self.ink)
            } else {
                configuration.label.labelStyle(.iconOnly).font(.system(size: 25, weight: .semibold))
            }
            configuration.label.labelStyle(.titleOnly)
            if let subtitle, !subtitle.isEmpty {
                Text(verbatim: subtitle)
                    .font(AppType.font(size: 24, weight: AppType.Weight.control))
                    .opacity(0.62)
            }
        }
        .font(AppType.button)
        .lineLimit(1)
        .fixedSize()
        .foregroundStyle(Self.ink)
        .padding(.horizontal, 34)
        .frame(height: Self.height)
        .background(.white.opacity(isFocused ? 1 : 0.86))
        .overlay(alignment: .bottomLeading) {
            if let progress {
                GeometryReader { geometry in
                    Rectangle().fill(Self.ink.opacity(0.16))
                    Rectangle().fill(Self.ink.opacity(0.75))
                        .frame(width: geometry.size.width * min(max(progress, 0), 1))
                }
                .frame(height: 5)
            }
        }
        .clipShape(Capsule())
        .overlay {
            Capsule()
                .strokeBorder(.white, lineWidth: 2)
                .padding(-6)
                .opacity(isFocused ? 0.9 : 0)
        }
    }

    private func action(_ configuration: Configuration) -> some View {
        Group {
            if isLoading {
                NexusLoader(.button(isFocused ? .light : .dark))
            } else {
                configuration.label.labelStyle(.iconOnly).font(.system(size: 25, weight: .semibold))
            }
        }
        .foregroundStyle(isFocused ? Self.ink : .white)
        .frame(width: Self.icon, height: Self.icon)
        .background(Circle().fill(.white.opacity(isFocused ? 1 : 0)))
        .overlay(alignment: .top) {
            if isFocused {
                HStack(spacing: 10) {
                    configuration.label.labelStyle(.titleOnly)
                    if let subtitle, !subtitle.isEmpty {
                        Text(verbatim: subtitle).opacity(0.7)
                    }
                }
                .font(AppType.cardSubtitle)
                .foregroundStyle(.white)
                .lineLimit(1)
                .fixedSize()
                .shadow(color: .black.opacity(0.6), radius: 6)
                .offset(y: Self.icon + 14)
                .accessibilityHidden(true)
            }
        }
    }
}
#endif
