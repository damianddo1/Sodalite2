import Foundation

/// What was answered in Help Me Pick. A step that was skipped stays nil or empty and is not sent.
nonisolated struct PickAnswers: Equatable, Hashable, Sendable {
    enum Kind: String, CaseIterable, Sendable {
        case movie, series, any
    }

    enum Length: String, CaseIterable, Sendable {
        case short, medium, long
    }

    enum Era: String, CaseIterable, Sendable {
        case old
        case eightiesNineties = "80s90s"
        case twoThousands = "2000s"
        case recent
    }

    static let mostMoods = 2

    var kind: Kind?
    /// Row ids of Discover's mood tiles, in the order they were picked.
    private(set) var moods: [String] = []
    var length: Length?
    var era: Era?

    /// Picks a mood or takes it back. A third one is not taken.
    mutating func toggle(mood: String) {
        if let index = moods.firstIndex(of: mood) {
            moods.remove(at: index)
        } else if moods.count < Self.mostMoods {
            moods.append(mood)
        }
    }

    mutating func clearMoods() { moods = [] }

    func queryItems(page: Int) -> [URLQueryItem] {
        [
            URLQueryItem(name: "type", value: kind?.rawValue),
            URLQueryItem(name: "moods", value: moods.isEmpty ? nil : moods.joined(separator: ",")),
            URLQueryItem(name: "length", value: length?.rawValue),
            URLQueryItem(name: "era", value: era?.rawValue),
            URLQueryItem(name: "page", value: String(page)),
        ].filter { $0.value != nil }
    }
}
