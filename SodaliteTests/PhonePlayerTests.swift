import CoreGraphics
import Testing
@testable import Sodalite

@Suite("iPhone player: the bar")
struct PhoneBarDragTests {
    private func drag(from origin: Double = 1200, duration: Double = 6000, width: CGFloat = 800, x: CGFloat = 700) -> PhoneBarDrag {
        PhoneBarDrag(origin: origin, duration: duration, width: width, x: x, time: 0)
    }

    @Test("touching the bar anywhere never moves the film", arguments: [0, 100, 400, 799])
    func touching(x: Double) {
        var drag = drag(x: CGFloat(x))
        #expect(drag.target == 1200)
        drag.move(to: CGFloat(x) + 0.5, at: 0.016)
        #expect(drag.target == 1200 && drag.isAtOrigin)
    }

    @Test("only the movement counts, not where it happens")
    func relative() {
        var left = drag(x: 10), right = drag(x: 600)
        for step in 1...20 {
            left.move(to: 10 + CGFloat(step) * 4, at: Double(step) * 0.016)
            right.move(to: 600 + CGFloat(step) * 4, at: Double(step) * 0.016)
        }
        #expect(abs(left.target - right.target) < 0.001 && left.target > 1200)
    }

    @Test("a slow finger goes thumbnail by thumbnail, always whole steps from where the film is")
    func slow() {
        var drag = drag(from: 1203.4)
        var seen: [Double] = [], time = 0.0, x: CGFloat = 700
        for _ in 0..<120 {
            time += 0.016
            x += 0.4
            drag.move(to: x, at: time)
            if seen.last != drag.target { seen.append(drag.target) }
        }
        #expect(seen.count > 3)
        #expect(zip(seen, seen.dropFirst()).allSatisfy { abs($1 - $0 - 10) < 0.001 })
    }

    @Test("a quick swipe over sixty percent of the bar crosses the film")
    func quick() {
        var drag = drag(from: 0, x: 0)
        for step in 1...12 { drag.move(to: CGFloat(step) * 40, at: Double(step) * 0.008) }
        #expect(drag.target > 5900)
        #expect(PhoneBarDrag.gain(speed: 50) == PhoneTouchNumbers.barMaxGain)
        #expect(PhoneBarDrag.gain(speed: 0) == PhoneTouchNumbers.barSlowGain)
    }

    @Test("the start catches, and the ends hold")
    func ends() {
        var near = drag(from: 200, duration: 600)
        near.move(to: 712, at: 0.2)
        #expect(near.moved > 0 && near.isAtOrigin && near.target == 200)
        var film = drag(from: 1200)
        for step in 1...40 { film.move(to: 700 - CGFloat(step) * 40, at: Double(step) * 0.008) }
        #expect(film.target == 0)
        // Against the end nothing piles up: turning round moves at once.
        film.move(to: film.target == 0 ? -900 + 60 : 0, at: 0.4)
        #expect(film.target > 0)
        var late = drag(from: 5990)
        for step in 1...40 { late.move(to: 700 + CGFloat(step) * 40, at: Double(step) * 0.008) }
        #expect(late.target <= 5999)
    }
}

@Suite("iPhone player: fingers")
struct PhoneTouchReaderTests {
    private let middle = CGPoint(x: 478, y: 220), left = CGPoint(x: 150, y: 300), right = CGPoint(x: 800, y: 300)
    private let between = CGPoint(x: 478, y: 60)

    private func reader() -> PhoneTouchReader {
        var reader = PhoneTouchReader()
        reader.bounds = CGRect(x: 0, y: 0, width: 956, height: 440)
        reader.picture = CGRect(x: 87, y: 0, width: 782, height: 440)
        return reader
    }

    private func tap(_ reader: inout PhoneTouchReader, _ point: CGPoint, at time: Double, id: Int = 1) -> [PhoneTouchReader.Action] {
        reader.began(id, at: point, ground: .picture, time: time) + reader.ended(id, time: time + 0.06)
    }

