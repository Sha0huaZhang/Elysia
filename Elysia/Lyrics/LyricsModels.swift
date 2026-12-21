// Adapted from Takpap/apple-music-lyrics (MIT License).
// Original: https://github.com/Takpap/apple-music-lyrics
// Copyright (c) 2026 Apple Music Lyrics contributors.

import Foundation

/// The metadata Apple Music's cache matcher needs for a track.
///
/// Elysia already owns the live playback state; this is only the subset the
/// lyrics cache lookup compares against catalog responses.
struct LyricsTrack: Equatable, Sendable {
    /// Apple Music persistent ID used to key user-imported lyrics.
    let id: String
    let title: String
    let artist: String
    let album: String
    let duration: TimeInterval

    var displayName: String {
        artist.isEmpty ? title : "\(title) — \(artist)"
    }
}

/// One singable unit (character for CJK, word/syllable chunk for Latin).
struct LyricWord: Equatable, Sendable {
    let text: String
    /// Absolute start time in seconds.
    let start: TimeInterval
    /// Absolute end time in seconds.
    let end: TimeInterval
}

struct LyricLine: Equatable, Sendable, Identifiable {
    let time: TimeInterval
    let text: String
    /// Per-unit timings for karaoke highlighting.
    let words: [LyricWord]
    /// Optional localized meaning aligned to this line.
    let translation: String?
    /// Optional phonetic/romanized reading aligned to this line.
    let transliteration: String?
    /// Per-segment ruby annotations parsed from `[漢字]{かんじ}`.
    let ruby: [RubySegment]?

    var id: String { "\(time)-\(text.hashValue)" }

    init(
        time: TimeInterval,
        text: String,
        words: [LyricWord] = [],
        translation: String? = nil,
        transliteration: String? = nil,
        ruby: [RubySegment]? = nil
    ) {
        self.time = time
        self.text = text
        self.words = words
        self.translation = translation
        self.transliteration = transliteration
        self.ruby = ruby
    }

    var endTime: TimeInterval {
        words.last?.end ?? time
    }
}

enum WordTimingQuality: String, Equatable, Sendable, Codable {
    /// No per-word data.
    case none
    /// Synthesized from line LRC timestamps.
    case estimated
    /// Exact timings from Apple Music word-timed TTML.
    case exact
}

struct LyricsDocument: Equatable, Sendable {
    let lines: [LyricLine]
    let plainText: String?
    let source: String
    let isSynced: Bool
    let wordTiming: WordTimingQuality
    let artworkURL: URL?
    let rubyPlacement: RubyPlacement

    init(
        lines: [LyricLine],
        plainText: String?,
        source: String,
        isSynced: Bool,
        wordTiming: WordTimingQuality,
        artworkURL: URL? = nil,
        rubyPlacement: RubyPlacement = .above
    ) {
        self.lines = lines
        self.plainText = plainText
        self.source = source
        self.isSynced = isSynced
        self.wordTiming = wordTiming
        self.artworkURL = artworkURL
        self.rubyPlacement = rubyPlacement
    }

    static let empty = LyricsDocument(
        lines: [],
        plainText: nil,
        source: "none",
        isSynced: false,
        wordTiming: .none,
        artworkURL: nil
    )

    var hasKaraoke: Bool {
        wordTiming != .none && lines.contains { !$0.words.isEmpty }
    }

    func lineIndex(at position: TimeInterval) -> Int? {
        guard !lines.isEmpty else { return nil }
        var lo = 0
        var hi = lines.count - 1
        var answer: Int?
        while lo <= hi {
            let mid = (lo + hi) / 2
            if lines[mid].time <= position {
                answer = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        return answer
    }

    func line(at position: TimeInterval) -> LyricLine? {
        guard let index = lineIndex(at: position) else { return nil }
        return lines[index]
    }
}
