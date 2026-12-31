#if !os(macOS)
import SwiftUI

/// The small mark of a single skip, at the side it goes to. The arrow turns into place; the number,
/// which adds up over separate presses, stays still. Always mounted, so a press only shows it.
struct SkipMarkView: View {
    let mark: SkipMark

    var body: some View {
        SkipMarkBadge(mark: mark)
            .position(x: mark.direction < 0 ? 228 : 1692, y: 540)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The mark itself, 136 points across.
struct SkipMarkBadge: View {
    let mark: SkipMark
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            // Drawn, like the bar's buttons: live glass over a playing film costs it frames.
            Circle()
                .fill(LinearGradient(stops: [
                    .init(color: .white.opacity(0.26), location: 0),
                    .init(color: .white.opacity(0.10), location: 0.4),
                    .init(color: .white.opacity(0.08), location: 0.62),
                    .init(color: .white.opacity(0.18), location: 1),
                ], startPoint: .topLeading, endPoint: .bottomTrailing))
                .background(Circle().fill(.black.opacity(0.22)))
                .overlay(Circle().strokeBorder(LinearGradient(
                    colors: [.white.opacity(0.5), .white.opacity(0.12), .white.opacity(0.3)],
                    startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.5))
            SkipArrow()
                .scaleEffect(x: mark.direction < 0 ? -1 : 1)
                .keyframeAnimator(initialValue: 0.0, trigger: mark.presses) { arrow, angle in
                    arrow.rotationEffect(.degrees(angle), anchor: SkipArrow.middle)
                } keyframes: { _ in
                    MoveKeyframe(reduceMotion ? 0 : -50.0 * Double(mark.direction))
                    CubicKeyframe(0, duration: 0.32)
                }
                .frame(width: 92, height: 92)
            Text(verbatim: "\(mark.seconds)")
                .font(AppType.font(size: mark.seconds > 99 ? 23 : 28, weight: 680))
                .monospacedDigit()
                .offset(y: 2)
        }
        .foregroundStyle(.white)
        .frame(width: 136, height: 136)
        .opacity(mark.isShown ? 1 : 0)
        .animation(.easeOut(duration: mark.isShown ? 0.1 : 0.25), value: mark.isShown)
    }
}

/// Three quarters of a turn with its head at the top, clockwise.
private struct SkipArrow: View {
    static let middle = UnitPoint(x: 0.5, y: 0.52)

    var body: some View {
        ZStack {
            Turn().stroke(style: StrokeStyle(lineWidth: 5, lineCap: .round))
            Head().fill()
            Head().stroke(style: StrokeStyle(lineWidth: 2.8, lineJoin: .round))
        }
    }

    private nonisolated struct Turn: Shape {
        func path(in rect: CGRect) -> Path {
            let unit = rect.width / 100
            return Path { path in
                path.addArc(center: CGPoint(x: 50 * unit, y: 52 * unit), radius: 35.5 * unit,
                            startAngle: .degrees(-62), endAngle: .degrees(270), clockwise: false)
            }
        }
    }

    private nonisolated struct Head: Shape {
        func path(in rect: CGRect) -> Path {
            let unit = rect.width / 100
            return Path { path in
                path.move(to: CGPoint(x: 49 * unit, y: 5.5 * unit))
                path.addLine(to: CGPoint(x: 61 * unit, y: 16.5 * unit))
                path.addLine(to: CGPoint(x: 49 * unit, y: 27.5 * unit))
                path.closeSubpath()
            }
        }
    }
}
#endif
