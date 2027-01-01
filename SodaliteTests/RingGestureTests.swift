import CoreGraphics
import Foundation
import Testing
@testable import Sodalite

@Suite("Turning the remote's ring")
struct RingGestureTests {
    /// Runs a path and returns whether it began and how many turns it made after that.
    private func run(_ path: [CGPoint], _ ring: inout RingGesture) -> (began: Bool, turns: Double) {
        var began = false, turns = 0.0
        for point in path {
            switch ring.moved(to: point) {
            case .began: began = true
            case .turned(let t): turns += t
            case .none, .ended: break
            }
        }
        return (began, turns)
    }

    /// Clockwise degrees from the top, optionally an uneven circle.
    private func arc(_ from: Double, _ to: Double, wobble: Double = 0) -> [CGPoint] {
        stride(from: from, through: to, by: to > from ? 5 : -5).map { degrees in
            let a = degrees * .pi / 180, r = 0.75 + wobble * sin(3 * a)
            return CGPoint(x: r * sin(a), y: r * cos(a))
        }
    }

    private func line(_ a: CGPoint, _ b: CGPoint) -> [CGPoint] {
        (0...20).map { CGPoint(x: a.x + (b.x - a.x) * CGFloat($0) / 20, y: a.y + (b.y - a.y) * CGFloat($0) / 20) }
    }

    @Test("round and round clockwise goes forward, the other way back")
    func turns() {
        var ring = RingGesture()
        let forward = run(arc(0, 1140), &ring)
        #expect(forward.began)
        #expect(abs(forward.turns - 3) < 0.03)
        #expect(ring.stop() == .ended)
        let back = run(arc(0, -780), &ring)
        #expect(back.began)
        #expect(abs(back.turns + 2) < 0.03)
    }

    @Test("an uneven circle counts, wherever it starts", arguments: [0.0, 45, 90, 135, 180, 225, 270, 315])
    func uneven(start: Double) {
        var ring = RingGesture()
        #expect(run(arc(start, start + 360, wobble: 0.04), &ring).began)
    }

    @Test("a straight swipe is never a turn, even along the edge")
    func swipes() {
        for (a, b) in [(CGPoint(x: 0.8, y: 0.6), CGPoint(x: 0.8, y: -0.6)), (CGPoint(x: -0.9, y: 0.1), CGPoint(x: 0.9, y: 0.1)),
                       (CGPoint(x: -0.9, y: 0.4), CGPoint(x: 0.9, y: 0.4)), (CGPoint(x: 0.5, y: 0.9), CGPoint(x: 0.4, y: -0.9)),
                       (CGPoint(x: 0, y: 0.1), CGPoint(x: 0.9, y: 0))] {
            var ring = RingGesture()
            #expect(!run(line(a, b), &ring).began, "\(a) to \(b)")
            #expect(!ring.isWatching)
        }
    }

    @Test("a click ends the turn and keeps the rest of the touch")
    func click() {
        var ring = RingGesture()
        #expect(run(arc(0, 180), &ring).began)
        #expect(ring.stop(refusing: true) == .ended)
        #expect(!run(arc(180, 540), &ring).began)
        #expect(ring.stop() == .none)
        #expect(run(arc(0, 180), &ring).began)
    }

    @Test("the sensitivity is kept, starts at medium, and an older synced record leaves it alone")
    func preference() {
        let name = "RingGestureTests", defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let prefs = PlaybackPreferences(store: defaults)
        #expect(prefs.ringSensitivity == .medium)
        prefs.ringSensitivity = .high
        #expect(PlaybackPreferences(store: defaults).ringSensitivity == .high)
        var payload = ProfilePlaybackPayload(collecting: prefs, stamp: .now)
        #expect(payload.ringSensitivity == "high")
        payload.ringSensitivity = nil
        payload.apply(to: prefs)
        #expect(prefs.ringSensitivity == .high)
        #expect(PlaybackPreferences.RingSensitivity.allCases.map(\.secondsPerTurn) == [0, 360, 720, 1080])
    }
}