    @Test("a tap between sides and middle answers at once, one at a side waits")
    func singleTap() {
        var reader = reader()
        #expect(tap(&reader, between, at: 1) == [.toggleControls])
        #expect(tap(&reader, left, at: 2) == [])
        #expect(reader.tick(at: 2.2, mayHold: true) == [])
        #expect(reader.tick(at: 2.33, mayHold: true) == [.toggleControls])
        #expect(reader.deadline == nil)
    }

    @Test("the middle never waits")
    func middleTap() {
        var reader = reader()
        #expect(tap(&reader, middle, at: 1) == [.middle])
        #expect(tap(&reader, CGPoint(x: 520, y: 240), at: 1.1) == [.middle])
    }

    @Test("a double tap skips, further single taps add, and the controls stay out of it")
    func skips() {
        var reader = reader()
        #expect(tap(&reader, right, at: 1) == [])
        #expect(tap(&reader, right, at: 1.2) == [.skip(1)])
        #expect(tap(&reader, right, at: 1.8) == [.skip(1)])
        #expect(tap(&reader, right, at: 2.4) == [.skip(1)])
        #expect(reader.deadline == nil)
        #expect(tap(&reader, right, at: 3.6) == [])
        #expect(reader.tick(at: 4, mayHold: true) == [.toggleControls])
        // The other side starts over.
        #expect(tap(&reader, left, at: 5) == [])
        #expect(tap(&reader, right, at: 5.2) == [])
    }

    @Test("two fingers play or pause and do nothing else", arguments: [PhoneTouchReader.Ground.picture, .bar, .control])
    func twoFingers(ground: PhoneTouchReader.Ground) {
        var reader = reader()
        #expect(reader.began(1, at: middle, ground: ground, time: 1) == [])
        #expect(reader.began(2, at: right, ground: .picture, time: 1.05) == [])
        #expect(reader.isMuted(at: 1.06))
        #expect(reader.ended(1, time: 1.12) == [])
        #expect(reader.isMuted(at: 1.13))
        #expect(reader.ended(2, time: 1.14) == [.twoFingerTap])
        #expect(reader.isMuted(at: 1.5) && !reader.isMuted(at: 1.6))
        #expect(reader.deadline == nil)
        // A stray tap right after shows nothing.
        #expect(tap(&reader, between, at: 1.3) == [])
    }

    @Test("two fingers call off a tap that was still waiting")
    func twoFingersAfterTap() {
        var reader = reader()
        #expect(tap(&reader, left, at: 1) == [])
        _ = reader.began(1, at: left, ground: .picture, time: 1.15)
        _ = reader.began(2, at: right, ground: .picture, time: 1.2)
        #expect(reader.tick(at: 1.4, mayHold: true) == [])
        #expect(reader.ended(1, time: 1.42) == [])
        #expect(reader.ended(2, time: 1.43) == [.twoFingerTap])
    }

    @Test("too late, too long or too far is no two-finger tap")
    func notTwoFingers() {
        var late = reader()
        _ = late.began(1, at: middle, ground: .picture, time: 1)
        _ = late.began(2, at: right, ground: .picture, time: 1.3)
        #expect(late.ended(1, time: 1.4) + late.ended(2, time: 1.4) == [])
        var long = reader()
        _ = long.began(1, at: middle, ground: .picture, time: 1)
        _ = long.began(2, at: right, ground: .picture, time: 1.1)
        #expect(long.ended(1, time: 1.6) + long.ended(2, time: 1.6) == [])
        var far = reader()
        _ = far.began(1, at: middle, ground: .picture, time: 1)
        _ = far.began(2, at: right, ground: .picture, time: 1.1)
        _ = far.moved(2, to: CGPoint(x: 800, y: 320), time: 1.15)
        #expect(far.ended(1, time: 1.2) + far.ended(2, time: 1.2) == [])
    }

