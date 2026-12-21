import CoreFoundation
import Foundation
import UniformTypeIdentifiers

enum LyricsImportError: LocalizedError {
    case unreadable
    case empty

    var errorDescription: String? {
        switch self {
        case .unreadable:
            return String(localized: "lyrics.import.failed.unreadable")
        case .empty:
            return String(localized: "lyrics.import.failed.empty")
        }
    }
}

/// Stores user-imported lyrics, keyed by Apple Music persistent ID.
///
/// Imported files take priority over both Apple Music's cache and LRCLIB, so a
/// user who supplies their own `.lrc` or `.ttml` always sees it.
enum LyricsImportStore {
    private static let folderName = "Elysia/Lyrics"

    static var directoryURL: URL {
        let base = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent(folderName, isDirectory: true)
    }

    static var allowedContentTypes: [UTType] {
        var types: [UTType] = []
        for ext in ["lrc", "ttml", "xml", "txt"] {
            if let type = UTType(filenameExtension: ext), !types.contains(type) {
                types.append(type)
            }
        }
        if !types.contains(.plainText) {
            types.append(.plainText)
        }
        return types
    }

    static func load(for track: LyricsTrack) -> LyricsDocument? {
        guard let url = existingFile(for: track.id),
              let text = try? readText(at: url) else {
            return nil
        }
        return parse(text: text, fileExtension: url.pathExtension)
    }

    static func hasImport(for trackID: String) -> Bool {
        existingFile(for: trackID) != nil
    }

    static func loadText(for track: LyricsTrack) -> String? {
        loadText(for: track.id)
    }

    static func loadText(for trackID: String) -> String? {
        guard let url = existingFile(for: trackID),
              let text = try? readText(at: url) else {
            return nil
        }
        return text
    }

    @discardableResult
    static func importFile(at url: URL, for trackID: String) throws -> LyricsDocument {
        let text = try readText(at: url)
        return try importText(text, fileExtension: url.pathExtension, for: trackID)
    }

    @discardableResult
    static func importText(
        _ text: String,
        fileExtension: String,
        for trackID: String
    ) throws -> LyricsDocument {
        guard let parsed = parse(text: text, fileExtension: fileExtension) else {
            throw LyricsImportError.empty
        }
        try save(text: text, fileExtension: fileExtension, for: trackID)
        return parsed
    }

    static func save(text: String, fileExtension: String, for trackID: String) throws {
        try FileManager.default.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true
        )
        remove(for: trackID)
        let url = directoryURL.appendingPathComponent(
            "\(safeKey(trackID)).\(safeExtension(fileExtension))"
        )
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    static func remove(for trackID: String) {
        let prefix = safeKey(trackID) + "."
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: nil
        ) else { return }
        for url in urls where url.lastPathComponent.hasPrefix(prefix) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    static func readText(at url: URL) throws -> String {
        var encoding = String.Encoding.utf8
        if let text = try? String(contentsOf: url, usedEncoding: &encoding) {
            return text
        }
        guard let data = try? Data(contentsOf: url) else {
            throw LyricsImportError.unreadable
        }
        for candidate in [String.Encoding.utf8, .utf16, gb18030] {
            if let text = String(data: data, encoding: candidate) {
                return text
            }
        }
        throw LyricsImportError.unreadable
    }

    static func parse(text: String, fileExtension: String) -> LyricsDocument? {
        let extracted = RubyText.extractPlacement(from: text)
        let source = extracted.text
        let placement = extracted.placement
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if fileExtension.lowercased() == "ttml" || trimmed.hasPrefix("<") {
            if let parsed = try? AppleTTMLParser.parse(source), !parsed.lines.isEmpty {
                return LyricsDocument(
                    lines: parsed.lines,
                    plainText: parsed.lines.map(\.text).joined(separator: "\n"),
                    source: "User",
                    isSynced: true,
                    wordTiming: parsed.wordTiming,
                    artworkURL: nil,
                    rubyPlacement: placement
                )
            }
        }

        let synced = LRC.parse(source, rubyPlacement: placement)
        if !synced.isEmpty {
            return LyricsDocument(
                lines: synced,
                plainText: synced.map(\.text).joined(separator: "\n"),
                source: "User",
                isSynced: true,
                wordTiming: synced.contains { !$0.words.isEmpty } ? .exact : .none,
                artworkURL: nil,
                rubyPlacement: placement
            )
        }

        let plain = LRC.plainLines(source)
        if !plain.isEmpty {
            return LyricsDocument(
                lines: plain,
                plainText: source,
                source: "User",
                isSynced: false,
                wordTiming: .none,
                artworkURL: nil,
                rubyPlacement: placement
            )
        }
        return nil
    }

    // MARK: - Paths

    private static func existingFile(for trackID: String) -> URL? {
        let prefix = safeKey(trackID) + "."
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: nil
        ) else { return nil }
        return urls.first { $0.lastPathComponent.hasPrefix(prefix) }
    }

    private static func safeKey(_ value: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let scalars = value.unicodeScalars.filter { allowed.contains($0) }
        let cleaned = String(String.UnicodeScalarView(scalars))
        return cleaned.isEmpty ? "unknown" : cleaned
    }

    private static func safeExtension(_ value: String) -> String {
        let cleaned = value.lowercased().filter { $0.isLetter || $0.isNumber }
        return cleaned.isEmpty ? "txt" : cleaned
    }

    private static let gb18030 = String.Encoding(
        rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
        )
    )
}
