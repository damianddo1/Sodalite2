#if os(tvOS)
import SwiftUI

/// Moves a `FocusScroll` from its page.
@MainActor final class FocusScroller {
    fileprivate weak var page: FocusPage?

    func scroll(to y: CGFloat, animated: Bool = false) {
        guard let page else { return }
        let y = min(max(0, y), max(0, page.contentSize.height - page.bounds.height))
        guard animated else { page.contentOffset.y = y; return }
        UIView.animate(
            withDuration: MenuReturn.scroll, delay: 0,
            options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]
        ) { page.contentOffset.y = y }
    }
}

/// A scroll view for a page drawn by SwiftUI whose movement is the focus's alone. See `FocusPage`.
struct FocusScroll<Content: View>: View {
    let scroller: FocusScroller
    var isRoot = false
    @ViewBuilder let content: () -> Content

    @Environment(\.shellPage) private var page
    @Environment(\.shellBarScroll) private var shellBarScroll
    @State private var reported: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            Host(scroller: scroller, insets: proxy.safeAreaInsets, scrolled: { offset in
                // Clamped, so nothing is reported once the page is clearly under the bar.
                let shown = min(max(offset, 0), TopBarMetrics.travel)
                if isRoot, shown != reported { reported = shown; shellBarScroll?.report(shown) }
            }, content: content())
            .ignoresSafeArea()
        }
        .onChange(of: page?.toTopRequests) {
            if isRoot { scroller.scroll(to: 0, animated: true) }
        }
    }

    private struct Host: UIViewControllerRepresentable {
        let scroller: FocusScroller
        let insets: EdgeInsets
        let scrolled: (CGFloat) -> Void
        let content: Content

        func makeUIViewController(context: Context) -> FocusScrollController { FocusScrollController() }

        func updateUIViewController(_ controller: FocusScrollController, context: Context) {
            scroller.page = controller.page
            controller.scrolled = scrolled
            controller.show(AnyView(content.padding(insets).environment(\.self, context.environment)))
        }
    }
}

final class FocusScrollController: UIViewController {
    let page = FocusPage()
    var scrolled: (CGFloat) -> Void = { _ in }
    private let host = UIHostingController(rootView: AnyView(EmptyView()))

    override func loadView() { view = page }

    override func viewDidLoad() {
        super.viewDidLoad()
        page.clipsToBounds = false
        page.scrolled = { [weak self] in
            guard let self else { return }
            scrolled(page.contentOffset.y)
        }
        host.safeAreaRegions = []
        host.sizingOptions = .intrinsicContentSize
        host.view.backgroundColor = .clear
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        page.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: page.topAnchor),
            host.view.leadingAnchor.constraint(equalTo: page.leadingAnchor),
            host.view.widthAnchor.constraint(equalTo: page.widthAnchor)
        ])
        host.didMove(toParent: self)
    }

    func show(_ content: AnyView) {
        loadViewIfNeeded()
        host.rootView = content
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        page.contentSize = CGSize(width: page.bounds.width, height: host.view.frame.maxY)
        let end = max(0, page.contentSize.height - page.bounds.height)
        if page.contentOffset.y > end { page.contentOffset.y = end }
    }
}
#endif