    @Test("holding speeds up until the finger lifts, and that is not a tap")
    func hold() {
        var reader = reader()
        _ = reader.began(1, at: right, ground: .picture, time: 1)
        #expect(reader.tick(at: 1.43, mayHold: true) == [.holdBegan])
        #expect(reader.ended(1, time: 3) == [.holdEnded])
        #expect(tap(&reader, between, at: 3.1) == [])
        _ = reader.began(1, at: right, ground: .picture, time: 5)
        #expect(reader.tick(at: 5.43, mayHold: false) == [])
        _ = reader.began(2, at: right, ground: .control, time: 9)
        #expect(reader.deadline == nil)
    }

    @Test("a second finger ends a hold and lets go of the bar")
    func interrupted() {
        var held = reader()
        _ = held.began(1, at: right, ground: .picture, time: 1)
        _ = held.tick(at: 1.43, mayHold: true)
        #expect(held.began(2, at: left, ground: .picture, time: 2) == [.holdEnded])
        var bar = reader()
        _ = bar.began(1, at: CGPoint(x: 400, y: 380), ground: .bar, time: 1)
        #expect(bar.moved(1, to: CGPoint(x: 403, y: 380), time: 1.02) == [])
        #expect(bar.moved(1, to: CGPoint(x: 406, y: 380), time: 1.04) == [.barBegan(x: 406)])
        #expect(bar.moved(1, to: CGPoint(x: 420, y: 380), time: 1.06) == [.barMoved(x: 420)])
        #expect(bar.began(2, at: left, ground: .picture, time: 1.1) == [.barCancelled])
        #expect(bar.ended(1, time: 1.2) + bar.ended(2, time: 1.2) == [])
    }

    @Test("a touch on the bar alone does nothing at all")
    func barTouch() {
        var reader = reader()
        #expect(reader.began(1, at: CGPoint(x: 700, y: 380), ground: .bar, time: 1) == [])
        #expect(reader.deadline == nil)
        #expect(reader.ended(1, time: 1.1) == [])
        #expect(reader.deadline == nil)
    }

    @Test("spreading fills and pinching fits, once")
    func pinch() {
        var reader = reader()
        _ = reader.began(1, at: CGPoint(x: 400, y: 200), ground: .picture, time: 1)
        _ = reader.began(2, at: CGPoint(x: 500, y: 200), ground: .picture, time: 1.02)
        #expect(reader.moved(2, to: CGPoint(x: 530, y: 200), time: 1.1) == [])
        #expect(reader.moved(2, to: CGPoint(x: 545, y: 200), time: 1.2) == [.fill])
        #expect(reader.moved(2, to: CGPoint(x: 700, y: 200), time: 1.3) == [])
        #expect(reader.ended(1, time: 1.35) + reader.ended(2, time: 1.36) == [])
    }

    @Test("a vertical swipe counts at the edges only")
    func levels() {
        var reader = reader()
        _ = reader.began(1, at: CGPoint(x: 60, y: 300), ground: .picture, time: 1)
        #expect(reader.moved(1, to: CGPoint(x: 62, y: 280), time: 1.05) == [.levelBegan(isLeft: true), .levelMoved(-20)])
        #expect(reader.ended(1, time: 1.2) == [.levelEnded])
        _ = reader.began(2, at: middle, ground: .picture, time: 2)
        #expect(reader.moved(2, to: CGPoint(x: 478, y: 150), time: 2.05) == [])
        #expect(reader.ended(2, time: 2.1) == [])
    }
}

