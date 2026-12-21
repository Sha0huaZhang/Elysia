import Foundation

// MARK: - Elysia 内的歌曲改名
//
// 只保存 persistent ID → 新歌名的映射，不改 Apple Music 里的任何内容。
// 与专辑改名一样存在 defaults 的 JSON 文本里，`defaults read` 即可查看。

struct SongSettings: Codable {
    var renamed: [String: String] = [:]
}

struct SongSettingsStore {
    static let defaultKey = "org.macwave.elysia.songSettings"

    private let defaults: UserDefaults
    private let key: String

    init(defaults: UserDefaults = .standard, key: String = SongSettingsStore.defaultKey) {
        self.defaults = defaults
        self.key = key
    }

    var settings: SongSettings {
        guard let text = defaults.string(forKey: key),
              let data = text.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(SongSettings.self, from: data) else {
            return SongSettings()
        }
        return decoded
    }

    func displayTitle(for id: String?, fallback: String?) -> String? {
        guard let id, let name = settings.renamed[id], !name.isEmpty else {
            return fallback
        }
        return name
    }

    func apply(to songs: [Song]) -> [Song] {
        let renamed = settings.renamed
        guard !renamed.isEmpty else { return songs }
        return songs.map { song in
            guard let name = renamed[song.id], !name.isEmpty else { return song }
            return song.renamingTitle(name)
        }
    }

    func rename(id: String, original: String, name: String) {
        let cleaned = LibraryLimits.normalized(name, limit: LibraryLimits.trackTitle)
        var current = settings
        if cleaned.isEmpty || cleaned == original {
            current.renamed.removeValue(forKey: id)
        } else {
            current.renamed[id] = cleaned
        }
        save(current)
    }

    private func save(_ settings: SongSettings) {
        guard let data = try? JSONEncoder().encode(settings),
              let text = String(data: data, encoding: .utf8) else { return }
        defaults.set(text, forKey: key)
    }
}

extension Song {
    func renamingTitle(_ title: String) -> Song {
        Song(
            id: id,
            title: title,
            artist: artist,
            libraryPosition: libraryPosition,
            isDownloaded: isDownloaded,
            album: album,
            albumArtist: albumArtist,
            discNumber: discNumber,
            trackNumber: trackNumber
        )
    }
}
