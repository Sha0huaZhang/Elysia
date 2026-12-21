import SwiftUI
import AppKit

// MARK: - 歌曲列表
struct SongListView: View {
    let songs: [Song]
    let isLoading: Bool
    let nowPlayingID: String?
    let isPlaying: Bool
    /// 当前是否联网。离线时未下载的曲目播不了，列表里标灰
    let isOnline: Bool
    let isReorderEnabled: Bool
    let isSearching: Bool
    let onPlay: (String) -> Void
    let onReorder: ([Song]) -> Void
    let playlists: [Playlist]
    let onTogglePlaylist: (Song, Playlist) -> Void
    let onImportLyrics: (Song) -> Void
    let onPasteLyrics: (Song) -> Void
    let onRemoveLyrics: (Song) -> Void
    let onRename: (Song) -> Void
    let onShowInFinder: (Song) -> Void
    let onRemoveFromLibrary: (Song) -> Void

    /// 正在拖动的歌曲 ID
    @State private var draggingID: String? = nil
    /// 按下时鼠标在行内的垂直偏移（全局坐标）
    @State private var dragGrabOffsetY: CGFloat? = nil
    /// 鼠标当前的全局 Y，卡片据此跟随
    @State private var dragPointerY: CGFloat? = nil
    /// 拖动中卡片的封面
    @State private var draggedArtwork: NSImage? = nil
    /// 各行在全局坐标系中的位置，用于计算中心线
    ///
    /// 用引用类型而不是 @State 的字典：滚动时每一帧都会更新它，走 @State 就等于
    /// 每一帧都把整个列表重新渲染一遍——一千多首时滑动会明显发滞。
    @State private var rowFrames = RowFrames()
    /// 封面预取：最近出现过的行，以及正在跑的预取任务。
    /// 同样用引用类型——滚动时每一步都在变，走 @State 会不停重绘。
    @State private var prefetch = PrefetchState()
    /// 当前悬停在哪一行。只认一个 id：各行自己记状态时，指针快速扫过会有两行
    /// 同时认为自己被悬停（退出事件可能丢失），高亮就叠在一起。
    @State private var hoveredID: String? = nil
    /// 拖动到边缘时的自动滚动
    @State private var autoScrollTask: Task<Void, Never>? = nil
    @State private var autoScrollDirection = 0

