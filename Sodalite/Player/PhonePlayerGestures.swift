import CoreGraphics
import Foundation

/// Every number behind touching the iPhone's player, in one place so it can be tuned on the phone.
/// Times are seconds, distances are points.
nonisolated enum PhoneTouchNumbers {
    // MARK: Controls
    /// The controls leave this long after the last touch.
    static let controlsHide: Double = 4.5
    /// Around the middle of the picture, seen or not, is the play button.
    static let middleRadius: CGFloat = 60

    // MARK: Taps
    /// The outer parts of the picture that skip, as a share of its width.
    static let sideShare: CGFloat = 0.34
    /// How long a tap at the side waits for a second one before it shows or hides the controls.
    static let singleTapWait: Double = 0.26
    /// Two taps at one side this close together skip.
    static let doubleTapWindow: Double = 0.3
    /// After a skip, one more tap within this adds another.
    static let skipRunWindow: Double = 0.7
    /// A finger that moved this far is no longer tapping.
    static let tapSlop: CGFloat = 14

    // MARK: Two fingers
    /// The second finger has this long to follow the first.
    static let secondFingerWithin: Double = 0.26
    /// Both have to be up again within this, counted from the second finger.
    static let twoFingerTapWithin: Double = 0.42
    /// Nothing else answers a tap for this long after two fingers.
    static let twoFingerMute: Double = 0.4
    /// How much further apart or closer together two fingers have to come for Fill or Fit.
    static let pinchDistance: CGFloat = 40

    // MARK: Hold
    static let holdDelay: Double = 0.42
    static let holdSpeed: Float = 2
    /// How strongly the phone taps the finger when the speed sets in, 0 to 1.
    static let holdTapStrength: CGFloat = 1
    /// Letting go of a hold is not a tap.
    static let holdMute: Double = 0.35

    // MARK: Brightness and volume
    /// The strips at the edges that take a vertical swipe, as a share of the width.
    static let levelEdgeShare: CGFloat = 0.18
    /// On an iPad such a share would be a fifth of a very wide picture.
    static let levelEdgePad: CGFloat = 96
    static let levelStart: CGFloat = 16

    // MARK: The bar
    /// How far a finger moves before the film follows. A touch alone changes nothing.
    static let barStart: CGFloat = 5
    /// Movement counts `barSlowGain + barSpeedGain x speed` times, at most `barMaxGain`; speed is in points
    /// per millisecond. Slow goes thumbnail by thumbnail, quick crosses the film.
    static let barSlowGain: Double = 0.24
    static let barSpeedGain: Double = 1.7
    static let barMaxGain: Double = 1.7
    /// Two reports of a finger closer together than this count as this far apart, in milliseconds.
    static let barShortestTick: Double = 4
    /// Seconds between two thumbnails.
    static let barStep: Double = 10
    /// Within this many seconds of where it started, the film stays exactly there.
    static let barCatch: Double = 8
}

/// One drag along the playback bar. It only ever moves from where the film is: where the finger lands does
/// not matter, so touching the bar can never jump.
nonisolated struct PhoneBarDrag: Equatable, Sendable {
    let origin: Double
    let duration: Double
    let width: CGFloat
    private var x: CGFloat
    private var time: Double
    /// Seconds moved so far, before they are put on a thumbnail.
    private(set) var moved: Double = 0

    init(origin: Double, duration: Double, width: CGFloat, x: CGFloat, time: Double) {
        (self.origin, self.duration, self.width, self.x, self.time) = (origin, duration, width, x, time)
    }

    static func gain(speed: Double) -> Double {
        min(PhoneTouchNumbers.barMaxGain, PhoneTouchNumbers.barSlowGain + PhoneTouchNumbers.barSpeedGain * speed)
    }

    mutating func move(to newX: CGFloat, at now: Double) {
        guard width > 0, duration > 1 else { return }
        let distance = Double(newX - x)
        let elapsed = max(PhoneTouchNumbers.barShortestTick, (now - time) * 1000)
        (x, time) = (newX, now)
        let seconds = distance / Double(width) * duration * Self.gain(speed: abs(distance) / elapsed)
        moved = max(-origin, min(duration - 1 - origin, moved + seconds))
    }

    /// The moment chosen.
    var target: Double {
        guard abs(moved) >= PhoneTouchNumbers.barCatch else { return origin }
        let steps = (moved / PhoneTouchNumbers.barStep).rounded()
        return max(0, min(duration - 1, origin + steps * PhoneTouchNumbers.barStep))
    }

    var isAtOrigin: Bool { abs(moved) < PhoneTouchNumbers.barCatch }
}

