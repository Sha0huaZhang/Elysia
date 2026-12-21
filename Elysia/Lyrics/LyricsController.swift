import Combine
import Foundation

/// Loads the current track's lyrics from Apple Music's local cache.
///
/// The provider scans files and shells out to sqlite3, so lookups run off the
/// main thread. Results are cached per track lookup key while Elysia stays open.
@MainActor
final class LyricsController: ObservableObject {
    @Published private(set) var document: LyricsDocument = .empty
    @Published private(set) var isLoading = false
    @Published private(set) var loadedKey: String?

    private var cache: [String: LyricsDocument] = [:]
    private let provider = AppleMusicCacheLyricsProvider()

    func load(track: LyricsTrack, key: String) async {
        if loadedKey == key { return }

        if let imported = LyricsImportStore.load(for: track) {
            cache[key] = imported
            document = imported
            loadedKey = key
            isLoading = false
            Diagnostics.log(
                "歌词《\(track.displayName)》使用用户导入：\(imported.lines.count) 行，"
                    + "逐字=\(imported.wordTiming.rawValue)"
            )
            return
        }

        if let cached = cache[key] {
            document = cached
            loadedKey = key
            isLoading = false
            return
        }

        document = .empty
        loadedKey = key
        isLoading = true

        let provider = provider
        var result = await Task.detached(priority: .userInitiated) {
            provider.lyrics(for: track)
        }.value

        if result.lines.isEmpty {
            if let online = await LRCLyricsProvider.lyrics(for: track) {
                result = online
            }
        }

        guard loadedKey == key else { return }
        cache[key] = result
        document = result
        isLoading = false
        Diagnostics.log(
            "歌词《\(track.displayName)》读取完成：\(result.lines.count) 行，"
                + "逐字=\(result.wordTiming.rawValue)，来源=\(result.source)"
        )
    }

    func reload(track: LyricsTrack, key: String) async {
        cache.removeValue(forKey: key)
        loadedKey = nil
        await load(track: track, key: key)
    }

    /// Saves and immediately shows a user-supplied LRC/TTML file.
    func importLyrics(from url: URL, for track: LyricsTrack, key: String) async throws {
        let text = try LyricsImportStore.readText(at: url)
        try importLyrics(
            text: text,
            fileExtension: url.pathExtension,
            for: track,
            key: key
        )
    }

    /// Saves and immediately shows lyrics pasted by the user.
    func importLyrics(
        text: String,
        fileExtension: String,
        for track: LyricsTrack,
        key: String
    ) throws {
        guard let parsed = LyricsImportStore.parse(
            text: text,
            fileExtension: fileExtension
        ) else {
            throw LyricsImportError.empty
        }
        try LyricsImportStore.save(
            text: text,
            fileExtension: fileExtension,
            for: track.id
        )
        cache[key] = parsed
        document = parsed
        loadedKey = key
        isLoading = false
        Diagnostics.log(
            "导入歌词《\(track.displayName)》：\(parsed.lines.count) 行，"
                + "逐字=\(parsed.wordTiming.rawValue)"
        )
    }

    /// Drops the user's file and falls back to Apple Music / LRCLIB again.
    func removeImportedLyrics(for track: LyricsTrack, key: String) async {
        LyricsImportStore.remove(for: track.id)
        cache.removeValue(forKey: key)
        loadedKey = nil
        await load(track: track, key: key)
    }

    func clear() {
        document = .empty
        isLoading = false
        loadedKey = nil
    }
}
