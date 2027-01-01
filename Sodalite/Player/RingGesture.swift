import CoreGraphics
import Foundation

/// Tells a thumb circling the clickpad's ring from a swipe that starts there, from positions in the
/// pad's own -1...1 range (up is positive). Free of GameController so it is testable without a remote.
struct RingGesture: Equatable {
    enum Event: Equatable {
        case none, began, ended
        /// Turns since the last reading, clockwise positive.
        case turned(Double)
    }

    private enum Phase: Equatable {
        case idle, watching([CGPoint], angle: Double), turning, refused
    }

    /// A touch has to start this far out to count as one on the ring.
    static let innerRadius: CGFloat = 0.45
    /// Closer to the middle than this the angle means nothing.
    static let deadRadius: CGFloat = 0.3
    /// How far round the thumb goes before it is judged.
    static let decidingAngle = Double.pi / 3
    /// How far the path must bow outward, as a share of its own length. A circle bows 0.13 over the
    /// deciding angle, a straight swipe along the edge 0, and a thumb's natural swipe about 0.05.
    static let leastBow: CGFloat = 0.08

    private var phase = Phase.idle
    private var last: CGPoint?

    var isTurning: Bool { phase == .turning }
    /// The touch is on the ring and could still be either, so a swipe should wait.
    var isWatching: Bool { if case .watching = phase { true } else { false } }

    mutating func moved(to point: CGPoint) -> Event {
        let radius = hypot(point.x, point.y)
        switch phase {
        case .refused:
            return .none
        case .idle:
            last = point
            phase = radius >= Self.innerRadius ? .watching([point], angle: 0) : .refused
            return .none
        case .watching(var path, var angle):
            guard radius >= Self.deadRadius, let last else { phase = .refused; return .none }
            angle += Self.clockwise(from: last, to: point)
            self.last = point
            path.append(point)
            guard abs(angle) >= Self.decidingAngle else {
                phase = .watching(path, angle: angle)
                return .none
            }
            guard Self.outwardBow(of: path) >= Self.leastBow else { phase = .refused; return .none }
            phase = .turning
            return .began
        case .turning:
            guard radius >= Self.deadRadius else { last = nil; return .none }
            defer { last = point }
            guard let last else { return .none }
            let angle = Self.clockwise(from: last, to: point)
            return angle == 0 ? .none : .turned(angle / (2 * .pi))
        }
    }

    /// The thumb left, or the pad was clicked: `refusing` ignores the rest of the touch.
    mutating func stop(refusing: Bool = false) -> Event {
        let wasTurning = isTurning
        phase = refusing ? .refused : .idle
        last = nil
        return wasTurning ? .ended : .none
    }

    private static func clockwise(from a: CGPoint, to b: CGPoint) -> Double {
        let angle = Double(atan2(a.y, a.x) - atan2(b.y, b.x))
        return angle > .pi ? angle - 2 * .pi : angle < -.pi ? angle + 2 * .pi : angle
    }

    /// The farthest the path strays from the straight line between its ends, away from the middle of the pad.
    private static func outwardBow(of path: [CGPoint]) -> CGFloat {
        guard let a = path.first, let b = path.last else { return 0 }
        let dx = b.x - a.x, dy = b.y - a.y, length = hypot(dx, dy)
        guard length > 0 else { return 0 }
        func side(_ p: CGPoint) -> CGFloat { (dx * (p.y - a.y) - dy * (p.x - a.x)) / length }
        let middle: CGFloat = side(.zero) < 0 ? -1 : 1
        return (path.map { -middle * side($0) }.max() ?? 0) / length
    }
}