    var body: some View {
        Group {
            if isLoading {
                ProgressView("songs.loading")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if songs.isEmpty, isSearching {
                VStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.largeTitle)
                        .foregroundColor(.secondary)
                    Text("songs.noMatch.title").foregroundColor(.secondary)
                    Text("songs.noMatch.hint")
                        .font(.caption).foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if songs.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "music.note.list")
                        .font(.largeTitle)
                        .foregroundColor(.secondary)
                    Text("songs.empty.title").foregroundColor(.secondary)
                    Text("songs.empty.hint")
                        .font(.caption).foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                songList
            }
        }
    }

    private var songList: some View {
        GeometryReader { container in
            ZStack(alignment: .topLeading) {
                ScrollViewReader { proxy in
                    // 用 ScrollView + LazyVStack 而不是 List：LazyVStack 真正只创建看得见
                    // 的那几行，List 在 macOS 上会把上千行一起排版——一千七百多首时，
                    // 每次滚动都要重排整张列表，CPU 直接打满、界面几乎是冻住的。
                    ScrollView {
                        LazyVStack(spacing: 0) {
                        ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                            SongRowView(
                                song: song,
                                isPlaying: song.id == nowPlayingID && isPlaying,
                                isPlayable: isOnline || song.isDownloaded,
                                isDragging: draggingID == song.id,
                                isHovered: hoveredID == song.id,
                                isReorderEnabled: isReorderEnabled,
                                playlists: playlists,
                                onPlay: onPlay,
                                onTogglePlaylist: onTogglePlaylist,
                                onImportLyrics: onImportLyrics,
                                onPasteLyrics: onPasteLyrics,
                                onRemoveLyrics: onRemoveLyrics,
                                onRename: onRename,
                                onShowInFinder: onShowInFinder,
                                onRemoveFromLibrary: onRemoveFromLibrary,
                                onHoverChanged: { hovering in
                                    if hovering {
                                        hoveredID = song.id
                                    } else if hoveredID == song.id {
                                        hoveredID = nil
                                    }
                                },
                                onDragChanged: { pointerY, startY, artwork in
                                    if draggingID != song.id {
                                        draggingID = song.id
                                        draggedArtwork = artwork
                                        dragGrabOffsetY = SongReorder.grabOffset(
                                            pointerStartY: startY,
                                            rowMinY: rowFrames.values[song.id]?.minY ?? startY
                                        )
                                    }
                                    dragPointerY = pointerY
                                    updateAutoScroll(pointerY: pointerY, container: container, proxy: proxy)
                                },
                                onDragEnded: { pointerY, startY in
                                    stopAutoScroll()
                                    finishDrag(of: song, translation: pointerY - startY)
                                }
                            )
                            .id(song.id)
                            // 这一行进入过可视区：按它的位置安排封面预取
                            .onAppear { noteVisible(index) }

                            Divider().opacity(0.45)
                        }
                        }
                        .padding(.vertical, 2)
                    }
                    .onPreferenceChange(RowFrameKey.self) { rowFrames.values = $0 }
                }

                if let id = draggingID, let frame = rowFrames.values[id],
                   let song = songs.first(where: { $0.id == id }),
                   let pointerY = dragPointerY, let grabOffset = dragGrabOffsetY {
                    SongDragCard(song: song, artwork: draggedArtwork)
                        .frame(width: frame.width, height: frame.height)
                        // 由鼠标全局坐标直接定位，不使用测量帧，避免坐标系偏差带来的固定错位
                        .offset(y: SongReorder.dragCardTop(
                            pointerY: pointerY,
                            grabOffsetY: grabOffset,
                            containerMinY: container.frame(in: .global).minY
                        ))
                        .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: 拖动到边缘时自动滚动

    /// 指针进入上下边缘带就开始滚动，离开则停下。方向不变时不重启，避免反复建任务。
    private func updateAutoScroll(
        pointerY: CGFloat,
        container: GeometryProxy,
        proxy: ScrollViewProxy
    ) {
        let rect = container.frame(in: .global)
        let direction = EdgeScroll.direction(pointerY: pointerY, container: rect)
        guard direction != 0 else {
            stopAutoScroll()
            return
        }
        guard direction != autoScrollDirection else { return }
        startAutoScroll(direction: direction, container: rect, proxy: proxy)
    }

    /// 每步滚一行，循环到指针离开边缘或已经到头。
    ///
    /// 一次滚一行而不是跳一段：行位置是由滚动的结果测出来的，跳太远会撞上还没更新的
    /// 帧，滚动就失去节奏。80 毫秒一步接近系统自带的滚动速度。
    private func startAutoScroll(direction: Int, container: CGRect, proxy: ScrollViewProxy) {
        stopAutoScroll()
        autoScrollDirection = direction
        autoScrollTask = Task { @MainActor in
            while !Task.isCancelled {
                let frames = songs.map { rowFrames.values[$0.id] }
                guard let index = EdgeScroll.targetRow(
                    frames: frames, container: container, direction: direction
                ) else { break }

                withAnimation(.linear(duration: 0.08)) {
                    proxy.scrollTo(songs[index].id, anchor: direction < 0 ? .top : .bottom)
                }
                try? await Task.sleep(nanoseconds: 80_000_000)
            }
            autoScrollDirection = 0
        }
    }

    /// 某一行进入可视区：记下位置，稍后为它上下各 100 首预取封面。
    ///
    /// 等 300 毫秒再动手：滚动中行会一个接一个出现，每出现一行就发一批查询毫无意义，
    /// 停下来之后按最终停住的位置取一次就够了。窗口是上下各 100 首，共 200 首，
    /// 相当于可视区上下各四五屏，快速拖动时也不会看到灰底。
    private func noteVisible(_ index: Int) {
        prefetch.lastIndex = index
        prefetch.task?.cancel()
        prefetch.task = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled, let centre = prefetch.lastIndex else { return }

            await MusicData.prefetchArtwork(for: songs, centre: centre)
        }
    }

    private func stopAutoScroll() {
        autoScrollTask?.cancel()
        autoScrollTask = nil
        autoScrollDirection = 0
    }

    /// 落点对应的插槽：按拖动卡片的中心线判断
    private func targetSlot(for translation: CGFloat, frame: CGRect, index: Int) -> Int {
        let centreY = frame.midY + translation
        // 行高一致，未拖动时第 i 行的中心线可由拖动行的中心线推算
        let centres = songs.indices.map { frame.midY + CGFloat($0 - index) * frame.height }
        return SongReorder.slot(forDraggedCentreY: centreY, rowCentres: centres)
    }

    private func finishDrag(of song: Song, translation: CGFloat) {
        defer {
            draggingID = nil
            dragGrabOffsetY = nil
            dragPointerY = nil
            draggedArtwork = nil
        }

        guard let frame = rowFrames.values[song.id],
              let index = songs.firstIndex(where: { $0.id == song.id }) else { return }
        let slot = targetSlot(for: translation, frame: frame, index: index)
        let reordered = SongReorder.moving(song.id, toSlot: slot, in: songs)
        guard reordered != songs else { return }

        withAnimation(.easeInOut(duration: 0.15)) {
            onReorder(reordered)
        }
    }
}

/// 各行的位置。故意用引用类型：更新它不该触发视图重绘（见 `SongListView.rowFrames`）。
final class RowFrames {
    var values: [String: CGRect] = [:]
}

/// 封面预取的状态。同样是引用类型：滚动时每一步都在更新，不能触发重绘。
final class PrefetchState {
    var task: Task<Void, Never>?
    var lastIndex: Int?
}

/// 报告单行在列表坐标系中的位置
private struct RowFrameKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

// MARK: - 拖动时跟随鼠标的卡片
struct SongDragCard: View {
    let song: Song
    let artwork: NSImage?

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let artwork {
                    Image(nsImage: artwork)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.gray.opacity(0.3))
                }
            }
            .frame(width: 40, height: 40)
            .clipShape(RoundedRectangle(cornerRadius: 4))

            VStack(alignment: .leading, spacing: 2) {
                Text(song.title)
                    .font(.body)
                    .fontWeight(.semibold)
                    // 单行截断：标签里出现超长标题时，行高不会被撑成几屏
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(song.artist)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        // 拖动卡片浮在列表之上：macOS 26+ 用液态玻璃，旧系统仍是原来的毛玻璃
        .glassSurface(in: RoundedRectangle(cornerRadius: 6), fallback: .regularMaterial)
        .shadow(color: .black.opacity(0.18), radius: 8, y: 2)
    }
}

