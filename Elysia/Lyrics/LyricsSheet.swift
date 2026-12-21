import AppKit
import SwiftUI

/// Apple Music-style now-playing lyrics page.
///
/// Lyrics come from the cache Music.app has already populated; Elysia never
/// asks the user to import anything for Apple Music catalog tracks.
struct LyricsSheet: View {
    @ObservedObject var controller: LyricsController
    let track: LyricsTrack?
    let cacheKey: String?
    let artwork: NSImage?
    let isPlaying: Bool
    let position: Double
    let duration: Double
    let playbackMode: PlaybackMode
    let volume: Double

    let onPrevious: () -> Void
    let onNext: () -> Void
    let onCycleMode: () -> Void
    let onTogglePlayPause: () -> Void
    let onSeek: (Double) -> Void
    let onVolumeChange: (Double) -> Void
    let onVolumeCommit: (Double) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var isDraggingPosition = false
    @State private var dragPosition: Double = 0
    @State private var isDraggingVolume = false
    @State private var dragVolumeValue: Double = 0
    @State private var importError: String?
    @State private var isShowingPasteSheet = false

    private var document: LyricsDocument { controller.document }

    private var displayedPosition: Double {
        isDraggingPosition ? dragPosition : position
    }

    private var firstLyricTime: Double? {
        document.lines.first?.time
    }

    private var isBeforeFirstLyric: Bool {
        guard document.isSynced, let first = firstLyricTime, first > 0 else {
            return false
        }
        return displayedPosition < first
    }

    private var introProgress: Double {
        guard let first = firstLyricTime, first > 0 else { return 0 }
        return min(1, max(0, displayedPosition / first))
    }

    var body: some View {
        ZStack {
            background
            content
        }
        .overlay(alignment: .topLeading) {
            closeButton
                .padding(22)
        }
        .overlay(alignment: .topTrailing) {
            importControls
                .padding(22)
        }
        .frame(width: 1040, height: 660)
        .sheet(isPresented: $isShowingPasteSheet) {
            LyricsPasteSheet(
                initialText: track.flatMap { LyricsImportStore.loadText(for: $0.id) } ?? "",
                onImport: { text in
                    importPastedLyrics(text)
                },
                onCancel: { isShowingPasteSheet = false }
            )
        }
        .alert(
            "lyrics.import.failed.title",
            isPresented: Binding(
                get: { importError != nil },
                set: { if !$0 { importError = nil } }
            )
        ) {
            Button("common.gotIt") { importError = nil }
        } message: {
            Text(importError ?? "")
        }
        .preferredColorScheme(.dark)
        .task(id: cacheKey) {
            guard let track, let cacheKey else {
                controller.clear()
                return
            }
            await controller.load(track: track, key: cacheKey)
        }
        .onChange(of: cacheKey) { _ in
            isDraggingPosition = false
            dragPosition = 0
        }
    }

    // MARK: - Background

