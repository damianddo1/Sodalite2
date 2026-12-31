#if os(tvOS)
import SwiftUI

/// The change from one page of the bar to the next. The new page stands there whole at once, and a flat
/// still of the old one dissolves over it. Fading one page out before the other came in showed the
/// near-black ground in between, a flash of black with every tab, and fading both at once is two whole
/// screens for the graphics chip to put together. The still is one flat picture, and it is the system
/// that fades it, so it runs on evenly while the new page is still being built.
@MainActor
final class PageDissolve {
    static let duration = 0.22

    /// Where the bar's glass lies in the window. Left out of the still, or the bar would stand there twice.
    var bar: CGRect = .null
    fileprivate weak var stage: UIView?
    private var stills: [UIView] = []
    private var isHolding = false

    /// Sets the still over the old page. Does nothing where one already stands and waits.
    func hold() {
        guard !isHolding else { return }
        guard let stage, let window = stage.window else { return }
        let old = stills
        stills = Self.pieces(of: window.bounds, around: bar).compactMap { piece in
            guard let still = window.resizableSnapshotView(from: piece, afterScreenUpdates: false, withCapInsets: .zero)
            else { return nil }
            still.frame = stage.convert(piece, from: window)
            if piece.intersects(bar) { still.layer.mask = Self.hole(bar, in: piece) }
            stage.addSubview(still)
            return still
        }
        // A still that was not done is in the new one as it stood.
        old.forEach { $0.removeFromSuperview() }
        isHolding = true
    }

    /// The new page is on: the still goes.
    func release() {
        guard isHolding else { return }
        isHolding = false
        let stills = stills
        // From the main queue's next turn on, which comes once the new page has been put together.
        DispatchQueue.main.async {
            UIView.animate(withDuration: Self.duration, delay: 0, options: [.curveEaseInOut, .allowUserInteraction]) {
                stills.forEach { $0.alpha = 0 }
            } completion: { [weak self] _ in
                stills.forEach { $0.removeFromSuperview() }
                self?.stills.removeAll { stills.contains($0) }
            }
        }
    }

    /// The screen in two: the strip the bar lies in, and everything below. Only the strip needs a hole, and
    /// a hole in the whole screen would be a second screen for the graphics chip.
    nonisolated static func pieces(of screen: CGRect, around bar: CGRect) -> [CGRect] {
        let hole = bar.intersection(screen)
        guard !hole.isNull, !hole.isEmpty else { return [screen] }
        let (strip, rest) = screen.divided(atDistance: (hole.maxY - screen.minY).rounded(.up), from: .minYEdge)
        return [strip, rest]
    }

    /// Everything of the strip but the capsule.
    private static func hole(_ bar: CGRect, in piece: CGRect) -> CALayer {
        let path = UIBezierPath(rect: CGRect(origin: .zero, size: piece.size))
        let capsule = bar.offsetBy(dx: -piece.minX, dy: -piece.minY)
        path.append(UIBezierPath(roundedRect: capsule, cornerRadius: capsule.height / 2))
        let layer = CAShapeLayer()
        layer.path = path.cgPath
        layer.fillRule = .evenOdd
        return layer
    }
}

/// Where the stills stand: over the pages and under the bar.
struct PageDissolveStage: UIViewRepresentable {
    let dissolve: PageDissolve

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        dissolve.stage = view
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { dissolve.stage = view }
}
#endif
