import Foundation
import Testing
@testable import Sodalite

@MainActor
struct PosterGridTests {
    /// What the system does on a held button: from the focused row to the next one that takes the focus.
    private func hold(seconds: TimeInterval, rows: Int, from start: Int = 0, down: Bool = true) -> (stops: [Int], rush: GridRush) {
        var rush = GridRush()
        var row = start, stops = [start]
        var time = 0.0
        while time < seconds {
            let ahead = down ? Array(row + 1..<max(rows, row + 1)) : Array((0..<row).reversed())
            guard let next = ahead.first(where: { rush.stops(at: $0, from: row, rows: rows) }) else { break }
            // The next stop has to exist already, or the button stops for good.
            let window = GridWindow(top: max(0, row - 1), focused: row, rows: rows, stride: rush.stride)
            #expect(window.ready.contains(next))
            rush.moved(from: row, to: next, at: time)
            row = next
            stops.append(row)
            time += 0.1
        }
        return (stops, rush)
    }

    @Test("a held button crosses 2,200 titles in about ten seconds, down and up")
    func crossesALargeLibrary() {
        let rows = (2200 + 6) / 7
        #expect(hold(seconds: 10, rows: rows).stops.last == rows - 1)
        #expect(hold(seconds: 10, rows: rows, from: rows - 1, down: false).stops.last == 0)
    }

    @Test("a hold starts row by row and only gets faster")
    func gathersSpeed() {
        let stops = hold(seconds: 6, rows: 1000).stops
        let steps = zip(stops.dropFirst(), stops).map(-)
        #expect(steps.prefix(10).allSatisfy { $0 == 1 })
        #expect(steps == steps.sorted())
        #expect(steps.last == 6)
    }

    @Test("letting go ends the long steps at once")
    func restsWhenLetGo() {
        var rush = hold(seconds: 6, rows: 1000).rush
        #expect(rush.isRunning && rush.isRushing)
        rush.moved(from: 300, to: 301, at: 60)
        #expect(rush.stride == 1 && !rush.isRunning)
    }

    @Test("single presses, turning round and moving sideways never skip a row")
    func pressesStaySingle() {
        var rush = GridRush()
        for press in 0..<40 { rush.moved(from: press, to: press + 1, at: Double(press) * 0.2) }
        #expect(rush.stride == 1 && !rush.isRunning)

        var turned = hold(seconds: 4, rows: 1000).rush
        turned.moved(from: 100, to: 99, at: 4.05)
        #expect(turned.stride == 1)

        var sideways = hold(seconds: 4, rows: 1000).rush
        sideways.moved(from: 100, to: 100, at: 4.05)
        #expect(sideways == GridRush())
    }

    @Test("one slow frame does not break off a fast run")
    func survivesASlowFrame() {
        var rush = hold(seconds: 4, rows: 1000).rush
        rush.moved(from: 100, to: 104, at: 4.1)
        #expect(rush.stride == 4)
    }

    @Test("the first and the last rows are always stops, whatever the step")
    func endsAreStops() {
        let rush = hold(seconds: 8, rows: 1000).rush
        #expect(rush.stride > 4)
        for row in [0, 318, 319] { #expect(rush.stops(at: row, from: 301, rows: 320)) }
        #expect(!rush.stops(at: 302, from: 301, rows: 320))
    }

    @Test("rows are ready either side of the screen, but only the screen is drawn")
    func window() {
        let middle = GridWindow(top: 100, focused: 104, rows: 320)
        #expect(middle.ready.contains(90) && middle.ready.contains(114))
        #expect(middle.drawn == 99..<104)
        #expect(middle.ready.count < 40)
        let start = GridWindow(top: 0, focused: nil, rows: 2)
        #expect(start.ready == 0..<2 && start.drawn == 0..<2)
        #expect(GridWindow(top: 0, focused: nil, rows: 0).ready.isEmpty)
        #expect(GridWindow(top: 400, focused: 400, rows: 320).ready.upperBound == 320)
    }

    @Test("the selection stands in for a poster the page has not caught up with")
    func onScreen() {
        #expect(GridWindow.isOnScreen(11, top: 10) && GridWindow.isOnScreen(9, top: 10))
        #expect(!GridWindow.isOnScreen(15, top: 10) && !GridWindow.isOnScreen(4, top: 10))
    }

    @Test("the strip knows the letter of a title that has not been read")
    func letterOfASlot() {
        let slots = ["#": 0, "A": 10, "B": 40, "C": 40, "D": 90]
        #expect(AlphabetIndex.letter(atSlot: 5, in: slots, descending: false) == "#")
        #expect(AlphabetIndex.letter(atSlot: 39, in: slots, descending: false) == "A")
        #expect(AlphabetIndex.letter(atSlot: 40, in: slots, descending: false) == "C")
        #expect(AlphabetIndex.letter(atSlot: 500, in: slots, descending: false) == "D")
        #expect(AlphabetIndex.letter(atSlot: 5, in: [:], descending: false) == nil)
    }

    @Test("a grid behind another page keeps only the rows it would show first")
    func behindAnotherPage() {
        let window = GridWindow(top: 40, focused: nil, rows: 320, isBehind: true)
        #expect(window.ready == window.drawn)
        #expect(window.ready.contains(40) && window.ready.contains(42))
    }
}
