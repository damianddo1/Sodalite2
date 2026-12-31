import Foundation

/// How a held Down or Up, or a long turn of the ring, gathers speed in a long grid.
///
/// The system moves the focus in even steps however long it is asked to. So the steps get longer: past
/// the first moments only every second row takes the focus, then every third, and so on. The focus still
/// goes from poster to poster, and stops on one the moment the button is let go.
nonisolated struct GridRush: Equatable {
    /// The system's own steps come 0.1 s apart. Moves further apart than this are quick single presses,
    /// and a press is always one row.
    static let quickest: TimeInterval = 0.17
    /// A run that has gathered speed is not broken off by one slow frame. Nothing for this long ends it.
    static let pause: TimeInterval = 0.25
    /// Milliseconds between two rows that get their cards after a fast run.
    static let settling = 60
    /// How long a run lasts before each longer step.
    static let gears: [(after: TimeInterval, rows: Int)] = [(0, 1), (1.2, 2), (2.2, 3), (3.4, 4), (5, 6), (7, 8)]

    /// Rows from one stop to the next.
    private(set) var stride = 1
    private var began: TimeInterval?
    private var last: TimeInterval?
    private(set) var goesDown = true

    /// Cards on rows that are only flown past stay plain.
    var isRushing: Bool { stride > 1 }
    /// A held button or a turning ring, not a press or two.
    var isRunning: Bool {
        guard let began, let last else { return false }
        return last - began > Self.pause
    }

    /// The focus went from one row to another. Sideways moves end a run.
    mutating func moved(from: Int, to: Int, at time: TimeInterval) {
        guard from != to else { return rest() }
        let down = to > from
        if let last, let began, time - last <= (isRushing ? Self.pause : Self.quickest), down == goesDown {
            self.last = time
            stride = Self.stride(after: time - began)
        } else {
            began = time
            last = time
            stride = 1
        }
        goesDown = down
    }

    mutating func rest() { self = GridRush() }

    static func stride(after held: TimeInterval) -> Int {
        gears.last { held >= $0.after }?.rows ?? 1
    }

    /// Whether a row takes the focus. The first and the last always do, so a run ends on them, and so
    /// does the one before the last: the last may be too short to reach this column.
    func stops(at row: Int, from focused: Int, rows: Int) -> Bool {
        stride == 1 || row == 0 || row >= rows - 2 || (row - focused).isMultiple(of: stride)
    }
}

/// Which rows of a long grid exist and which are drawn.
nonisolated struct GridWindow: Equatable {
    /// Stops kept ready beyond the screen, for the focus. A held button stops for good, or leaves the
    /// grid altogether, where it finds no next row.
    static let stopsAhead = 4
    static let leastAhead = 10
    static let drawnBeyond = 1
    /// Rows a screen can show.
    static let onScreen = 3

    let ready: Range<Int>
    let drawn: Range<Int>

    /// `top` is the first row on screen. The focus runs ahead of it while the page catches up. A grid
    /// behind another page keeps only what is drawn: every focus move costs time for each card there is.
    init(top: Int, focused: Int?, rows: Int, stride: Int = 1, isBehind: Bool = false) {
        func clamp(_ row: Int) -> Int { min(max(row, 0), rows) }
        let near = focused ?? top
        let ahead = max(Self.leastAhead, stride * Self.stopsAhead)
        drawn = clamp(top - Self.drawnBeyond)..<clamp(top + Self.onScreen + Self.drawnBeyond)
        guard !isBehind else {
            ready = drawn
            return
        }
        ready = clamp(min(top, near) - ahead)..<clamp(max(top, near) + Self.onScreen + ahead)
    }

    /// On a held button the focus is some rows ahead of the page. A single step never is.
    static func isOnScreen(_ focused: Int, top: Int) -> Bool {
        (top - 1...top + 2).contains(focused)
    }

    /// Where the page brings a selected row to rest, from the top of what it shows: near its foot on the
    /// way down, near its top on the way up. Measured on tvOS 27.
    static func restingPlace(goesDown: Bool, pageHeight: CGFloat, cellHeight: CGFloat) -> CGFloat {
        goesDown ? pageHeight - cellHeight - 104 : 27
    }
}