@Suite("iPhone player: places")
struct PhonePlayerLayoutTests {
    private let fold = FoldLayout(videoArea: CGRect(x: 0, y: 0, width: 669, height: 455),
                                  panelArea: CGRect(x: 0, y: 496, width: 669, height: 455))
    private var all: [PhonePlayerLayout] {
        [PhonePlayerLayout(size: CGSize(width: 956, height: 440), insets: .init(left: 62, bottom: 21, right: 62)),
         PhonePlayerLayout(size: CGSize(width: 440, height: 956), insets: .init(top: 62, bottom: 34)),
         PhonePlayerLayout(size: CGSize(width: 678, height: 466)), PhonePlayerLayout(size: CGSize(width: 466, height: 678)),
         PhonePlayerLayout(size: CGSize(width: 951, height: 669)), PhonePlayerLayout(size: CGSize(width: 669, height: 951)),
         PhonePlayerLayout(size: CGSize(width: 669, height: 951), fold: fold),
         PhonePlayerLayout(size: CGSize(width: 667, height: 375)), PhonePlayerLayout(size: CGSize(width: 375, height: 667), insets: .init(top: 20))]
    }

    @Test("the space decides, not the name of a phone")
    func modes() {
        #expect(all.map(\.mode) == [.wide, .tall, .shortWide, .short, .openWide, .openTall, .folded, .wide, .tall])
        #expect(all.filter(\.allowsFill).map(\.mode) == [.wide, .shortWide, .openWide, .folded, .wide])
    }

