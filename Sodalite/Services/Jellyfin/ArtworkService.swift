import Foundation

/// The four pictures of a title that can be changed.
enum ArtworkKind: String, CaseIterable, Identifiable, Sendable {
    case poster, thumbnail, backdrop, logo

    var id: String { rawValue }
    var type: ImageType {
        switch self {
        case .poster: .primary
        case .thumbnail: .thumb
        case .backdrop: .backdrop
        case .logo: .logo
        }
    }
}

/// A picture the server's sources offer for a title.
nonisolated struct RemotePicture: Decodable, Hashable, Sendable {
    let url: String
    var thumbnailUrl: String?
    var language: String?
    var communityRating: Double?
    var voteCount: Int?
    var width: Int?
    var height: Int?

    enum CodingKeys: String, CodingKey {
        case url = "Url", thumbnailUrl = "ThumbnailUrl", language = "Language", communityRating = "CommunityRating"
        case voteCount = "VoteCount", width = "Width", height = "Height"
    }

    /// The viewer's language and pictures without text first, and in both parts the best rated.
    static func sorted(_ pictures: [RemotePicture], language: String?) -> [RemotePicture] {
        func isReadable(_ picture: RemotePicture) -> Bool {
            guard let its = picture.language?.lowercased(), !its.isEmpty, its != "xx" else { return true }
            return its.prefix(2) == (language ?? "en").lowercased().prefix(2)
        }
        var seen: Set<String> = []
        return pictures.enumerated().filter { seen.insert($0.element.url).inserted }.sorted { a, b in
            let left = isReadable(a.element), right = isReadable(b.element)
            if left != right { return left }
            let ratings = (a.element.communityRating ?? 0, b.element.communityRating ?? 0)
            if ratings.0 != ratings.1 { return ratings.0 > ratings.1 }
            let votes = (a.element.voteCount ?? 0, b.element.voteCount ?? 0)
            return votes.0 == votes.1 ? a.offset < b.offset : votes.0 > votes.1
        }.map(\.element)
    }

    /// A small copy for the page. The sources that name none of their own keep one at a known address.
    func preview(_ kind: ArtworkKind) -> URL? {
        if let thumbnailUrl, !thumbnailUrl.isEmpty { return URL(string: thumbnailUrl) }
        let size = kind == .poster ? "w342" : kind == .logo ? "w500" : "w780"
        return URL(string: url
            .replacingOccurrences(of: "image.tmdb.org/t/p/original/", with: "image.tmdb.org/t/p/\(size)/")
            .replacingOccurrences(of: "assets.fanart.tv/fanart/", with: "assets.fanart.tv/preview/"))
    }
}

nonisolated struct RemotePictures: Decodable, Sendable {
    let images: [RemotePicture]
    enum CodingKeys: String, CodingKey { case images = "Images" }
}

/// A picture as it lies on the server.
nonisolated struct StoredPicture: Equatable, Sendable {
    let data: Data
    let type: String
}

/// The tags a title's pictures have now.
struct ArtworkTags: Equatable {
    var single: [ArtworkKind: String] = [:]
    var backdrops: [String] = []

    init(single: [ArtworkKind: String] = [:], backdrops: [String] = []) {
        self.single = single
        self.backdrops = backdrops
    }

    init(_ item: JellyfinItem) {
        single[.poster] = item.imageTags?.primary
        single[.thumbnail] = item.imageTags?.thumb
        single[.logo] = item.imageTags?.logo
        backdrops = item.backdropImageTags ?? []
    }

    subscript(_ kind: ArtworkKind) -> String? { kind == .backdrop ? backdrops.first : single[kind] }
}

@MainActor
protocol ArtworkServing {
    func tags() async throws -> ArtworkTags
    func offers(_ kind: ArtworkKind) async throws -> [RemotePicture]
    /// The file itself, not a smaller copy of it.
    func stored(_ kind: ArtworkKind, tag: String) async throws -> StoredPicture
    /// Takes the place of the picture there is. A backdrop is added at the end.
    func take(_ picture: RemotePicture, _ kind: ArtworkKind) async throws
    func put(_ picture: StoredPicture, _ kind: ArtworkKind) async throws
    func remove(_ kind: ArtworkKind, at index: Int) async throws
    func swapBackdrops(_ index: Int, _ other: Int) async throws
}

struct ArtworkService: ArtworkServing {
    let session: ServerSession
    let userID: String
    let itemID: String

    func tags() async throws -> ArtworkTags {
        ArtworkTags(try await session.itemService.getItemDetail(userID: userID, itemID: itemID))
    }

    func offers(_ kind: ArtworkKind) async throws -> [RemotePicture] {
        try await session.client.request(
            endpoint: ArtworkEndpoint.offers(itemID, kind.type), responseType: RemotePictures.self).images
    }

    func stored(_ kind: ArtworkKind, tag: String) async throws -> StoredPicture {
        try await session.client.picture(endpoint: ArtworkEndpoint.stored(itemID, kind.type, tag))
    }

    func take(_ picture: RemotePicture, _ kind: ArtworkKind) async throws {
        try await session.client.request(endpoint: ArtworkEndpoint.take(itemID, kind.type, picture.url))
    }

    func put(_ picture: StoredPicture, _ kind: ArtworkKind) async throws {
        try await session.client.request(endpoint: ArtworkEndpoint.put(itemID, kind.type, picture))
    }

    func remove(_ kind: ArtworkKind, at index: Int) async throws {
        try await session.client.request(endpoint: ArtworkEndpoint.remove(itemID, kind.type, index))
    }

    func swapBackdrops(_ index: Int, _ other: Int) async throws {
        try await session.client.request(endpoint: ArtworkEndpoint.swap(itemID, index, other))
    }
}

/// All of these but `offers` and `stored` are for administrators (Jellyfin's `RequiresElevation`).
enum ArtworkEndpoint: APIEndpoint {
    case offers(String, ImageType)
    case stored(String, ImageType, String)
    case take(String, ImageType, String)
    case put(String, ImageType, StoredPicture)
    case remove(String, ImageType, Int)
    case swap(String, Int, Int)

    var path: String {
        switch self {
        case .offers(let id, _): "/Items/\(id)/RemoteImages"
        case .stored(let id, let type, _), .put(let id, let type, _): "/Items/\(id)/Images/\(type.rawValue)"
        case .take(let id, _, _): "/Items/\(id)/RemoteImages/Download"
        case .remove(let id, let type, let index): "/Items/\(id)/Images/\(type.rawValue)/\(index)"
        case .swap(let id, let index, _): "/Items/\(id)/Images/Backdrop/\(index)/Index"
        }
    }

    var method: HTTPMethod {
        switch self {
        case .offers, .stored: .get
        case .take, .put, .swap: .post
        case .remove: .delete
        }
    }

    var queryItems: [URLQueryItem]? {
        switch self {
        case .offers(_, let type): [.init(name: "type", value: type.rawValue), .init(name: "includeAllLanguages", value: "true")]
        case .stored(_, _, let tag): [.init(name: "tag", value: tag)]
        case .take(_, let type, let url): [.init(name: "type", value: type.rawValue), .init(name: "imageUrl", value: url)]
        case .swap(_, _, let other): [.init(name: "newIndex", value: String(other))]
        case .put, .remove: nil
        }
    }

    /// Jellyfin reads an uploaded picture as Base64 text.
    var rawBody: (data: Data, type: String)? {
        if case .put(_, _, let picture) = self { (picture.data.base64EncodedData(), picture.type) } else { nil }
    }

    /// The server asks its sources, and fetches the full picture, while the app waits.
    var timeoutInterval: TimeInterval? { 60 }
}
