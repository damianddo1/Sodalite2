import CoreGraphics
import Foundation

/// Which moment each place of the filmstrip shows. The places are fixed and only their pictures change,
/// so the frame around the selected one never stands around a gap.
struct FilmstripSlots: Equatable {
    /// Pictures on each side of the selected one. The last is off the screen, so it is ready early.
    static let reach = 3
    static let count = 2 * reach + 1

    struct Slot: Equatable {
        /// 0 is the selected moment, negative ones are earlier.
        let offset: Int
        /// Nil past the beginning or the end.
        var seconds: Double?
    }

    private(set) var slots = (0..<count).map { Slot(offset: $0 - reach) }
    private(set) var center: Double = 0

    /// Every place takes the moment that belongs there now. The pictures stay where they are.
    mutating func show(_ seconds: Double, back: Double, forward: Double, duration: Double) {
        center = seconds
        for index in slots.indices {
            let offset = slots[index].offset
            let seconds = center + Double(offset) * (offset < 0 ? back : forward)
            slots[index].seconds = offset == 0 || (seconds >= 0 && seconds <= duration - 1) ? seconds : nil
        }
    }

    /// The moments shown, the selected one first and then outward.
    var moments: [Double] {
        slots.sorted { abs($0.offset) < abs($1.offset) }.compactMap(\.seconds)
    }
}

/// Where the strip stands and how large it is: on a 1920 x 1080 screen, unless the iPhone says otherwise.
struct FilmstripStyle: Equatable {
    /// The most room the selected picture gets.
    var box = CGSize(width: 540, height: 304)
    var gap: CGFloat = 24
    var centerX: CGFloat = 960
    var bottom: CGFloat = 856
    var corner: CGFloat = 16
    var ring: CGFloat = 5
    var glow: CGFloat = 26
    /// The smaller pictures beside it hang from the same line as the large one, instead of sharing its middle.
    var alignsTops = false
    /// How much of the film is darkened behind the strip.
    var dim: CGFloat = 0.84

    static let tv = FilmstripStyle()
}

struct FilmstripLayout: Equatable {
    static let sideScale: CGFloat = 0.74

    let style: FilmstripStyle
    /// The selected picture, in the film's own shape.
    let size: CGSize

    init(aspect: CGFloat = 16.0 / 9, style: FilmstripStyle = .tv) {
        self.style = style
        let box = style.box
        let aspect = aspect.isFinite && aspect > 0 ? aspect : 16.0 / 9
        size = aspect >= box.width / box.height
            ? CGSize(width: box.width, height: (box.width / aspect).rounded())
            : CGSize(width: (box.height * aspect).rounded(), height: box.height)
    }

    var centerY: CGFloat { style.bottom - size.height / 2 }

    func y(offset: Int) -> CGFloat {
        guard offset != 0, style.alignsTops else { return centerY }
        return centerY - size.height * (1 - Self.sideScale) / 2
    }

    func x(offset: Int) -> CGFloat {
        guard offset != 0 else { return style.centerX }
        let side = size.width * Self.sideScale
        let first = size.width / 2 + style.gap + side / 2
        return style.centerX + CGFloat(offset.signum()) * (first + CGFloat(abs(offset) - 1) * (side + style.gap))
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

    /// A better picture of a moment replaces a lesser one, never the other way round.
    enum Grade: Int, Comparable {
        case small, large, film
        static func < (a: Grade, b: Grade) -> Bool { a.rawValue < b.rawValue }
    }

    private let provider: ScrubPreviewProvider
    private var kept: [Int: (image: CGImage, grade: Grade, seconds: Double?)] = [:]
    private var order: [Int] = []
    private var wanted: Set<Int> = []
    private var loading: Set<Int> = []
    private var sides: Task<Void, Never>?
    private var enlarging: Task<Void, Never>?
    var didLoad: () -> Void = {}

    init(provider: ScrubPreviewProvider) { self.provider = provider }

    /// The same for every moment that shares a picture.
    func key(for seconds: Double) -> Int {
        provider.serverTiles?.pictureIndex(seconds: seconds) ?? Int(seconds.rounded())
    }

    func picture(for key: Int) -> CGImage? { kept[key]?.image }
    func grade(for key: Int) -> Grade? { kept[key]?.grade }
    /// Whether the film's own frame for just this moment is there. Several moments share a key.
    func hasFrame(at seconds: Double) -> Bool {
        guard let had = kept[key(for: seconds)], had.grade == .film, let at = had.seconds else { return false }
        return abs(at - seconds) < 0.5
    }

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
        if let large = provider.largeTiles { enlarge(moments, from: large) }
        for seconds in moments {
            let key = key(for: seconds)
            // Where the large sprite is open already, its picture is there just as soon.
            guard kept[key] == nil, provider.largeTiles?.isReady(seconds: seconds) != true,
                  loading.insert(key).inserted else { continue }
            Task { [weak self] in
                let image = await tiles.picture(seconds: seconds) { self?.wanted.contains(key) == true }
                self?.loading.remove(key)
                if let image { self?.keep(image, as: key) }
            }
        }
    }

    /// The large pictures, sprite by sprite, because only one large sprite is
    /// open at a time. A closed one waits for the thumb to pause: held, the strip would ask
    /// for a new sprite with every step.
    private func enlarge(_ moments: [Double], from large: TrickplayTileStore) {
        enlarging?.cancel()
        var sprites: [Int] = []
        for case let index? in moments.map(large.sheetIndex) where !sprites.contains(index) { sprites.append(index) }
        // An open one goes first: opening another closes it.
        if let open = moments.first(where: large.isReady).flatMap(large.sheetIndex) {
            sprites.removeAll { $0 == open }
            sprites.insert(open, at: 0)
        }
        let ordered = sprites.flatMap { sprite in moments.filter { large.sheetIndex(seconds: $0) == sprite } }
        enlarging = Task { [weak self] in
            for seconds in ordered {
                guard let self, !Task.isCancelled else { return }
                let key = self.key(for: seconds)
                guard (self.grade(for: key) ?? .small) < .large else { continue }
                if !large.isReady(seconds: seconds) {
                    try? await Task.sleep(for: .milliseconds(120))
                    guard !Task.isCancelled else { return }
                }
                guard let image = await large.picture(seconds: seconds, stillWanted: { !Task.isCancelled }) else { continue }
                self.keep(image, as: key, grade: .large)
            }
        }
    }

    func keep(_ image: CGImage, as key: Int, grade: Grade = .small, seconds: Double? = nil) {
        if let had = kept[key] {
            guard grade >= had.grade else { return }
            order.removeAll { $0 == key }
        }
        kept[key] = (image, grade, seconds)
        order.append(key)
        if order.count > Self.limit { kept[order.removeFirst()] = nil }
        didLoad()
    }

    func clear() {
        sides?.cancel()
        enlarging?.cancel()
        provider.largeTiles?.releaseSheets()
        wanted = []
        kept = [:]
        order = []
    }
}
