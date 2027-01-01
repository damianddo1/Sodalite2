import Foundation
import Testing
import UIKit
@testable import Sodalite

#if os(tvOS)
/// Sodalite#167: a thumb resting on the clickpad raises the transport the way Up does from hidden,
/// and only where that cannot change what the next click or swipe means.
@Suite("Siri Remote resting touch")
struct SiriRemoteRestingTouchTests {
    @Test("a rest on hidden controls reveals the transport")
    func hiddenReveals() {
        #expect(SiriRemoteRestingTouch.revealsTransport(
            showControls: false, overlayCapturesInput: false, nextEpisodePromptVisible: false))
    }

    @Test("a rest on visible controls does nothing")
    func visibleIsInert() {
        #expect(!SiriRemoteRestingTouch.revealsTransport(
            showControls: true, overlayCapturesInput: false, nextEpisodePromptVisible: false))
    }

    /// The prompt owns Select only while the transport is hidden, so a reveal under a resting thumb
    /// would turn the click that plays the next episode into a pause.
    @Test("the next-episode prompt keeps the click")
    func nextEpisodeKeepsClick() {
        #expect(!SiriRemoteRestingTouch.revealsTransport(
            showControls: false, overlayCapturesInput: false, nextEpisodePromptVisible: true))
    }

    @Test("an overlay that owns the remote keeps it")
    func overlayKeepsRemote() {
        #expect(!SiriRemoteRestingTouch.revealsTransport(
            showControls: false, overlayCapturesInput: true, nextEpisodePromptVisible: false))
    }

    /// A click has to land inside the dwell and a swipe has to leave it by moving, or the rest changes
    /// what they mean. Pinned so a retune is a deliberate edit.
    @Test("dwell and slop sit where the constants say")
    func thresholds() {
        #expect(SiriRemoteRestingTouch.dwell == 0.35)
        #expect(SiriRemoteRestingTouch.slop == 40)
    }

    @Test("a light tap counts, but not the echo of a click")
    func tap() {
        #expect(SiriRemoteRestingTouch.isTap(sinceLastPress: .infinity))
        #expect(SiriRemoteRestingTouch.isTap(sinceLastPress: 1))
        #expect(!SiriRemoteRestingTouch.isTap(sinceLastPress: 0.2))
    }

    @MainActor
    private final class Counter { var taps = 0, rests = 0 }

    @Test("a touch taps when it lifts at once, and not after a swipe, a rest or a press")
    @MainActor func recognizer() async throws {
        func run(_ body: (RestingTouchGestureRecognizer) async throws -> Void) async throws -> (Int, Int) {
            let counter = Counter(), view = UIView()
            let rest = RestingTouchGestureRecognizer(onRest: { counter.rests += 1 }, onTap: { counter.taps += 1 })
            view.addGestureRecognizer(rest)
            try await body(rest)
            return (counter.taps, counter.rests)
        }
        final class Touch: UITouch {
            var point = CGPoint.zero
            override func location(in view: UIView?) -> CGPoint { point }
        }
        let event = UIEvent(), presses = UIPressesEvent()
        let tapped = try await run { rest in
            let touch = Touch()
            rest.touchesBegan([touch], with: event); rest.touchesEnded([touch], with: event)
        }
        #expect(tapped == (1, 0))
        let swiped = try await run { rest in
            let touch = Touch()
            rest.touchesBegan([touch], with: event)
            touch.point.x = SiriRemoteRestingTouch.slop + 1
            rest.touchesMoved([touch], with: event); rest.touchesEnded([touch], with: event)
        }
        #expect(swiped == (0, 0))
        let clicked = try await run { rest in
            let touch = Touch()
            rest.touchesBegan([touch], with: event); rest.pressesBegan([], with: presses)
            rest.touchesEnded([touch], with: event)
        }
        #expect(clicked == (0, 0))
        let rested = try await run { rest in
            let touch = Touch()
            rest.touchesBegan([touch], with: event)
            try await Task.sleep(for: .seconds(SiriRemoteRestingTouch.dwell + 0.2))
            rest.touchesEnded([touch], with: event)
        }
        #expect(rested == (0, 1))
    }
}
#endif