    private var background: some View {
        GeometryReader { geometry in
            ZStack {
                if let artwork {
                    Image(nsImage: artwork)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .blur(radius: 70)
                        .scaleEffect(1.18)
                        .saturation(0.85)
                } else {
                    LinearGradient(
                        colors: [Color(white: 0.32), Color(white: 0.17)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }

                LinearGradient(
                    colors: [Color.black.opacity(0.42), Color.black.opacity(0.70)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        .ignoresSafeArea()
    }

    private var closeButton: some View {
        Button {
            dismiss()
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(Circle().fill(Color.white.opacity(0.14)))
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.cancelAction)
        .help("common.close")
    }

    private var importControls: some View {
        HStack(spacing: 10) {
            if document.source == "User" {
                Button(action: removeImportedLyrics) {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Color.white.opacity(0.14)))
                }
                .buttonStyle(.plain)
                .help("lyrics.removeImport")
            }

            Button(action: { isShowingPasteSheet = true }) {
                Image(systemName: "doc.on.clipboard")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(Color.white.opacity(0.14)))
            }
            .buttonStyle(.plain)
            .help("lyrics.paste")

            Button(action: requestImport) {
                Image(systemName: "square.and.arrow.down")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(Color.white.opacity(0.14)))
            }
            .buttonStyle(.plain)
            .help("lyrics.import")
        }
    }

    // MARK: - Main layout

    private var content: some View {
        HStack(alignment: .center, spacing: 54) {
            leftColumn
                .frame(width: 300)
            lyricsColumn
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 54)
        .padding(.vertical, 38)
    }

    private var leftColumn: some View {
        VStack(alignment: .leading, spacing: 18) {
            artworkView
                .frame(width: 280, height: 280)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .shadow(color: .black.opacity(0.38), radius: 24, y: 12)

            VStack(alignment: .leading, spacing: 6) {
                Text(track?.title ?? String(localized: "player.notPlaying"))
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)

                Text(track?.artist.isEmpty == false ? (track?.artist ?? "") : "—")
                    .font(.system(size: 15))
                    .foregroundStyle(.white.opacity(0.72))
                    .lineLimit(1)
            }

            Spacer(minLength: 24)

            bottomControls
        }
        .foregroundStyle(.white)
        .frame(maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private var artworkView: some View {
        if let artwork {
            Image(nsImage: artwork)
                .resizable()
                .aspectRatio(contentMode: .fill)
        } else {
            ZStack {
                Color.white.opacity(0.12)
                Image(systemName: "music.note")
                    .font(.system(size: 56))
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
    }

    private var bottomControls: some View {
        VStack(spacing: 0) {
            progressSlider
                .overlay(alignment: .top) {
                    timeLabels
                        .offset(y: 16)
                }

            Spacer(minLength: 18)
            transportView
            Spacer(minLength: 18)
            volumeView
        }
        .frame(maxWidth: .infinity)
        .frame(height: 170, alignment: .top)
    }

    private var progressSlider: some View {
        Slider(
            value: Binding(
                get: { displayedPosition },
                set: { newValue in
                    dragPosition = newValue
                    isDraggingPosition = true
                }
            ),
            in: 0...max(duration, 1),
            onEditingChanged: { editing in
                if editing {
                    isDraggingPosition = true
                } else {
                    onSeek(dragPosition)
                    isDraggingPosition = false
                }
            }
        )
        .controlSize(.mini)
        .tint(.white)
    }

    private var timeLabels: some View {
        HStack {
            Text(formatTime(displayedPosition))
            Spacer()
            Text("-\(formatTime(max(0, duration - displayedPosition)))")
        }
        .font(.system(size: 10))
        .foregroundStyle(.white.opacity(0.62))
        .monospacedDigit()
    }

    private var transportView: some View {
        HStack(spacing: 24) {
            // Invisible mirror of the mode button on the right, so the
            // play/pause button sits exactly in the middle of the row.
            Image(systemName: modeIcon)
                .opacity(0)
                .accessibilityHidden(true)

            Button(action: onPrevious) {
                Image(systemName: "backward.fill")
            }
            .buttonStyle(.plain)

            Button(action: onTogglePlayPause) {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 24))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.space, modifiers: [])

            Button(action: onNext) {
                Image(systemName: "forward.fill")
            }
            .buttonStyle(.plain)

            Button(action: onCycleMode) {
                Image(systemName: modeIcon)
                    .foregroundStyle(playbackMode == .sequential ? .white.opacity(0.68) : .white)
            }
            .buttonStyle(.plain)
            .help(modeHelp)
        }
        .font(.system(size: 17))
        .frame(maxWidth: .infinity)
    }

    private var volumeView: some View {
        HStack(spacing: 8) {
            Image(systemName: volumeIcon)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.65))
                .frame(width: 18)

            Slider(
                value: Binding(
                    get: { isDraggingVolume ? dragVolumeValue : volume },
                    set: { newValue in
                        dragVolumeValue = newValue
                        isDraggingVolume = true
                    }
                ),
                in: 0...100,
                onEditingChanged: { editing in
                    if editing {
                        isDraggingVolume = true
                    } else {
                        onVolumeCommit(dragVolumeValue)
                        isDraggingVolume = false
                    }
                }
            )
            .controlSize(.mini)
            .tint(.white)
            .onChange(of: dragVolumeValue) { newValue in
                if isDraggingVolume {
                    onVolumeChange(newValue)
                }
            }
        }
    }

    // MARK: - Lyrics

    private var waitingForLyrics: Bool {
        if controller.isLoading { return true }
        guard let cacheKey else { return false }
        return controller.loadedKey != cacheKey
    }

    @ViewBuilder
    private var lyricsColumn: some View {
        if waitingForLyrics {
            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.small)
                Text("lyrics.loading")
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.66))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if document.lines.isEmpty {
            emptyState
        } else if document.isSynced {
            GeometryReader { geometry in
                ZStack(alignment: .topLeading) {
                    LyricsCanvasRepresentable(
                        document: document,
                        position: displayedPosition,
                        isPlaying: isPlaying,
                        onSeek: onSeek
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if isBeforeFirstLyric {
                        IntroDotsView(progress: introProgress, isPlaying: isPlaying)
                            .frame(height: 160, alignment: .leading)
                            .padding(.leading, lyricsLeadingInset(for: geometry.size.width))
                            .allowsHitTesting(false)
                            .transition(.opacity)
                    }
                }
            }
            .animation(.easeOut(duration: 0.25), value: isBeforeFirstLyric)
        } else {
            plainLyricsScrollView
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "quote.bubble")
                .font(.system(size: 34))
                .foregroundStyle(.white.opacity(0.42))

            Text(track == nil
                 ? String(localized: "player.notPlaying")
                 : String(localized: "lyrics.empty.title"))
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white)