/// Reads all touches on the player and says what they mean. It sees every finger, also those on a button, so
/// two fingers work anywhere; a finger on a button is otherwise the button's own business.
nonisolated struct PhoneTouchReader: Sendable {
    /// What a finger came down on.
    enum Ground: Equatable, Sendable { case picture, bar, control }

    enum Action: Equatable, Sendable {
        case toggleControls
        /// The middle: play or pause, and show the controls.
        case middle
        case skip(Int)
        /// Play or pause and nothing else.
        case twoFingerTap
        case holdBegan, holdEnded
        case fill, fit
        /// `x` is where the finger was when it counted as a drag.
        case barBegan(x: CGFloat), barMoved(x: CGFloat), barEnded, barCancelled
        case levelBegan(isLeft: Bool), levelMoved(CGFloat), levelEnded
    }

    private struct Finger: Sendable {
        let ground: Ground
        let start: CGPoint
        var at: CGPoint
    }

    private enum Phase: Equatable, Sendable { case idle, pressed, held, bar, level, pair, spent }

    /// The picture, whose middle and sides mean something, and the whole player.
    var picture: CGRect = .zero
    var bounds: CGRect = .zero
    /// The strips for brightness and volume are no wider than this.
    var widestEdge: CGFloat = .infinity

    private var fingers: [Int: Finger] = [:]
    private var phase = Phase.idle
    private var firstAt = 0.0
    private var firstWasWaiting = false
    private var pairAt = 0.0
    private var pairIsTap = false
    private var pairDistance: CGFloat = 0
    private var holdAt: Double?
    private var toggleAt: Double?
    private var lastTap: (side: Int, at: Double)?
    private var lastSkip: (side: Int, at: Double)?
    private var mutedUntil = -Double.infinity

    /// Buttons ask this before they act: true while two fingers are down, and just after.
    func isMuted(at now: Double) -> Bool { phase == .pair || phase == .spent || now < mutedUntil }

    /// When `tick` wants to be called next.
    var deadline: Double? { [holdAt, toggleAt].compactMap { $0 }.min() }

    mutating func began(_ id: Int, at point: CGPoint, ground: Ground, time: Double) -> [Action] {
        fingers[id] = Finger(ground: ground, start: point, at: point)
        if fingers.count == 1 {
            phase = .pressed
            firstAt = time
            // A tap that still waits for its second finger-down is answered by this one, or by a hold.
            firstWasWaiting = toggleAt != nil
            if ground == .picture, time >= mutedUntil { holdAt = time + PhoneTouchNumbers.holdDelay }
            return []
        }
        guard fingers.count == 2, phase == .pressed || phase == .bar || phase == .level else {
            let ended = finish(phase, cancelled: true)
            phase = .spent
            forgetTaps()
            return ended
        }
        // Two fingers: whatever the first one was about to do is off.
        let ended = finish(phase, cancelled: true)
        pairIsTap = phase == .pressed && time - firstAt <= PhoneTouchNumbers.secondFingerWithin
            && fingers.values.allSatisfy { Self.distance($0.start, $0.at) < PhoneTouchNumbers.tapSlop }
        phase = .pair
        pairAt = time
        pairDistance = spread
        forgetTaps()
        return ended
    }

    mutating func moved(_ id: Int, to point: CGPoint, time: Double) -> [Action] {
        guard var finger = fingers[id] else { return [] }
        finger.at = point
        fingers[id] = finger
        let across = point.x - finger.start.x, down = point.y - finger.start.y
        switch phase {
        case .pressed:
            if finger.ground == .bar {
                guard abs(across) >= PhoneTouchNumbers.barStart else { return [] }
                phase = .bar
                return [.barBegan(x: point.x)]
            }
            guard finger.ground == .picture else { return [] }
            if abs(down) >= PhoneTouchNumbers.levelStart, abs(down) > abs(across), let isLeft = edge(finger.start) {
                holdAt = nil
                phase = .level
                return [.levelBegan(isLeft: isLeft), .levelMoved(down)]
            }
            if hypot(across, down) >= PhoneTouchNumbers.tapSlop { holdAt = nil }
            return []
        case .bar: return [.barMoved(x: point.x)]
        case .level: return [.levelMoved(down)]
        case .pair:
            if hypot(across, down) >= PhoneTouchNumbers.tapSlop { pairIsTap = false }
            guard fingers.values.contains(where: { $0.ground == .picture }) else { return [] }
            let change = spread - pairDistance
            guard abs(change) >= PhoneTouchNumbers.pinchDistance else { return [] }
            phase = .spent
            return [change > 0 ? .fill : .fit]
        case .idle, .held, .spent: return []
        }
    }

    mutating func ended(_ id: Int, time: Double) -> [Action] {
        guard let finger = fingers.removeValue(forKey: id) else { return [] }
        switch phase {
        case .pair, .spent:
            guard fingers.isEmpty else { return [] }
            let isTap = phase == .pair && pairIsTap && time - pairAt <= PhoneTouchNumbers.twoFingerTapWithin
            phase = .idle
            mutedUntil = time + PhoneTouchNumbers.twoFingerMute
            return isTap ? [.twoFingerTap] : []
        case .pressed:
            let isTap = finger.ground == .picture
                && Self.distance(finger.start, finger.at) < PhoneTouchNumbers.tapSlop && time >= mutedUntil
            phase = .idle
            holdAt = nil
            return isTap ? tapped(finger.at, down: firstAt, up: time) : []
        case .held, .bar, .level:
            let actions = finish(phase, cancelled: false)
            if phase == .held { mutedUntil = time + PhoneTouchNumbers.holdMute }
            phase = .idle
            return actions
        case .idle: return []
        }
    }

    mutating func cancelled(_ id: Int, time: Double) -> [Action] {
        guard fingers.removeValue(forKey: id) != nil else { return [] }
        let actions = finish(phase, cancelled: true)
        phase = fingers.isEmpty ? .idle : .spent
        forgetTaps()
        return actions
    }

    /// The system can take every finger at once, or the player may stop listening.
    mutating func reset() -> [Action] {
        let actions = finish(phase, cancelled: true)
        fingers = [:]
        phase = .idle
        forgetTaps()
        return actions
    }

    /// `mayHold` is false while paused, where a hold does nothing.
    mutating func tick(at now: Double, mayHold: Bool) -> [Action] {
        if let at = holdAt, now >= at {
            holdAt = nil
            guard mayHold, phase == .pressed else { return [] }
            phase = .held
            toggleAt = nil
            lastTap = nil
            return [.holdBegan]
        }
        if let at = toggleAt, now >= at {
            // A second finger-down is under way; its lift decides.
            toggleAt = nil
            if phase == .pressed, firstWasWaiting { return [] }
            return [.toggleControls]
        }
        return []
    }

    // MARK: - Taps

    private mutating func tapped(_ point: CGPoint, down: Double, up: Double) -> [Action] {
        if Self.distance(point, CGPoint(x: picture.midX, y: picture.midY)) < PhoneTouchNumbers.middleRadius {
            forgetTaps()
            return [.middle]
        }
        let side = side(of: point)
        if side != 0 {
            let doubles = lastTap.map { $0.side == side && down - $0.at <= PhoneTouchNumbers.doubleTapWindow } == true
            let goesOn = lastSkip.map { $0.side == side && down - $0.at <= PhoneTouchNumbers.skipRunWindow } == true
            if doubles || goesOn {
                forgetTaps()
                lastSkip = (side, up)
                return [.skip(side)]
            }
            // Waited long enough already, so the first tap's own answer comes before this one waits.
            let late: [Action] = firstWasWaiting && toggleAt == nil && lastTap != nil ? [.toggleControls] : []
            lastTap = (side, up)
            toggleAt = up + PhoneTouchNumbers.singleTapWait
            return late
        }
        forgetTaps()
        return [.toggleControls]
    }

    private func side(of point: CGPoint) -> Int {
        guard picture.width > 0 else { return 0 }
        let share = (point.x - picture.minX) / picture.width
        return share < PhoneTouchNumbers.sideShare ? -1 : share > 1 - PhoneTouchNumbers.sideShare ? 1 : 0
    }

    private func edge(_ point: CGPoint) -> Bool? {
        let strip = min(widestEdge, bounds.width * PhoneTouchNumbers.levelEdgeShare)
        return point.x < bounds.minX + strip ? true : point.x > bounds.maxX - strip ? false : nil
    }

    private mutating func forgetTaps() {
        (holdAt, toggleAt, lastTap, lastSkip) = (nil, nil, nil, nil)
    }

    private func finish(_ phase: Phase, cancelled: Bool) -> [Action] {
        switch phase {
        case .held: [.holdEnded]
        case .bar: [cancelled ? .barCancelled : .barEnded]
        case .level: [.levelEnded]
        default: []
        }
    }

    private var spread: CGFloat {
        let points = fingers.values.map(\.at)
        return points.count == 2 ? Self.distance(points[0], points[1]) : 0
    }

    private static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
}
