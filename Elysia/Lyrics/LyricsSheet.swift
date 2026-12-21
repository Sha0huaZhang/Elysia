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

    private var document: LyricsDocument { controller.document }

    private var displayedPosition: Double {
        isDraggingPosition ? dragPosition : position
    }

    private var currentIndex: Int? {
        guard document.isSynced else { return nil }
        if let index = document.lineIndex(at: displayedPosition) {
            return index
        }
        // Before the first lyric starts (instrumental intro), keep the first
        // line in focus instead of showing a page of equally dim text.
        return document.lines.isEmpty ? nil : 0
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
        .frame(width: 1040, height: 660)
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

            progressView
            transportView
            volumeView
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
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

    private var progressView: some View {
        VStack(spacing: 4) {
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

            HStack {
                Text(formatTime(displayedPosition))
                Spacer()
                Text("-\(formatTime(max(0, duration - displayedPosition)))")
            }
            .font(.system(size: 10))
            .foregroundStyle(.white.opacity(0.62))
            .monospacedDigit()
        }
    }

    private var transportView: some View {
        HStack(spacing: 24) {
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
        } else {
            lyricsScrollView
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

                Button("lyrics.reload") {
                    guard let track, let cacheKey else { return }
                    Task { await controller.reload(track: track, key: cacheKey) }
                }
                .buttonStyle(.bordered)
                .tint(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var lyricsScrollView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 28) {
                    ForEach(Array(document.lines.enumerated()), id: \.offset) { index, line in
                        lyricRow(index: index, line: line)
                            .id(index)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if document.isSynced {
                                    onSeek(line.time)
                                }
                            }
                    }
                }
                .padding(.vertical, 150)
                .padding(.trailing, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .onAppear {
                scroll(proxy, to: currentIndex, animated: false)
            }
            .onChange(of: currentIndex) { newValue in
                scroll(proxy, to: newValue, animated: true)
            }
            .onChange(of: cacheKey) { _ in
                scroll(proxy, to: currentIndex, animated: false)
            }
        }
    }

    @ViewBuilder
    private func lyricRow(index: Int, line: LyricLine) -> some View {
        let isCurrent = index == currentIndex
        let primaryText = normalizedLyricText(line.text)
        let transliteration = visibleSubtitle(line.transliteration, excluding: [primaryText])
        let translation = visibleSubtitle(
            line.translation,
            excluding: [primaryText] + [transliteration].compactMap { $0.map(normalizedLyricText) }
        )

        VStack(alignment: .leading, spacing: 6) {
            if isCurrent, document.hasKaraoke {
                CurrentLyricLineView(
                    line: line,
                    basePosition: position,
                    isPlaying: isPlaying
                )
            } else {
                Text(line.text)
                    .font(.system(
                        size: isCurrent ? 30 : 25,
                        weight: isCurrent ? .bold : .semibold
                    ))
                    .foregroundStyle(isCurrent ? Color.white : Color.white.opacity(0.52))
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let transliteration {
                Text(transliteration)
                    .font(.system(size: isCurrent ? 17 : 15, weight: .semibold))
                    .foregroundStyle(isCurrent ? Color.white.opacity(0.9) : Color.white.opacity(0.46))
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let translation {
                Text(translation)
                    .font(.system(size: isCurrent ? 17 : 15))
                    .foregroundStyle(isCurrent ? Color.white.opacity(0.82) : Color.white.opacity(0.4))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func visibleSubtitle(_ value: String?, excluding matches: [String]) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = normalizedLyricText(trimmed)
        guard !matches.contains(normalized) else { return nil }
        return trimmed
    }

    private func normalizedLyricText(_ value: String) -> String {
        value.components(separatedBy: .whitespacesAndNewlines).joined()
    }

    private func scroll(
        _ proxy: ScrollViewProxy,
        to index: Int?,
        animated: Bool
    ) {
        guard let index, document.lines.indices.contains(index) else { return }
        if animated {
            withAnimation(.easeInOut(duration: 0.35)) {
                proxy.scrollTo(index, anchor: .center)
            }
        } else {
            proxy.scrollTo(index, anchor: .center)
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

/// The currently sung line, interpolating the 500 ms playback samples to keep
/// word highlighting smooth between polls.
private struct CurrentLyricLineView: View {
    let line: LyricLine
    let basePosition: Double
    let isPlaying: Bool

    @State private var anchorPosition: Double
    @State private var anchorTime: CFTimeInterval
    @State private var previousIsPlaying: Bool

    init(line: LyricLine, basePosition: Double, isPlaying: Bool) {
        self.line = line
        self.basePosition = basePosition
        self.isPlaying = isPlaying
        _anchorPosition = State(initialValue: basePosition)
        _anchorTime = State(initialValue: CACurrentMediaTime())
        _previousIsPlaying = State(initialValue: isPlaying)
    }

    var body: some View {
        TimelineView(.animation(paused: !isPlaying)) { _ in
            let now = CACurrentMediaTime()
            let currentPosition = anchorPosition + (isPlaying ? max(0, now - anchorTime) : 0)

            Text(KaraokeRenderer.attributed(
                line: line,
                position: currentPosition,
                fontSize: 30,
                fontWeight: .bold,
                sungColor: .white,
                activeColor: .white,
                upcomingColor: Color.white.opacity(0.55)
            ))
            .fixedSize(horizontal: false, vertical: true)
        }
        .onChange(of: basePosition) { newValue in
            let now = CACurrentMediaTime()
            let predicted = anchorPosition + (isPlaying ? max(0, now - anchorTime) : 0)
            if !isPlaying || abs(newValue - predicted) > 0.75 {
                anchorPosition = newValue
            } else {
                // A small correction avoids a visible step every polling tick.
                anchorPosition = predicted + (newValue - predicted) * 0.15
            }
            anchorTime = now
        }
        .onChange(of: isPlaying) { newValue in
            let now = CACurrentMediaTime()
            if previousIsPlaying {
                anchorPosition += max(0, now - anchorTime)
            }
            anchorTime = now
            previousIsPlaying = newValue
        }
    }
}