    @Test("everything stays on the screen, and the controls never cover a picture they stand under")
    func bounds() {
        for layout in all {
            let screen = CGRect(origin: .zero, size: layout.size)
            for rect in [layout.picture(fills: false), layout.controls, layout.menu(isTall: true), layout.menu(isTall: false),
                         layout.nextUpPicture, layout.nextUpText] {
                #expect(screen.contains(rect), "\(layout.mode) \(rect)")
                #expect(rect.height >= 140, "\(layout.mode) \(rect)")
            }
            #expect((layout.videoArea(fills: false) == nil) == layout.isWide)
            if !layout.isWide { #expect(layout.controls.minY > layout.picture(fills: false).maxY) }
        }
    }

    @Test("volume and brightness stand at the top and never on a button")
    func levelBar() {
        for layout in all {
            let bar = layout.levelBar, screen = CGRect(origin: .zero, size: layout.size)
            #expect(screen.contains(bar) && bar.maxY < layout.size.height / 3, "\(layout.mode) \(bar)")
            // Close, picture in picture and Fit or Fill on the left, AirPlay on the right.
            let count: CGFloat = layout.allowsFill ? 3 : 2
            let left = CGRect(x: layout.topLeading, y: layout.top, width: count * layout.topButton + (count - 1) * 11, height: layout.topButton)
            let right = CGRect(x: layout.size.width - layout.topTrailing - layout.topButton, y: layout.top,
                               width: layout.topButton, height: layout.topButton)
            #expect(!bar.intersects(left) && !bar.intersects(right), "\(layout.mode) \(bar)")
        }
    }

    @Test("half folded, the fold itself stays empty")
    func folded() {
        let layout = PhonePlayerLayout(size: CGSize(width: 669, height: 951), fold: fold)
        for rect in [layout.controls, layout.menu(isTall: true), layout.nextUpText] { #expect(rect.minY >= 496) }
        for rect in [layout.picture(fills: false), layout.picture(fills: true), layout.nextUpPicture] { #expect(rect.maxY <= 455) }
    }

    @Test("subtitles rise only as far as the controls need")
    func subtitles() {
        let layout = PhonePlayerLayout(size: CGSize(width: 956, height: 440))
        #expect(layout.subtitleArea(fills: false, controlsShown: false, fraction: nil).minY == 0)
        #expect(layout.subtitleArea(fills: false, controlsShown: true, fraction: nil).minY == -62)
        #expect(layout.subtitleArea(fills: false, controlsShown: true, fraction: 0.5).minY == 0)
        #expect(layout.subtitleArea(fills: false, controlsShown: false, fraction: nil, beside: 370).width == 586)
    }
}

@Suite("iPad player: places")
struct PadPlayerLayoutTests {
    private let screens = [CGSize(width: 744, height: 1133), CGSize(width: 834, height: 1194), CGSize(width: 1032, height: 1376)]
    private let windows = [CGSize(width: 795, height: 834), CGSize(width: 597, height: 834), CGSize(width: 398, height: 834),
                           CGSize(width: 375, height: 560), CGSize(width: 900, height: 500), CGSize(width: 1194, height: 795)]
    private var all: [PhonePlayerLayout] {
        (screens + screens.map { CGSize(width: $0.height, height: $0.width) } + windows).flatMap { size in
            [0, 72].map { PhonePlayerLayout(size: size, insets: .init(top: 24, bottom: 20), corner: $0, isPad: true) }
        }
    }

    @Test("large windows get the iPad's places, small ones a phone's, and a phone never gets the iPad's")
    func modes() {
        func mode(_ width: CGFloat, _ height: CGFloat, isPad: Bool) -> PhonePlayerLayout.Mode {
            PhonePlayerLayout(size: CGSize(width: width, height: height), isPad: isPad).mode
        }
        #expect(mode(834, 1194, isPad: true) == .padTall && mode(1194, 834, isPad: true) == .padWide)
        // Almost square: the controls go over the picture.
        #expect(mode(795, 834, isPad: true) == .padWide)
        #expect(mode(597, 834, isPad: true) == .short && mode(398, 834, isPad: true) == .tall && mode(900, 500, isPad: true) == .wide)
        #expect(mode(669, 951, isPad: false) == .openTall && mode(951, 669, isPad: false) == .openWide)
    }

    @Test("everything stays in the window, and the controls never cover a picture they stand under")
    func bounds() {
        for layout in all {
            let screen = CGRect(origin: .zero, size: layout.size)
            for rect in [layout.picture(fills: false), layout.controls, layout.menu(isTall: true), layout.menu(isTall: false),
                         layout.nextUpPicture, layout.nextUpText] {
                #expect(screen.contains(rect), "\(layout.size) \(rect)")
                #expect(rect.height >= 140, "\(layout.size) \(rect)")
            }
            if !layout.isWide { #expect(layout.controls.minY > layout.picture(fills: false).maxY) }
            #expect(!layout.nextUpPicture.intersects(layout.nextUpText), "\(layout.size)")
        }
    }

    @Test("the window's own buttons and the level bar are never covered")
    func top() {
        for layout in all {
            #expect(layout.topLeading > layout.corner)
            let count: CGFloat = layout.allowsFill ? 3 : 2
            let left = CGRect(x: layout.topLeading, y: layout.top, width: count * layout.topButton + (count - 1) * 11, height: layout.topButton)
            let right = CGRect(x: layout.size.width - layout.topTrailing - layout.topButton, y: layout.top,
                               width: layout.topButton, height: layout.topButton)
            #expect(!left.intersects(right) && !layout.levelBar.intersects(left) && !layout.levelBar.intersects(right), "\(layout.size)")
            #expect(layout.levelBar.width >= 120, "\(layout.size)")
        }
    }

    @Test("sideways a menu leaves more than half of the picture")
    func menu() {
        for layout in all where layout.mode == .padWide && layout.size.width > 1000 { #expect(layout.menu(isTall: true).minX > layout.size.width / 2) }
    }

    @Test("the strips for brightness and volume stay narrow")
    func edges() {
        var reader = PhoneTouchReader()
        reader.bounds = CGRect(x: 0, y: 0, width: 1194, height: 834)
        reader.widestEdge = PhoneTouchNumbers.levelEdgePad
        _ = reader.began(1, at: CGPoint(x: 150, y: 400), ground: .picture, time: 1)
        #expect(reader.moved(1, to: CGPoint(x: 150, y: 360), time: 1.05) == [])
        _ = reader.ended(1, time: 1.1)
        _ = reader.began(2, at: CGPoint(x: 60, y: 400), ground: .picture, time: 3)
        #expect(reader.moved(2, to: CGPoint(x: 60, y: 360), time: 3.05).first == .levelBegan(isLeft: true))
    }
}
