import Foundation

/// Fetches synced lyrics from LRCLIB when Music.app has not cached any.
///
/// LRCLIB is a public, keyless lyrics database. Only the track's title,
/// artist, and duration are sent; no account information is involved.
enum LRCLyricsProvider {
    private static let userAgent = "Elysia/1.5.7 (https://github.com/Sha0huaZhang/Elysia)"

    static func lyrics(for track: LyricsTrack) async -> LyricsDocument? {
        let queries = searchQueries(for: track)
        for query in queries {
            if let document = await search(query: query, track: track) {
                return document
            }
        }
        return nil
    }

    private static func searchQueries(for track: LyricsTrack) -> [String] {
        let title = track.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let artist = track.artist.trimmingCharacters(in: .whitespacesAndNewlines)

        var queries: [String] = []
        let full = artist.isEmpty ? title : "\(title) \(artist)"
        if !full.isEmpty { queries.append(full) }

        // "晚秋 / 忘不了你的一切" is one display title for one side; try the
        // first alternative too, since lyrics databases usually list just one.
        let titleParts = title
            .components(separatedBy: CharacterSet(charactersIn: "/／"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if titleParts.count > 1 {
            for part in titleParts {
                let query = artist.isEmpty ? part : "\(part) \(artist)"
                if !queries.contains(query) { queries.append(query) }
            }
        }
        return queries
    }

    private static func search(query: String, track: LyricsTrack) async -> LyricsDocument? {
        guard var components = URLComponents(string: "https://lrclib.net/api/search") else {
            return nil
        }
        components.queryItems = [URLQueryItem(name: "q", value: query)]
        guard let url = components.url else { return nil }

        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode) else {
                return nil
            }
            let results = try JSONDecoder().decode([ResponseItem].self, from: data)
            let ranked = results
                .compactMap { item -> (ResponseItem, Int)? in
                    guard let score = score(item, for: track), score > 0 else { return nil }
                    return (item, score)
                }
                .sorted { $0.1 > $1.1 }

            for (item, _) in ranked {
                if let synced = item.syncedLyrics, !synced.isEmpty {
                    let lines = LRC.parse(synced)
                    guard !lines.isEmpty else { continue }
                    Diagnostics.log(
                        "LRCLIB 命中《\(track.displayName)》：\(item.trackName) — \(item.artistName)"
                    )
                    return LyricsDocument(
                        lines: lines,
                        plainText: item.plainLyrics,
                        source: "LRCLIB",
                        isSynced: true,
                        wordTiming: lines.contains { !$0.words.isEmpty } ? .exact : .none,
                        artworkURL: nil
                    )
                }
                if let plain = item.plainLyrics, !plain.isEmpty {
                    let lines = LRC.plainLines(plain)
                    guard !lines.isEmpty else { continue }
                    Diagnostics.log(
                        "LRCLIB 命中纯文本《\(track.displayName)》：\(item.trackName) — \(item.artistName)"
                    )
                    return LyricsDocument(
                        lines: lines,
                        plainText: plain,
                        source: "LRCLIB",
                        isSynced: false,
                        wordTiming: .none,
                        artworkURL: nil
                    )
                }
            }
        } catch {
            Diagnostics.log("LRCLIB 查询失败：\(error.localizedDescription)")
        }
        return nil
    }

    // MARK: - Matching

    private struct ResponseItem: Decodable {
        let id: Int
        let trackName: String
        let artistName: String
        let albumName: String?
        let duration: Double
        let instrumental: Bool?
        let hasWordSync: Bool?
        let plainLyrics: String?
        let syncedLyrics: String?
    }

