import SwiftUI
import Testing
import UIKit
@testable import Sodalite

@Suite("Nexus loader", .serialized)
@MainActor
struct NexusLoaderTests {

    /// Alpha of the picture at a point given as a part of its side, from the top left.
    private func alpha(_ image: CGImage, _ x: Double, _ y: Double) throws -> UInt8 {
        let data = try #require(image.dataProvider?.data as Data?)
        let column = Int(Double(image.width) * x), row = Int(Double(image.height) * y)
        return data[row * image.bytesPerRow + column * 4 + 3]
    }

    @Test("the crystal is solid and its play button is a hole")
    func crystal() throws {
        let image = try #require(NexusLogo.image(.orange, parts: .crystal, pixels: 200))
        #expect(image.width == 200)
        let frame = NexusLogo.frame(of: .crystal)
        func at(_ x: Double, _ y: Double) throws -> UInt8 {
            try alpha(image, (x - frame.minX) / frame.width, (y - frame.minY) / frame.height)
        }
        #expect(try at(640, 120) == 255)
        #expect(try at(640, 480) == 255)
        #expect(try at(630, 286) == 0)
        #expect(try at(420, 100) == 0)
    }

    @Test("the logo is centred by its shape")
    func centred() throws {
        for parts in [NexusLogo.Parts.all, .crystal] {
            let image = try #require(NexusLogo.image(.glass, parts: parts, pixels: 240))
            let data = try #require(image.dataProvider?.data as Data?)
            var left = 240, right = 0, top = 240, bottom = 0
            for y in 0..<240 {
                for x in 0..<240 where data[y * image.bytesPerRow + x * 4 + 3] > 127 {
                    left = min(left, x); right = max(right, x); top = min(top, y); bottom = max(bottom, y)
                }
            }
            #expect(abs(left - (239 - right)) <= 2)
            #expect(abs(top - (239 - bottom)) <= 2)
        }
    }

    @Test("small sizes show the crystal alone, and only large ones glow")
    func sizes() {
        let every: [NexusLoader.Style] = [.splash, .page, .player, .section, .inline, .button()]
        for style in every {
            let metrics = style.metrics
            #expect(metrics.isCrystalOnly == (metrics.side < 50))
            #expect(metrics.hasGlow == (metrics.side >= 100))
        }
        #expect(NexusLoader.Style.inline.metrics.isCrystalOnly)
        #expect(NexusLoader.Style.section.metrics.isCrystalOnly == false)
        #expect(NexusLoader.Style.page.metrics.delay == 0.3)
    }

    /// `.inline` and `.button` take the place of a system spinner in rows and buttons.
    @Test("the small loader is as big as the spinner it replaces")
    func spinnerSize() {
        let spinner = UIHostingController(rootView: ProgressView()).sizeThatFits(in: CGSize(width: 500, height: 500))
        #expect(spinner == CGSize(width: NexusLoader.Style.spinnerSide, height: NexusLoader.Style.spinnerSide))
    }

    @Test("it animates on screen, and only there")
    func stopsOffScreen() throws {
        let view = NexusLoaderView(metrics: NexusLoader.Style.page.metrics)
        view.frame = CGRect(x: 0, y: 0, width: 240, height: 240)
        view.layoutIfNeeded()
        #expect(running(view.layer) == 0)

        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 400))
        window.addSubview(view)
        view.layoutIfNeeded()
        #expect(running(view.layer) > 0)

        view.isActive = false
        #expect(running(view.layer) == 0)
        view.isActive = true
        #expect(running(view.layer) > 0)

        view.removeFromSuperview()
        #expect(running(view.layer) == 0)
    }

    @Test("a loader that follows another carries on, and one on its own waits")
    func handover() async throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 400))
        // Its own, because the app that hosts the tests shows a loader too.
        let handover = NexusLoaderView.Handover()
        func show(_ style: NexusLoader.Style) -> NexusLoaderView {
            let view = NexusLoaderView(metrics: style.metrics, handover: handover)
            view.frame = CGRect(x: 0, y: 0, width: style.metrics.side, height: style.metrics.side)
            window.addSubview(view)
            view.layoutIfNeeded()
            return view
        }
        // One that goes with its window, without being taken out first, must not count as still up.
        autoreleasepool {
            let gone = UIWindow(frame: window.frame)
            let view = NexusLoaderView(metrics: NexusLoader.Style.page.metrics, handover: handover)
            view.frame = gone.bounds
            gone.addSubview(view)
            view.layoutIfNeeded()
            #expect(view.start != nil)
        }
        try await Task.sleep(for: .seconds(0.6))
        let first = show(.page)
        let start = try #require(first.start)
        #expect(start > CACurrentMediaTime())
        try await Task.sleep(for: .seconds(0.4))
        // Up at the same time, then right after it left.
        let second = show(.player)
        #expect(second.start == start)
        first.removeFromSuperview()
        second.removeFromSuperview()
        #expect(show(.page).start == start)
        #expect(try #require(show(.inline).start) > CACurrentMediaTime())
        for view in window.subviews { view.removeFromSuperview() }
        try await Task.sleep(for: .seconds(0.6))
        let later = show(.page)
        #expect(try #require(later.start) > CACurrentMediaTime())
        later.removeFromSuperview()
    }

    private func running(_ layer: CALayer) -> Int {
        (layer.animationKeys()?.count ?? 0)
            + (layer.mask.map(running) ?? 0)
            + (layer.sublayers ?? []).reduce(0) { $0 + running($1) }
    }
}
