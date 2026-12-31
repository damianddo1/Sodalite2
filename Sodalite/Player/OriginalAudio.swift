import Foundation

/// A title made in another language than the viewer's plays in its own, not in a dub, for a profile
/// that asked for it. Everything not known for sure leaves the preferred language in charge.
enum OriginalAudio {
    /// Only a file with more than one language leaves anything to decide, so all others start without a
    /// lookup.
    static func hasChoice(_ streams: [MediaStream]) -> Bool {
        let languages = tags(streams)
        guard let first = languages.first else { return false }
        return languages.contains { !matches($0, first) }
    }

    /// The file's own tag for its original language, or nil where the preferred language should play.
    static func language(original: String?, preferred: String, in streams: [MediaStream]) -> String? {
        guard let original = known(original), !matches(original, preferred) else { return nil }
        return tags(streams).first { matches($0, original) }
    }

    /// nil for what stands for no language at all: TMDB's `xx` and the ISO codes.
    static func known(_ language: String?) -> String? {
        guard let language = language?.trimmingCharacters(in: .whitespaces).lowercased(), !language.isEmpty,
              !["und", "xx", "mul", "zxx", "mis"].contains(language) else { return nil }
        return language
    }

    private static func tags(_ streams: [MediaStream]) -> [String] {
        streams.filter { $0.type == .audio }.compactMap { known($0.language) }
    }

    /// TMDB writes two letters, files mostly three. The languages the player's own list lacks go through
    /// the system's.
    private static func matches(_ a: String, _ b: String) -> Bool {
        if PlayerViewModel.languagesMatch(a, b) || alpha3(a) == alpha3(b) { return true }
        return families.contains { $0.contains(a) && $0.contains(b) }
    }

    private static func alpha3(_ language: String) -> String {
        Locale.LanguageCode(language).identifier(.alpha3) ?? language
    }

    /// `cn` is TMDB's own code for Cantonese, which files tag as such or just as Chinese.
    private static let families: [Set<String>] = [
        ["cn", "yue", "zh", "zho", "chi"], ["zh", "zho", "chi", "cmn"],
        ["no", "nor", "nb", "nob"], ["no", "nor", "nn", "nno"],
    ]

    /// What `work` answers, or nil once `limit` has passed: a slow server must not hold up the film.
    static func within(_ limit: Duration, _ work: @escaping @MainActor @Sendable () async -> String?) async -> String? {
        await withTaskGroup(of: String?.self) { group in
            group.addTask { await work() }
            group.addTask {
                try? await Task.sleep(for: limit)
                return nil
            }
            defer { group.cancelAll() }
            return await group.next() ?? nil
        }
    }
}

extension PlayerViewModel {
    /// Asks another service for a film's or a show's original language, by its TMDB number.
    typealias OriginalLanguageLookup = @MainActor @Sendable (_ isSeries: Bool, _ tmdbID: Int) async -> String?

    /// The language to open in instead of the preferred one, nil to leave that alone.
    func originalAudioLanguage() async -> String? {
        guard preferences.originalAudioForForeignTitles, !isLiveSession,
              let preferred = effectivePreferredAudioLanguage(),
              OriginalAudio.hasChoice(sourceMediaStreams) else { return nil }
        let original = await originalLanguage()
        let language = OriginalAudio.language(original: original, preferred: preferred, in: sourceMediaStreams)
        LogTap.shared.note("[OriginalAudio] original=\(original ?? "unknown") preferred=\(preferred) plays=\(language ?? preferred)")
        return language
    }

    private func originalLanguage() async -> String? {
        if let own = OriginalAudio.known(item.originalLanguage) { return own }
        // A download plays without the server, so it may not wait for one.
        guard !isLocalSession else { return nil }
        let key = item.seriesId ?? item.id
        if let kept = originalLanguages[key] { return kept }
        let item = item, userID = userID, service = itemService, lookup = originalLanguageLookup
        let found = await OriginalAudio.within(.seconds(2)) {
            // An episode has no language of its own in Jellyfin, its show does.
            let title = item.seriesId == nil && item.tmdbID != nil
                ? item : (try? await service?.getItemDetail(userID: userID, itemID: key)) ?? item
            if let known = OriginalAudio.known(title.originalLanguage) { return known }
            guard let lookup, title.type == .movie || title.type == .series, let id = title.tmdbID else { return nil }
            return OriginalAudio.known(await lookup(title.type == .series, id))
        }
        if let found { originalLanguages[key] = found }
        return found
    }
}

extension DependencyContainer {
    /// Seerr's word on it, for titles Jellyfin has stored without one. nil where Seerr is not signed in.
    func originalLanguage(isSeries: Bool, tmdbID: Int) async -> String? {
        guard appState?.isSeerrConnected == true else { return nil }
        return isSeries
            ? try? await seerrMediaService.tvDetail(tmdbID: tmdbID).originalLanguage
            : try? await seerrMediaService.movieDetail(tmdbID: tmdbID).originalLanguage
    }
}