// MARK: - 拖动重排手势
//
// 只在启用重排时把拖动手势挂上去。
//
// 不能图省事写成 simultaneousGesture(..., including: .none) 来「关掉」拖动：
// 被屏蔽的手势依然留在视图树里参与命中测试，会把同一行的双击吃掉，症状就是
// 搜索时双击歌名不播放。整段不挂手势，双击才回得来。
private struct ReorderDragModifier: ViewModifier {
    let enabled: Bool
    let onChanged: (CGFloat, CGFloat) -> Void
    let onEnded: (CGFloat, CGFloat) -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content.simultaneousGesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .global)
                    .onChanged { onChanged($0.location.y, $0.startLocation.y) }
                    .onEnded { onEnded($0.location.y, $0.startLocation.y) }
            )
        } else {
            content
        }
    }
}

// MARK: - 单行歌曲视图
struct SongRowView: View {
    let song: Song
    let isPlaying: Bool
    /// 当前能否播放。离线且未下载时为 false，文字标灰提示播不了
    let isPlayable: Bool
    let isDragging: Bool
    /// 指针是否停在这一行，由列表统一判定（见 SongListView.hoveredID）
    let isHovered: Bool
    let isReorderEnabled: Bool
    let playlists: [Playlist]
    let onPlay: (String) -> Void
    let onTogglePlaylist: (Song, Playlist) -> Void
    let onImportLyrics: (Song) -> Void
    let onPasteLyrics: (Song) -> Void
    let onRemoveLyrics: (Song) -> Void
    let onRename: (Song) -> Void
    let onShowInFinder: (Song) -> Void
    let onRemoveFromLibrary: (Song) -> Void
    let onHoverChanged: (Bool) -> Void
    let onDragChanged: (CGFloat, CGFloat, NSImage?) -> Void
    let onDragEnded: (CGFloat, CGFloat) -> Void

