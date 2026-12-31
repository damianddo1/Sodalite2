import SwiftUI

/// The one rule for lists that go around: a new press past an end comes out at the other end, a held
/// button stops there. Swipes stop at the ends too, because they are one long movement like a hold.
nonisolated enum MenuLoop {
    /// Where one step from `index` leads.
    static func next(_ index: Int, by step: Int, count: Int, isNewPress: Bool) -> Int {
        guard count > 0 else { return 0 }
        let next = index + step
        if (0..<count).contains(next) { return next }
        guard isNewPress, (0..<count).contains(index) else { return min(max(next, 0), count - 1) }
        return next < 0 ? count - 1 : 0
    }

    /// For lists the focus engine walks. It does every step but the one past the end, and says nothing
    /// about a press that led nowhere. `sinceMove` is how long ago the focus last moved: a press that has
    /// just brought it to the end is not one that went past it.
    static func target(of index: Int, by step: Int, count: Int, sinceMove: TimeInterval) -> Int? {
        guard count > 1, sinceMove >= sameMove, !(0..<count).contains(index + step) else { return nil }
        return next(index, by: step, count: count, isNewPress: true)
    }

    /// The engine moves within a few milliseconds of the press, and nobody presses twice in this time.
    static let sameMove: TimeInterval = 0.05
}

#if os(tvOS)
/// Tells the lists on screen about every button that goes down, once, however long it is held. The focus
/// engine repeats a held direction but never says that it does.
@MainActor
final class RemotePresses {
    static let shared = RemotePresses()

    struct Listener {
        /// True when the press was this list's, so nobody behind it is asked.
        var down: (UIPress.PressType) -> Bool
        var up: () -> Void = {}
    }

    private var listeners: [(id: UUID, listener: Listener)] = []
    private weak var window: UIWindow?
    private var lastMove = Date.distantPast
    private var moves: (any NSObjectProtocol)?

    var sinceMove: TimeInterval { Date.now.timeIntervalSince(lastMove) }

    /// Runs `jump` once the focus engine has had this press and led it nowhere. Moved any sooner, the
    /// focus would be taken one step on from where the jump put it.
    func afterEngine(_ jump: @escaping () -> Void) {
        let before = lastMove
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [self] in if lastMove == before { jump() } }
    }

    /// The one added last is asked first: it is the list on top.
    func add(_ id: UUID, _ listener: Listener) {
        attach()
        if let known = listeners.firstIndex(where: { $0.id == id }) {
            listeners[known].listener = listener
        } else {
            listeners.append((id, listener))
        }
    }

    func remove(_ id: UUID) { listeners.removeAll { $0.id == id } }

    private func attach() {
        guard window == nil, let found = UIApplication.shared.connectedScenes
            .compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return }
        window = found
        found.addGestureRecognizer(PressDownGestureRecognizer { [weak self] type in
            guard let self else { return }
            for entry in listeners.reversed() where entry.listener.down(type) { break }
        } onUp: { [weak self] in
            self?.listeners.forEach { $0.listener.up() }
        })
        guard moves == nil else { return }
        moves = NotificationCenter.default.addObserver(
            forName: UIFocusSystem.didUpdateNotification, object: nil, queue: nil
        ) { [weak self] _ in MainActor.assumeIsolated { self?.lastMove = .now } }
    }
}

private struct LoopsFocus<ID: Hashable>: ViewModifier {
    let ids: [ID]
    @FocusState.Binding var focus: ID?
    let axis: Axis
    let onlyForward: Bool
    @State private var key = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear(perform: listen)
            .onChange(of: ids) { listen() }
            .onDisappear { RemotePresses.shared.remove(key) }
    }

    private func listen() {
        RemotePresses.shared.add(key, .init(down: { type in
            guard let step = type.step(along: axis), step > 0 || !onlyForward, let focus, let index = ids.firstIndex(of: focus) else { return false }
            if let next = MenuLoop.target(
                of: index, by: step, count: ids.count, sinceMove: RemotePresses.shared.sinceMove
            ) { RemotePresses.shared.afterEngine { self.focus = ids[next] } }
            return true
        }))
    }
}

extension UIPress.PressType {
    /// -1 or 1 for an arrow of this axis.
    func step(along axis: Axis) -> Int? {
        switch (self, axis) {
        case (.upArrow, .vertical), (.leftArrow, .horizontal): -1
        case (.downArrow, .vertical), (.rightArrow, .horizontal): 1
        default: nil
        }
    }
}
#endif

extension View {
    /// Lets a short list go around (see `MenuLoop`). `ids` are its rows from first to last. The rows must all
    /// exist, so not in a lazy stack (see `ChoiceStack`). `onlyForward` is for a list with something above it.
    @ViewBuilder
    func loopsFocus<ID: Hashable>(
        _ ids: [ID], _ focus: FocusState<ID?>.Binding, axis: Axis = .vertical, onlyForward: Bool = false
    ) -> some View {
        #if os(tvOS)
        modifier(LoopsFocus(ids: ids.count > ChoiceStack<EmptyView>.limit ? [] : ids, focus: focus, axis: axis, onlyForward: onlyForward))
        #else
        self
        #endif
    }
}

/// The rows of a choice list. A short one builds them all, so that it can go around. A server's hundreds
/// of studios stay lazy, and end where they end.
struct ChoiceStack<Rows: View>: View {
    static var limit: Int { 40 }

    let count: Int
    let spacing: CGFloat
    @ViewBuilder let rows: Rows

    var body: some View {
        if count <= Self.limit { VStack(spacing: spacing) { rows } } else { LazyVStack(spacing: spacing) { rows } }
    }
}
