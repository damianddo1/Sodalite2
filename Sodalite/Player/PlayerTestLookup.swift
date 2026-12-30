#if os(tvOS)
import Foundation

/// Reads what the library holds for the titles of a scripted player test, before anything plays:
/// `-playerTestFind "movie|Title|Year;episode|Show|Season|Number"`. Works only next to
/// `PlayerTestMode`, asks and never writes, and logs ids and numbers, not titles.
enum PlayerTestLookup {
    static let argument = "-playerTestFind"

    enum Wanted: Equatable {
        case movie(title: String, year: Int)
        case episode(show: String, season: Int, number: Int)
    }

    static func wanted(in arguments: [String]) -> [Wanted] {
        guard let index = arguments.firstIndex(of: argument), arguments.indices.contains(index + 1) else { return [] }
        return arguments[index + 1].split(separator: ";").compactMap { entry in
            let parts = entry.split(separator: "|").map(String.init)
            if parts.count == 3, parts[0] == "movie", let year = Int(parts[2]) {
                return .movie(title: parts[1], year: year)
            }
            if parts.count == 4, parts[0] == "episode", let season = Int(parts[2]), let number = Int(parts[3]) {
                return .episode(show: parts[1], season: season, number: number)
            }
            return nil
        }
    }

    static func run(library: JellyfinLibraryServiceProtocol, items: JellyfinItemServiceProtocol, userID: String) async {
        guard PlayerTestMode.isOn else { return }
        let log = PlayerTestLog.shared
        for (number, wanted) in wanted(in: ProcessInfo.processInfo.arguments).enumerated() {
            do {
                let found = try await find(wanted, library: library, items: items, userID: userID)
                if found.isEmpty { log.note("find \(number) nothing") }
                for item in found { note(try await items.getItemDetail(userID: userID, itemID: item.id), number) }
            } catch {
                log.note("find \(number) failed")
            }
        }
        // What Continue Watching is made of, to compare before and after the tests.
        if let resume = try? await library.getResumeItems(userID: userID, mediaType: "Video", limit: 50) {
            for item in resume.items {
                log.note("resume \(item.id) ticks=\(item.userData?.playbackPositionTicks ?? 0)")
            }
            log.note("resume end count=\(resume.items.count)")
        } else {
            log.note("resume failed")
        }
        if let next = try? await library.getNextUp(userID: userID, seriesID: nil, limit: 50) {
            for item in next.items { log.note("nextup \(item.id)") }
            log.note("nextup end count=\(next.items.count)")
        } else {
            log.note("nextup failed")
        }
        log.note("find end")
    }

    private static func find(_ wanted: Wanted, library: JellyfinLibraryServiceProtocol,
                             items: JellyfinItemServiceProtocol, userID: String) async throws -> [JellyfinItem] {
        switch wanted {
        case .movie(let title, let year):
            return try await search(title, .movie, library: library, userID: userID)
                .filter { $0.productionYear == year }
        case .episode(let show, let season, let number):
            guard let series = try await search(show, .series, library: library, userID: userID).first,
                  let match = try await items.getSeasons(seriesID: series.id, userID: userID).items
                    .first(where: { $0.indexNumber == season }) else { return [] }
            return try await items.getEpisodes(seriesID: series.id, seasonID: match.id, userID: userID).items
                .filter { $0.indexNumber == number || $0.indexNumber == number + 1 }
        }
    }

    private static func search(_ title: String, _ type: ItemType, library: JellyfinLibraryServiceProtocol,
                               userID: String) async throws -> [JellyfinItem] {
        let query = ItemQuery(includeItemTypes: [type], limit: 50, searchTerm: title, fields: "")
        return try await library.getItems(userID: userID, query: query).items
            .filter { $0.name.compare(title, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
    }

    private static func note(_ item: JellyfinItem, _ number: Int) {
        let data = item.userData
        PlayerTestLog.shared.note("find \(number) item=\(item.id) year=\(item.productionYear ?? 0) "
            + "season=\(item.parentIndexNumber ?? 0) episode=\(item.indexNumber ?? 0) "
            + "minutes=\((item.runTimeTicks ?? 0) / 600_000_000) ticks=\(data?.playbackPositionTicks ?? 0) "
            + "played=\(data?.played ?? false) count=\(data?.playCount ?? 0) last=\(data?.lastPlayedDate ?? "never") "
            + "thumbnails=\(item.trickplay?.isEmpty == false)")
        for source in item.mediaSources ?? [] {
            for video in source.mediaStreams ?? [] where video.type == .video {
                PlayerTestLog.shared.note("find \(number) file \(video.width ?? 0)x\(video.height ?? 0) "
                    + "codec=\(video.codec ?? "?") range=\(video.videoRangeType ?? "?") dv=\(video.dvProfile ?? 0) "
                    + "fps=\(video.realFrameRate ?? 0) container=\(source.container ?? "?") "
                    + "mbps=\((source.bitrate ?? 0) / 1_000_000) gb=\((source.size ?? 0) / 1_000_000_000)")
            }
        }
    }
}
#endif
