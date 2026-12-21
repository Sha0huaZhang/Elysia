import SwiftUI

struct RubySegment: Equatable, Sendable {
    let base: String
    let ruby: String?
}

/// Where ruby readings are drawn in the synced lyrics canvas.
enum RubyPlacement: String, Equatable, Sendable {
    /// Small readings above the base characters, centered on each segment.
    case above
    /// A single reading line below the whole lyric line (the older style).
    case readingLine
}

/// Parses Hammurabi's ruby syntax: `[base]{ruby}`.
///
/// `]` and `{` must be adjacent, matching the specification. `[` that is not
/// followed by `]{...}` stays ordinary text.
enum RubyText {
    static func parse(_ text: String) -> [RubySegment] {
        var segments: [RubySegment] = []
        var buffer = ""
        var index = text.startIndex

        while index < text.endIndex {
            if text[index] == "[",
               let closeBracket = text[index...].firstIndex(of: "]") {
                let afterBracket = text.index(after: closeBracket)
                if afterBracket < text.endIndex, text[afterBracket] == "{",
                   let closeBrace = text[afterBracket...].firstIndex(of: "}") {
                    let base = String(text[text.index(after: index)..<closeBracket])
                    let ruby = String(text[text.index(after: afterBracket)..<closeBrace])
                    if !base.isEmpty, !ruby.isEmpty {
                        if !buffer.isEmpty {
                            segments.append(RubySegment(base: buffer, ruby: nil))
                            buffer = ""
                        }
                        segments.append(RubySegment(base: base, ruby: ruby))
                        index = text.index(after: closeBrace)
                        continue
                    }
                }
            }
            buffer.append(text[index])
            index = text.index(after: index)
        }

        if !buffer.isEmpty {
            segments.append(RubySegment(base: buffer, ruby: nil))
        }
        return segments
    }

    static func baseText(_ text: String) -> String {
        parse(text).map(\.base).joined()
    }

    static func reading(_ text: String) -> String? {
        let segments = parse(text)
        guard segments.contains(where: { $0.ruby != nil }) else { return nil }
        return segments.map { $0.ruby ?? $0.base }.joined()
    }

    /// Strip a standalone placement directive such as `[ruby:below]` from the
    /// text and report where ruby readings should be drawn.
    static func extractPlacement(from text: String) -> (text: String, placement: RubyPlacement) {
        var placement: RubyPlacement = .above
        var kept: [String] = []
        for rawLine in text.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if let parsed = directivePlacement(trimmed) {
                placement = parsed
            } else {
                kept.append(rawLine)
            }
        }
        return (kept.joined(separator: "\n"), placement)
    }

    private static func directivePlacement(_ line: String) -> RubyPlacement? {
        guard line.hasPrefix("["), line.hasSuffix("]"), line.count <= 32 else { return nil }
        let inner = String(line.dropFirst().dropLast())
        let parts = inner
            .split(separator: ":", maxSplits: 1)
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        guard parts.count == 2,
              ["ruby", "注音", "假名"].contains(parts[0]) else {
            return nil
        }
        switch parts[1] {
        case "above", "top", "上":
            return .above
        case "below", "bottom", "line", "reading", "下":
            return .readingLine
        default:
            return nil
        }
    }

    /// For synced lyrics, turn `[漢字]{かんじ}` into base text plus ruby
    /// segments. Placements decide whether readings are drawn above each
    /// segment or as a transliteration line below the whole line.
    static func apply(
        to lines: [LyricLine],
        placement: RubyPlacement = .above
    ) -> [LyricLine] {
        lines.map { line in
            guard line.text.contains("]"), line.text.contains("{") else { return line }
            let segments = parse(line.text)
            guard segments.contains(where: { $0.ruby != nil }) else { return line }
            let base = segments.map(\.base).joined()
            let reading = segments.map { $0.ruby ?? $0.base }.joined()
            let words = line.words.map {
                LyricWord(text: baseText($0.text), start: $0.start, end: $0.end)
            }
            switch placement {
            case .above:
                return LyricLine(
                    time: line.time,
                    text: base,
                    words: words,
                    translation: line.translation,
                    transliteration: line.transliteration,
                    ruby: segments
                )
            case .readingLine:
                return LyricLine(
                    time: line.time,
                    text: base,
                    words: words,
                    translation: line.translation,
                    transliteration: line.transliteration ?? reading,
                    ruby: nil
                )
            }
        }
    }
}

/// A lyric line that renders `[base]{ruby}` with small text above the base.
struct RubyTextLine: View {
    let text: String
    let fontSize: CGFloat
    let weight: Font.Weight
    let color: Color
    let rubyColor: Color
    var readingBelow: Bool = false

    var body: some View {
        let segments = RubyText.parse(text)
        if readingBelow, let reading = RubyText.reading(text) {
            VStack(alignment: .leading, spacing: fontSize * 0.14) {
                Text(segments.map(\.base).joined())
                    .font(.system(size: fontSize, weight: weight))
                    .foregroundStyle(color)
                    .fixedSize(horizontal: false, vertical: true)
                Text(reading)
                    .font(.system(size: max(9, fontSize * 0.67), weight: .regular))
                    .foregroundStyle(rubyColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else if segments.contains(where: { $0.ruby != nil }) {
            RubyFlowLayout(spacing: 0, lineSpacing: fontSize * 0.42) {
                ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                    if let ruby = segment.ruby, !ruby.isEmpty {
                        VStack(spacing: 0) {
                            Text(ruby)
                                .font(.system(size: max(9, fontSize * 0.42), weight: .medium))
                                .foregroundStyle(rubyColor)
                            Text(segment.base)
                                .font(.system(size: fontSize, weight: weight))
                                .foregroundStyle(color)
                        }
                        .fixedSize(horizontal: true, vertical: true)
                    } else {
                        Text(segment.base)
                            .font(.system(size: fontSize, weight: weight))
                            .foregroundStyle(color)
                            .fixedSize(horizontal: true, vertical: true)
                    }
                }
            }
        } else {
            Text(text)
                .font(.system(size: fontSize, weight: weight))
                .foregroundStyle(color)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct RubyFlowLayout: Layout {
    let spacing: CGFloat
    let lineSpacing: CGFloat

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        var maxX: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                x = 0
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
            maxX = max(maxX, x - spacing)
        }
        return CGSize(width: maxX, height: y + lineHeight)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let maxWidth = bounds.width
        var lines: [[(index: Int, size: CGSize)]] = [[]]
        var x: CGFloat = 0

        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                lines.append([(index, size)])
                x = size.width + spacing
            } else {
                lines[lines.count - 1].append((index, size))
                x += size.width + spacing
            }
        }

        var y = bounds.minY
        for line in lines {
            let lineHeight = line.map(\.size.height).max() ?? 0
            var lineX = bounds.minX
            for item in line {
                subviews[item.index].place(
                    at: CGPoint(
                        x: lineX,
                        y: y + lineHeight - item.size.height
                    ),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(item.size)
                )
                lineX += item.size.width + spacing
            }
            y += lineHeight + lineSpacing
        }
    }
}