            if track != nil {
                Text("lyrics.empty.hint")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.55))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 360)

                HStack(spacing: 8) {
                    Button("lyrics.import") { requestImport() }
                        .buttonStyle(.bordered)
                        .tint(.white)

                    Button("lyrics.paste") { isShowingPasteSheet = true }
                        .buttonStyle(.bordered)
                        .tint(.white)

                    Button("lyrics.reload") {
                        guard let track, let cacheKey else { return }
                        Task { await controller.reload(track: track, key: cacheKey) }
                    }
                    .buttonStyle(.bordered)
                    .tint(.white)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Match the AppKit canvas's horizontal inset so the intro dots start at
    /// the same left edge as the lyric text.
    private func lyricsLeadingInset(for width: CGFloat) -> CGFloat {
        min(64, max(20, width * 0.055))
    }

    private var plainLyricsScrollView: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                ForEach(Array(document.lines.enumerated()), id: \.offset) { _, line in
                    RubyTextLine(
                        text: line.text,
                        fontSize: 24,
                        weight: .semibold,
                        color: .white.opacity(0.78),
                        rubyColor: .white.opacity(0.52),
                        readingBelow: document.rubyPlacement == .readingLine
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.vertical, 80)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: - Import

    private func requestImport() {
        guard let track, let cacheKey else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = LyricsImportStore.allowedContentTypes
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.title = String(localized: "lyrics.import.title")
        panel.prompt = String(localized: "lyrics.import.confirm")
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                do {
                    try await controller.importLyrics(from: url, for: track, key: cacheKey)
                } catch {
                    importError = error.localizedDescription
                }
            }
        }
    }

    private func removeImportedLyrics() {
        guard let track, let cacheKey else { return }
        Task { await controller.removeImportedLyrics(for: track, key: cacheKey) }
    }

    private func importPastedLyrics(_ text: String) {
        guard let track, let cacheKey else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            importError = LyricsImportError.empty.localizedDescription
            return
        }
        let fileExtension = trimmed.hasPrefix("<") ? "ttml" : "lrc"
        do {
            try controller.importLyrics(
                text: text,
                fileExtension: fileExtension,
                for: track,
                key: cacheKey
            )
            isShowingPasteSheet = false
        } catch {
            isShowingPasteSheet = false
            importError = error.localizedDescription
        }
    }

    // MARK: - Helpers

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private var modeIcon: String {
        switch playbackMode {
        case .sequential, .loop: return "repeat"
        case .single:            return "repeat.1"
        case .shuffle:           return "shuffle"
        }
    }

    private var modeHelp: String {
        switch playbackMode {
        case .sequential: return String(localized: "player.mode.sequential")
        case .loop:       return String(localized: "player.mode.loop")
        case .single:     return String(localized: "player.mode.single")
        case .shuffle:    return String(localized: "player.mode.shuffle")
        }
    }

    private var volumeIcon: String {
        let value = isDraggingVolume ? dragVolumeValue : volume
        if value <= 0 { return "speaker.slash.fill" }
        if value < 33 { return "speaker.fill" }
        if value < 66 { return "speaker.wave.1.fill" }
        return "speaker.wave.2.fill"
    }
}

/// Apple Music's three-dot intro indicator shown before the first lyric.
private struct IntroDotsView: View {
    let progress: Double
    let isPlaying: Bool

    var body: some View {
        TimelineView(.animation(paused: !isPlaying)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            let active = min(2, Int(progress * 3))
            HStack(spacing: 18) {
                ForEach(0..<3, id: \.self) { index in
                    let isActive = index == active
                    Circle()
                        .fill(Color.white.opacity(isActive ? 1 : 0.28))
                        .frame(width: 15, height: 15)
                        .scaleEffect(isActive ? 1 + 0.18 * sin(time * 4) : 1)
                }
            }
            .frame(height: 33)
        }
    }
}


/// Paste raw LRC / TTML text as user lyrics.
struct LyricsPasteSheet: View {
    let onImport: (String) -> Void
    let onCancel: () -> Void

    @State private var text: String
    @FocusState private var isFocused: Bool

    init(
        initialText: String = "",
        onImport: @escaping (String) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.onImport = onImport
        self.onCancel = onCancel
        _text = State(initialValue: initialText)
    }

    private var trimmed: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("lyrics.paste.title")
                .font(.headline)

            Text("lyrics.paste.hint")
                .font(.caption)
                .foregroundStyle(.secondary)

            TextEditor(text: $text)
                .font(.system(size: 12, design: .monospaced))
                .frame(minHeight: 250)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.secondary.opacity(0.35), lineWidth: 1)
                )
                .focused($isFocused)

            Spacer(minLength: 0)

            HStack {
                Spacer()
                Button("common.cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)

                Button("lyrics.import.confirm") {
                    onImport(text)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(trimmed.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 580, height: 400)
        .onAppear { isFocused = true }
    }
}
