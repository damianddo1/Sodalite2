import CoreGraphics
import Foundation

/// Which moment each picture of the filmstrip shows. A fixed set of pictures is moved along and used
/// again at the other end, so a long hold never builds a view.
struct FilmstripSlots: Equatable {
    /// Pictures on each side of the selected one. The last is off the screen, so it is ready early.
    static let reach = 3
    static let count = 2 * reach + 1

    struct Slot: Equatable {
        /// 0 is the selected moment, negative ones are earlier.
        var offset: Int
        /// Nil past the beginning or the end.
        var seconds: Double?
    }

    private(set) var slots = (0..<count).map { Slot(offset: $0 - reach) }
    private(set) var center: Double = 0

    /// Puts the strip somewhere without moving it there.
    mutating func reset(to seconds: Double, back: Double, forward: Double, duration: Double) {
        slots = (0..<Self.count).map { Slot(offset: $0 - Self.reach) }
        center = seconds
        assign(back: back, forward: forward, duration: duration)
    }

    /// Moves on to `seconds`. Returns how far the pictures slide and which of them came around to the
    /// other end. A swipe can cross hundreds of moments at once; the strip still slides one or two.
    mutating func move(to seconds: Double, back: Double, forward: Double,
                       duration: Double) -> (shift: Int, wrapped: Set<Int>) {
        let delta = seconds - center
        let step = delta < 0 ? back : forward
        let shift = step > 0 ? max(-2, min(2, Int((delta / step).rounded()))) : 0
        center = seconds
        var wrapped: Set<Int> = []
        for index in slots.indices {
            slots[index].offset -= shift
            if slots[index].offset < -Self.reach { slots[index].offset += Self.count; wrapped.insert(index) }
            if slots[index].offset > Self.reach { slots[index].offset -= Self.count; wrapped.insert(index) }
        }
        assign(back: back, forward: forward, duration: duration)
        return (shift, wrapped)
    }

    /// The moments shown, the selected one first and then outward.
    var moments: [Double] {
        slots.sorted { abs($0.offset) < abs($1.offset) }.compactMap(\.seconds)
    }

    private mutating func assign(back: Double, forward: Double, duration: Double) {
        for index in slots.indices {
            let offset = slots[index].offset
            let seconds = center + Double(offset) * (offset < 0 ? back : forward)
            slots[index].seconds = offset == 0 || (seconds >= 0 && seconds <= duration - 1) ? seconds : nil
        }
    }
}

/// Where the pictures stand on a 1920 x 1080 screen.
struct FilmstripLayout: Equatable {
    static let sideScale: CGFloat = 0.74
    static let gap: CGFloat = 24
    static let bottom: CGFloat = 856
    private static let box = CGSize(width: 540, height: 304)

    /// The selected picture, in the film's own shape.
    let size: CGSize

    init(aspect: CGFloat = 16.0 / 9) {
        let aspect = aspect.isFinite && aspect > 0 ? aspect : 16.0 / 9
        size = aspect >= Self.box.width / Self.box.height
            ? CGSize(width: Self.box.width, height: (Self.box.width / aspect).rounded())
            : CGSize(width: (Self.box.height * aspect).rounded(), height: Self.box.height)
    }

    var centerY: CGFloat { Self.bottom - size.height / 2 }

    func x(offset: Int) -> CGFloat {
        guard offset != 0 else { return 960 }
        let side = size.width * Self.sideScale
        let first = size.width / 2 + Self.gap + side / 2
        return 960 + CGFloat(offset.signum()) * (first + CGFloat(abs(offset) - 1) * (side + Self.gap))
    }

    static func opacity(offset: Int) -> CGFloat {
        switch abs(offset) {
        case 0: 1
        case 1: 0.8
        default: 0.5
        }
    }
}

/// The filmstrip's pictures: cut or decoded off the main thread, the selected one first. Work for a
/// moment the strip has moved past is dropped.
@MainActor
final class FilmstripPictures {
    nonisolated static let limit = 24

    private let provider: ScrubPreviewProvider
    private var kept: [Int: CGImage] = [:]
    private var order: [Int] = []
    private var wanted: Set<Int> = []
    private var loading: Set<Int> = []
    private var sides: Task<Void, Never>?
    var didLoad: () -> Void = {}

    init(provider: ScrubPreviewProvider) { self.provider = provider }

    /// The same for every moment that shares a picture.
    func key(for seconds: Double) -> Int {
        provider.serverTiles?.pictureIndex(seconds: seconds) ?? Int(seconds.rounded())
    }

    func picture(for key: Int) -> CGImage? { kept[key] }

    /// False while a picture for `seconds` would have to come over the network first.
    func isClose(_ seconds: Double) -> Bool { provider.serverTiles?.isReady(seconds: seconds) ?? false }

    func want(_ moments: [Double]) {
        wanted = Set(moments.map(key))
        sides?.cancel()
        guard let tiles = provider.serverTiles else {
            // Decoded from the film itself: the provider does the selected one at its own pace, and the
            // sides follow once the selection rests.
            sides = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(300))
                for seconds in moments.dropFirst() {
                    guard let self, !Task.isCancelled else { return }
                    let key = self.key(for: seconds)
                    guard self.kept[key] == nil else { continue }
                    guard let image = await self.provider.resolveThumbnail(seconds: seconds) else { continue }
                    self.keep(image, as: key)
                }
            }
            return
        }
        for seconds in moments {
            let key = key(for: seconds)
            guard kept[key] == nil, loading.insert(key).inserted else { continue }
            Task { [weak self] in
                let image = await tiles.picture(seconds: seconds) { self?.wanted.contains(key) == true }
                self?.loading.remove(key)
                if let image { self?.keep(image, as: key) }
            }
        }
    }

    func keep(_ image: CGImage, as key: Int) {
        if kept.updateValue(image, forKey: key) != nil { order.removeAll { $0 == key } }
        order.append(key)
        if order.count > Self.limit { kept[order.removeFirst()] = nil }
        didLoad()
    }

    func clear() {
        sides?.cancel()
        wanted = []
        kept = [:]
        order = []
    }
}
