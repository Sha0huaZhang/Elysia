import SwiftUI

/// Builds per-character / per-word highlighted strings for the active lyric line.
///
/// Adapted from Takpap/apple-music-lyrics (MIT License).
/// Original: https://github.com/Takpap/apple-music-lyrics
/// Copyright (c) 2026 Apple Music Lyrics contributors.
enum KaraokeRenderer {
    static func attributed(
        line: LyricLine,
        position: TimeInterval,
        fontSize: CGFloat,
        fontWeight: Font.Weight,
        sungColor: Color,
        activeColor: Color,
        upcomingColor: Color
    ) -> AttributedString {
        guard !line.words.isEmpty else {
            var result = AttributedString(line.text)
            result.font = .system(size: fontSize, weight: fontWeight)
            result.foregroundColor = position >= line.time ? sungColor : upcomingColor
            return result
        }

        var result = AttributedString()
        for word in line.words {
            appendWord(
                word,
                position: position,
                into: &result,
                fontSize: fontSize,
                fontWeight: fontWeight,
                sungColor: sungColor,
                activeColor: activeColor,
                upcomingColor: upcomingColor
            )
        }
        return result
    }

    private static func appendWord(
        _ word: LyricWord,
        position: TimeInterval,
        into result: inout AttributedString,
        fontSize: CGFloat,
        fontWeight: Font.Weight,
        sungColor: Color,
        activeColor: Color,
        upcomingColor: Color
    ) {
        let text = word.text
        guard !text.isEmpty else { return }

        if position >= word.end {
            append(text, color: sungColor, into: &result, fontSize: fontSize, fontWeight: fontWeight)
            return
        }

        if position < word.start {
            append(text, color: upcomingColor, into: &result, fontSize: fontSize, fontWeight: fontWeight)
            return
        }

        // Mid-word: paint a progressive fraction of grapheme clusters.
        let duration = max(0.04, word.end - word.start)
        let progress = min(1, max(0, (position - word.start) / duration))
        let clusters = Array(text)
        guard clusters.count > 1 else {
            append(text, color: activeColor, into: &result, fontSize: fontSize, fontWeight: fontWeight)
            return
        }

        let sungCount = min(clusters.count, max(1, Int(ceil(progress * Double(clusters.count)))))
        let sungPart = String(clusters.prefix(sungCount))
        let restPart = String(clusters.suffix(clusters.count - sungCount))

        append(sungPart, color: activeColor, into: &result, fontSize: fontSize, fontWeight: fontWeight)
        if !restPart.isEmpty {
            append(restPart, color: upcomingColor, into: &result, fontSize: fontSize, fontWeight: fontWeight)
        }
    }

    private static func append(
        _ text: String,
        color: Color,
        into result: inout AttributedString,
        fontSize: CGFloat,
        fontWeight: Font.Weight
    ) {
        guard !text.isEmpty else { return }
        var part = AttributedString(text)
        part.font = .system(size: fontSize, weight: fontWeight)
        part.foregroundColor = color
        result.append(part)
    }
}