    @State private var artworkImage: NSImage? = nil
    @State private var hoverClearTask: DispatchWorkItem?

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let image = artworkImage {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.gray.opacity(0.3))
                }
            }
            .frame(width: 40, height: 40)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(isPlaying ? Color.red : Color.clear, lineWidth: 2)
            )
            .task {
                await loadArtwork()
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(song.title)
                    .font(.body)
                    .fontWeight(isPlaying ? .bold : .regular)
                    .foregroundColor(isPlaying ? .red : (isPlayable ? .primary : .secondary))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(song.artist)
                    .font(.caption)
                    .foregroundColor(isPlayable ? .secondary : Color.secondary.opacity(0.6))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer()

            if isHovered, !isDragging {
                Button(action: {
                    Diagnostics.log("行内播放按钮：\(song.positionText) 《\(song.title)》")
                    onPlay(song.id)
                }) {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.title2)
                        .frame(width: 36, height: 36)
                }
                // 保持无边框的三角号：不加玻璃、也不用 .glass 按钮样式——那两种都会
                // 给按钮加上内边距，悬停时把行撑高，整个列表跟着上下跳。
                .buttonStyle(.plain)
                .contentShape(Rectangle())
            }
        }
        .padding(.vertical, 4)
        // 先记内容区的位置（不含左右留白），拖动卡片仍按内容宽度画
        .background(
            GeometryReader { geo in
                Color.clear.preference(
                    key: RowFrameKey.self,
                    value: [song.id: geo.frame(in: .global)]
                )
            }
        )
        // 左右留白进到行内部：高亮背景才能一直铺到窗口两边，不留白边
        .padding(.horizontal, 12)
        .contentShape(Rectangle())
        // 悬停高亮：整行垫一层玻璃（旧系统是淡色底）。用 background 而不是叠加
        // 一块视图，行高与布局都不受影响。
        .background {
            HoverGlassBackground(
                isActive: isHovered && !isDragging,
                shape: RoundedRectangle(cornerRadius: 6)
            )
        }
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .opacity(isDragging ? 0.25 : 1)
        .onHover { hovering in
            hoverClearTask?.cancel()
            if hovering {
                onHoverChanged(true)
            } else {
                // Keep the row state steady while the pointer crosses into the
                // context menu or its submenu; otherwise re-rendering the row
                // closes the menu before “Paste Lyrics” can be clicked.
                let task = DispatchWorkItem { onHoverChanged(false) }
                hoverClearTask = task
                DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: task)
            }
        }
        .onDisappear { hoverClearTask?.cancel() }
        .onTapGesture(count: 2) {
            Diagnostics.log("双击行：\(song.positionText) 《\(song.title)》")
            onPlay(song.id)
        }
        .contextMenu {
            Button("common.play") {
                onPlay(song.id)
            }

            Menu("lyrics.menu.add") {
                Button("lyrics.menu.import") {
                    onImportLyrics(song)
                }
                Button("lyrics.menu.paste") {
                    onPasteLyrics(song)
                }
                if LyricsImportStore.hasImport(for: song.id) {
                    Divider()
                    Button("lyrics.removeImport", role: .destructive) {
                        onRemoveLyrics(song)
                    }
                }
            }

            Button("common.rename") {
                onRename(song)
            }

            if !playlists.isEmpty {
                Menu("common.addToPlaylist") {
                    ForEach(playlists) { playlist in
                        Toggle(
                            playlist.name,
                            isOn: Binding(
                                get: { playlist.songIDs.contains(song.id) },
                                set: { _ in onTogglePlaylist(song, playlist) }
                            )
                        )
                    }
                }
            }

            Button("common.showInFinder") {
                onShowInFinder(song)
            }

            Divider()
            Button("common.remove", role: .destructive) {
                onRemoveFromLibrary(song)
            }
        }
        // 拖动与双击播放共存，互不抢占；搜索时不挂手势（原因见 ReorderDragModifier）
        .modifier(
            ReorderDragModifier(
                enabled: isReorderEnabled,
                onChanged: { onDragChanged($0, $1, artworkImage) },
                onEnded: onDragEnded
            )
        )
    }

    private func loadArtwork() async {
        guard artworkImage == nil else { return }
        let image = await MusicData.artwork(for: song.artworkKey, persistentID: song.id)
        guard !Task.isCancelled else { return }
        await MainActor.run {
            self.artworkImage = image
        }
    }
}