    private static func score(_ item: ResponseItem, for track: LyricsTrack) -> Int? {
        guard item.instrumental != true else { return nil }
        let wantedTitle = normalize(track.title)
        let candidateTitle = normalize(item.trackName)
        guard !wantedTitle.isEmpty, !candidateTitle.isEmpty else { return nil }
        guard candidateTitle.contains(wantedTitle) || wantedTitle.contains(candidateTitle) else {
            return nil
        }

        let wantedArtist = normalize(track.artist)
        let candidateArtist = normalize(item.artistName)
        if !wantedArtist.isEmpty, !candidateArtist.isEmpty {
            let artistMatches = candidateArtist.contains(wantedArtist)
                || wantedArtist.contains(candidateArtist)
                || candidateArtist.hasPrefix(wantedArtist)
            if !artistMatches { return nil }
        }

        if track.duration > 0, item.duration > 0 {
            let delta = abs(track.duration - item.duration)
            if delta > 8 { return nil }
        }

        var score = 40
        if candidateTitle == wantedTitle { score += 40 }
        else if candidateTitle.hasPrefix(wantedTitle) || wantedTitle.hasPrefix(candidateTitle) {
            score += 25
        }
        if !wantedArtist.isEmpty, candidateArtist.contains(wantedArtist) { score += 25 }
        if track.duration > 0, item.duration > 0 {
            let delta = abs(track.duration - item.duration)
            if delta <= 1 { score += 30 }
            else if delta <= 3 { score += 20 }
            else if delta <= 8 { score += 10 }
        }
        if item.syncedLyrics?.isEmpty == false { score += 15 }
        if item.hasWordSync == true { score += 5 }
        return score
    }

    private static func normalize(_ value: String) -> String {
        let folded = value.folding(
            options: [.caseInsensitive, .widthInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
        return String(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }
}

/// Minimal LRC parser for LRCLIB's `syncedLyrics`.
///
/// Handles `[mm:ss.xx]`, multiple timestamps on one line, `[offset:ms]`, and
/// enhanced LRC `<mm:ss.xx>` word tags.
enum LRC {
    static func parse(
        _ text: String,
        rubyPlacement: RubyPlacement = .above
    ) -> [LyricLine] {
        var offset: TimeInterval = 0
        var entries: [(time: TimeInterval, text: String, words: [LyricWord])] = []
        var attachments: [(time: TimeInterval, kind: AttachmentKind, text: String)] = []

        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }

            if let offsetValue = parseOffset(line) {
                offset = offsetValue
                continue
            }

            let (stamps, remainder) = leadingTimestamps(in: line)
            guard !stamps.isEmpty else { continue }
            let bodyText = remainder.trimmingCharacters(in: .whitespaces)
            guard !bodyText.isEmpty else { continue }

            if let attachment = parseAttachment(bodyText) {
                for stamp in stamps {
                    attachments.append((max(0, stamp + offset), attachment.kind, attachment.text))
                }
                continue
            }

            let words = parseWords(bodyText, lineEnd: nil)
            for stamp in stamps {
                entries.append((max(0, stamp + offset), stripWordTags(bodyText), words))
            }
        }

        entries.sort { $0.time < $1.time }
        let sorted = entries
        var lines = sorted.enumerated().map { index, entry in
            var words = entry.words
            if !words.isEmpty {
                let nextTime = index + 1 < sorted.count ? sorted[index + 1].time : entry.time + 5
                let lineEnd = max(entry.time + 0.1, nextTime)
                words = fillEndTimes(words, lineEnd: lineEnd)
            }
            return LyricLine(
                time: entry.time,
                text: entry.text,
                words: words
            )
        }

        for attachment in attachments {
            guard let index = lines.indices.min(by: {
                abs(lines[$0].time - attachment.time) < abs(lines[$1].time - attachment.time)
            }), abs(lines[index].time - attachment.time) <= 0.05 else { continue }
            let line = lines[index]
            switch attachment.kind {
            case .translation:
                guard line.translation == nil else { continue }
                lines[index] = LyricLine(
                    time: line.time,
                    text: line.text,
                    words: line.words,
                    translation: attachment.text,
                    transliteration: line.transliteration,
                    ruby: line.ruby
                )
            case .transliteration:
                guard line.transliteration == nil else { continue }
                lines[index] = LyricLine(
                    time: line.time,
                    text: line.text,
                    words: line.words,
                    translation: line.translation,
                    transliteration: attachment.text,
                    ruby: line.ruby
                )
            }
        }
        return RubyText.apply(to: lines, placement: rubyPlacement)
    }

    private enum AttachmentKind {
        case translation
        case transliteration
    }

    /// LRCX-style attachments, as used by LyricsX:
    /// `[mm:ss.xx]lyric`, `[mm:ss.xx][ro:pinyin]`, `[mm:ss.xx][tr:translation]`.
    /// Chinese tags `[注音:...]` / `[拼音:...]` / `[翻译:...]` are also accepted.
    private static func parseAttachment(
        _ body: String
    ) -> (kind: AttachmentKind, text: String)? {
        guard body.hasPrefix("["), let close = body.firstIndex(of: "]") else {
            return nil
        }
        let inner = String(body[body.index(after: body.startIndex)..<close])
        let rest = String(body[body.index(after: close)...])
            .trimmingCharacters(in: .whitespaces)
        let parts = inner.split(separator: ":", maxSplits: 1).map(String.init)
        guard let rawTag = parts.first else { return nil }
        let tag = rawTag.trimmingCharacters(in: .whitespaces).lowercased()
        let text = (parts.count > 1 ? parts[1] : rest)
            .trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }

        switch tag {
        case "tr", "translation", "翻译":
            return (.translation, text)
        case "ro", "fu", "transliteration", "注音", "拼音":
            return (.transliteration, text)
        default:
            return nil
        }
    }

    static func plainLines(_ text: String) -> [LyricLine] {
        let lines = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else { return [] }
        return lines.enumerated().map { index, line in
            LyricLine(time: Double(index), text: line)
        }
    }

    private static func parseOffset(_ line: String) -> TimeInterval? {
        guard line.hasPrefix("[offset:"), line.hasSuffix("]") else { return nil }
        let value = line.dropFirst("[offset:".count).dropLast()
        guard let ms = Double(value) else { return nil }
        return ms / 1000
    }

    private static func leadingTimestamps(in line: String) -> ([TimeInterval], String) {
        var stamps: [TimeInterval] = []
        var rest = Substring(line)
        while rest.hasPrefix("[") {
            guard let close = rest.firstIndex(of: "]") else { break }
            let inner = rest[rest.index(after: rest.startIndex)..<close]
            guard let time = timestamp(String(inner)) else { break }
            stamps.append(time)
            rest = rest[rest.index(after: close)...]
        }
        return (stamps, String(rest))
    }

    private static func timestamp(_ value: String) -> TimeInterval? {
        let parts = value.split(separator: ":").map(String.init)
        guard parts.count >= 2, parts.count <= 3 else { return nil }
        let numbers = parts.compactMap { Double($0) }
        guard numbers.count == parts.count else { return nil }
        if numbers.count == 2 {
            return numbers[0] * 60 + numbers[1]
        }
        return numbers[0] * 3600 + numbers[1] * 60 + numbers[2]
    }

    private static func parseWords(_ body: String, lineEnd: TimeInterval?) -> [LyricWord] {
        guard body.contains("<") else { return [] }
        var words: [LyricWord] = []
        var pendingStart: TimeInterval?
        var buffer = ""

        func flush(end: TimeInterval?) {
            guard let start = pendingStart, !buffer.isEmpty else {
                buffer = ""
                pendingStart = nil
                return
            }
            let endTime = end ?? start + 0.3
            words.append(LyricWord(text: buffer, start: start, end: max(endTime, start + 0.01)))
            buffer = ""
            pendingStart = nil
        }

        var index = body.startIndex
        while index < body.endIndex {
            if body[index] == "<", let close = body[index...].firstIndex(of: ">") {
                let inner = String(body[body.index(after: index)..<close])
                if let time = timestamp(inner) {
                    flush(end: time)
                    pendingStart = time
                    index = body.index(after: close)
                    continue
                }
            }
            if pendingStart != nil {
                buffer.append(body[index])
            }
            index = body.index(after: index)
        }
        flush(end: lineEnd)
        return words
    }

    private static func stripWordTags(_ text: String) -> String {
        guard text.contains("<") else { return text }
        var result = ""
        var index = text.startIndex
        while index < text.endIndex {
            if text[index] == "<", let close = text[index...].firstIndex(of: ">") {
                index = text.index(after: close)
                continue
            }
            result.append(text[index])
            index = text.index(after: index)
        }
        return result.trimmingCharacters(in: .whitespaces)
    }

    private static func fillEndTimes(_ words: [LyricWord], lineEnd: TimeInterval) -> [LyricWord] {
        words.enumerated().map { index, word in
            let end: TimeInterval
            if index + 1 < words.count {
                end = words[index + 1].start
            } else {
                end = lineEnd
            }
            return LyricWord(text: word.text, start: word.start, end: max(end, word.start + 0.01))
        }
    }
}
