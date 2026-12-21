import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - 主视图
struct ContentView: View {
    @State private var nowPlayingID: String? = nil
    @State private var nowPlayingTitle: String? = nil
    @State private var nowPlayingArtist: String? = nil
    @State private var nowPlayingArtwork: NSImage? = nil
    @State private var isPlaying: Bool = false
    @State private var songs: [Song] = []
    @State private var isLoading = true
    /// 播放模式：顺序播放 / 列表循环 / 单曲循环 / 随机播放，由控制条上那一颗按钮循环切换
    @State private var playbackMode: PlaybackMode = .sequential

    /// 接管后的冷却截止时间。脚本是异步下发的，下一轮轮询可能还没看到效果而重复触发，
    /// 造成反复申请（实测出现同一首 0.07 秒内申请 5 次）。冷却可挡住这类重复。
    @State private var takeoverBlockedUntil: Date? = nil
    @State private var selectedItem: SidebarItem? = .songs
    /// 当前打开的 Elysia 歌单；nil 表示停在歌单列表
    @State private var openedPlaylist: Playlist? = nil
    /// 当前打开的专辑（按 ID 记，资料库刷新后仍能取到最新的曲目）；nil 表示停在专辑列表
    @State private var openedAlbumID: String? = nil
    /// 当前打开的歌手（按名字记，理由同上）；nil 表示停在歌手列表
    @State private var openedArtistID: String? = nil
    /// 歌单详情页是否正在编辑歌曲
    @State private var isEditingSongs = false
    /// 详情页是否在确认删除这个歌单
    @State private var isConfirmingDeletePlaylist = false
    /// 侧边栏搜索框的文字
    @State private var searchText = ""

    /// Apple Music 资料库的原始顺序，用于恢复默认排序
    @State private var librarySongs: [Song] = []
    /// 由资料库归并出来的专辑（含被屏蔽的），随「歌曲」列表一起更新
    @State private var albums: [Album] = []
    /// 由资料库归并出来的歌手（含被屏蔽的）
    @State private var artists: [Artist] = []
    /// 被屏蔽的专辑 id：不出现在「专辑」页，歌曲仍在「歌曲」页
    @State private var hiddenAlbumIDs: Set<String> = []
    /// 被屏蔽歌手的比较键：不出现在「歌手」页，歌曲仍在「歌曲」页
    @State private var hiddenArtistKeys: Set<String> = []
    /// 当前是否使用用户自定义排序
    @State private var isCustomOrder = false
    /// 随机播放表；nil 表示按列表顺序播放
    @State private var shuffleTable: ShuffleTable? = nil
    /// 建表时所在的列表。换了列表就要重建，保证「在歌单里随机播放」只在歌单内随机。
    @State private var shuffleScope: String? = nil
    /// 是否正在重新读取资料库
    @State private var isRefreshing = false
    /// 上次从 Apple Music 读取资料库的时间
    @State private var lastRefreshed: Date? = nil

    private let orderStore = SongOrderStore()
    private let albumSettings = AlbumSettingsStore()
    private let artistSettings = ArtistSettingsStore()

    @State private var position: Double = 0
    @State private var duration: Double = 0
    @State private var volume: Double = 50

    @State private var isDragging = false
    @State private var dragValue: Double = 0

    @State private var isDraggingVolume = false
    @State private var dragVolumeValue: Double = 0
    /// 用户设定、等待 Apple Music 跟上的音量（乐观值）
    @State private var pendingVolume: Double? = nil
    @State private var pendingVolumeSince: Date? = nil
    /// 上一次把音量下发给 Apple Music 的时间，用于限流
    @State private var lastVolumeApply: Date = .distantPast

    @State private var pendingSeekTarget: Double? = nil

    /// 用户按下播放/暂停后的乐观状态
    @State private var pendingPlayState: Bool? = nil
    /// 乐观状态的时间戳，用于超时回滚
    @State private var pendingPlayStateTime: Date? = nil

    /// 用户按下「上一首 / 下一首」或点选歌曲后，期望正在播放的那首歌。
    /// nowPlayingID 靠轮询更新（500ms 一次），连按「下一首」时会一直以同一个旧歌
    /// 为锚点，算出同一个目标，第二下看起来就没反应。这里把最近一次请求当作锚点。
    @State private var pendingSongID: String? = nil
    /// 上述请求的时间戳，用于超时放弃
    @State private var pendingSongIDTime: Date? = nil

    /// 已排定接管的曲目，以及应当接管下一首的时刻。
    /// 曲目开始时算一次，到点触发一次——不解读每次轮询的剩余时间，避免被滞后数据骗到。

    /// 连续两次观察到同一首才算「稳定曲目」，用来当锚点。
    ///
    /// 切歌过程中 Apple Music 处于过渡态：它会在几首之间来回报「当前曲目」（界面上
    /// 甚至同时给多首显示正在播放标识）。单次读数因此不可信，锚点会跟着乱跳，算出的
    /// 目标自然「毫无规律」。要求连续两轮一致，即可滤掉这种抖动。
    @State private var candidateTrackID: String? = nil
    @State private var stableTrackID: String? = nil

    /// 已经提示过使用须知的版本号。按版本记录，所以更新后还会再提示一次，日常启动不打扰。
    @AppStorage("promptedVersion") private var promptedVersion = ""
    @State private var isShowingWelcome = false

    /// 网络可达性：离线时只有已下载的曲目能播
    @StateObject private var network = NetworkMonitor()
    /// 当前歌曲的 Apple Music 缓存歌词
    @StateObject private var lyricsController = LyricsController()
    /// 是否显示 Apple Music 风格歌词页
    @State private var isShowingLyrics = false
    /// 点选了离线时播不了的曲目，弹出说明
    @State private var isShowingOfflineBlocked = false
    /// 歌曲右键菜单打开的编辑/导入窗口
    @State private var songRenameTarget: Song?
    @State private var songMetadataTarget: Song?
    @State private var songRemoveTarget: Song?
    @State private var lyricPasteTarget: Song?
    @State private var songActionError: String?
    /// 歌单内容变化后刷新右键菜单里的「加入歌单」
    @State private var playlistRevision = 0

    var body: some View {
        NavigationSplitView {
            SidebarView(selection: $selectedItem, searchText: $searchText)
        } detail: {
            detailView
        }
        .frame(minWidth: 800, minHeight: 600)
        // 首次安装或更新后提示一次使用须知
        .onAppear {
            isShowingWelcome = promptedVersion != AppVersion.current
            // 旧版本不限名字长度，先把历史遗留的超长歌单名收短再显示，免得排版卡住
            let shortened = PlaylistStore().shortenOverlongNames()
            if shortened > 0 {
                Diagnostics.log("已缩短 \(shortened) 个超长歌单名")
            }
        }
        .alert("welcome.title", isPresented: $isShowingWelcome) {
            Button("common.gotIt") {
                // 确认后才记录，避免弹窗未读就退出、下次不再提示
                promptedVersion = AppVersion.current
            }
            .keyboardShortcut(.defaultAction)
        } message: {
            Text("welcome.message")
        }
        // 离线时点了未下载的曲目：说明为什么播不了，只有一个「知道了」
        .alert("offline.blocked.title", isPresented: $isShowingOfflineBlocked) {
            Button("common.gotIt") {}
                .keyboardShortcut(.defaultAction)
        } message: {
            Text("offline.blocked.message")
        }
        .sheet(isPresented: $isShowingLyrics) {
            LyricsSheet(
                controller: lyricsController,
                track: lyricsTrack,
                cacheKey: lyricsCacheKey,
                artwork: nowPlayingArtwork,
                isPlaying: isPlaying,
                position: position,
                duration: duration,
                playbackMode: playbackMode,
                volume: volume,
                onPrevious: { playOffset(-1) },
                onNext: { playOffset(1) },
                onCycleMode: { cyclePlaybackMode() },
                onTogglePlayPause: { togglePlayPause() },
                onSeek: { seekFromUI($0) },
                onVolumeChange: { applyVolumeWhileDragging($0) },
                onVolumeCommit: { commitVolume($0) }
            )
        }
        .sheet(item: $songRenameTarget) { song in
            SongRenameSheet(
                song: song,
                onSave: { newName in
                    songRenameTarget = nil
                    MusicData.renameTrack(persistentID: song.id, to: newName) { ok in
                        if ok {
                            Diagnostics.log("重命名歌曲《\(song.title)》→《\(newName)》")
                            refreshLibrary()
                        } else {
                            songActionError = String(localized: "songs.action.failed")
                        }
                    }
                },
                onCancel: { songRenameTarget = nil }
            )
        }
        .sheet(item: $songMetadataTarget) { song in
            SongMetadataEditorSheet(
                song: song,
                onSave: { edit in
                    songMetadataTarget = nil
                    MusicData.updateTrackMetadata(
                        persistentID: song.id,
                        title: edit.trimmedTitle,
                        artist: edit.artist,
                        album: edit.album,
                        albumArtist: edit.albumArtist,
                        trackNumber: edit.parsedTrackNumber,
                        discNumber: edit.parsedDiscNumber
                    ) { ok in
                        if ok {
                            Diagnostics.log("编辑歌曲信息《\(song.title)》→《\(edit.trimmedTitle)》")
                            refreshLibrary()
                        } else {
                            songActionError = String(localized: "songs.action.failed")
                        }
                    }
                },
                onCancel: { songMetadataTarget = nil }
            )
        }
        .sheet(item: $lyricPasteTarget) { song in
            LyricsPasteSheet(
                onImport: { text in
                    importPastedLyrics(text, for: song)
                },
                onCancel: { lyricPasteTarget = nil }
            )
        }
        .alert(
            "songs.action.failed.title",
            isPresented: Binding(
                get: { songActionError != nil },
                set: { if !$0 { songActionError = nil } }
            )
        ) {
            Button("common.gotIt") { songActionError = nil }
                .keyboardShortcut(.defaultAction)
        } message: {
            Text(songActionError ?? "")
        }
        .confirmationDialog(
            "songs.remove.confirm.title",
            isPresented: Binding(
                get: { songRemoveTarget != nil },
                set: { if !$0 { songRemoveTarget = nil } }
            ),
            presenting: songRemoveTarget
        ) { song in
            Button("common.remove", role: .destructive) {
                songRemoveTarget = nil
                MusicData.removeTrack(persistentID: song.id) { ok in
                    if ok {
                        Diagnostics.log("从 Apple Music 资料库移除《\(song.title)》")
                        refreshLibrary()
                    } else {
                        songActionError = String(localized: "songs.remove.failed")
                    }
                }
            }
            Button("common.cancel", role: .cancel) {
                songRemoveTarget = nil
            }
        } message: { song in
            Text(String(format: String(localized: "songs.remove.confirm.message"), song.title))
        }
        .task(id: nowPlayingID) {
            await loadNowPlayingArtwork()
        }
        .task {
            Diagnostics.markSession()
            MusicData.forceSequentialPlayback()
            // 接管 F7/F8/F9，走与界面按钮完全相同的逻辑
            MediaKeys.install(
                onPrevious: { playOffset(-1) },
                onNext: { playOffset(1) },
                onTogglePlayPause: { togglePlayPause() }
            )
            await loadSongs()
            let v = await MusicData.fetchVolume()
            await MainActor.run { self.volume = v }
            await startPolling()
        }
        // 在 Apple Music 里增删歌曲后，切回 Elysia 立即重新读取，新歌直接出现在
        // 它在资料库中的位置，不必等到下次启动
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshLibrary()
        }

        // 换到别的栏目时退出歌单与专辑，回来看到的是列表而不是上次进去的那个
        .onChange(of: selectedItem) { _ in
            openedPlaylist = nil
            openedAlbumID = nil
            openedArtistID = nil
        }

        // 换到别的列表（歌曲 / 歌单 / 专辑 / 歌手）后按新列表重排随机表，
        // 这样在歌单里随机播放就只在这张歌单内随机，不会串到资料库的其他曲目
        .onChange(of: listScope) { _ in
            syncShuffleTableScope()
        }
    }

    // MARK: - 侧边栏栏目对应的详情内容
    @ViewBuilder
    private var detailView: some View {
        switch selectedItem {
        case .settings:
            SettingsView(
                songCount: songs.count,
                isCustomOrder: isCustomOrder,
                isRefreshing: isRefreshing,
                lastRefreshed: lastRefreshed,
                onResetOrder: resetOrder,
                onRefresh: refreshLibrary
            )
        case .songs, nil:
            playerView
        case .playlists:
            // 列表**常驻**（只是隐藏），进入歌单时不销毁它。
            // 这样退出歌单时滚动位置由系统自己保留，是像素级的，不需要任何偏移计算。
            ZStack {
                PlaylistsView(songs: songs, onOpen: { openedPlaylist = $0 })
                    .opacity(openedPlaylist == nil ? 1 : 0)
                    .allowsHitTesting(openedPlaylist == nil)
                if openedPlaylist != nil {
                    playlistDetailView
                }
            }
        case .albums:
            // 与歌单一处同理：专辑列表常驻，退出专辑时滚动位置天然保持
            ZStack {
                AlbumsView(
                    albums: albums,
                    hiddenIDs: hiddenAlbumIDs,
                    searchText: searchText,
                    onOpen: { openedAlbumID = $0.id },
                    onRename: renameAlbums,
                    onHide: hideAlbums,
                    onRestore: restoreAlbums,
                    onRestoreAll: restoreAllAlbums,
                    onConvert: convertAlbumsToPlaylists
                )
                .opacity(openedAlbum == nil ? 1 : 0)
                .allowsHitTesting(openedAlbum == nil)

                if openedAlbum != nil {
                    albumDetailView
                }
            }
        case .artists:
            // 与前两处同理：歌手列表常驻，退出歌手时滚动位置天然保持
            ZStack {
                ArtistsView(
                    artists: artists,
                    hiddenKeys: hiddenArtistKeys,
                    searchText: searchText,
                    onOpen: { openedArtistID = $0.id },
                    onHide: hideArtists,
                    onUnhide: unhideArtists,
                    onUnhideAll: unhideAllArtists
                )
                .opacity(openedArtist == nil ? 1 : 0)
                .allowsHitTesting(openedArtist == nil)

                if openedArtist != nil {
                    artistDetailView
                }
            }
        case .start:
            ComingSoonView(item: selectedItem ?? .songs)
        case .about:
            AboutView()
        }
    }

    private var playerView: some View {
        VStack(spacing: 0) {
            controlBar
            Divider()
            songList(
                displayed: visibleSongs,
                // 搜索结果只是原列表的视图，拖动会打乱真实顺序，因此搜索时禁用
                isReorderEnabled: !isSearching,
                onReorder: persistOrder
            )
        }
    }

    /// 进入某个歌单后的详情页。
    ///
    /// 与「歌曲」页用同一个控制条和同一个歌曲列表，因此样式与操作完全一致；区别只有
    /// 列表来源，以及顶部多一条返回。
    private var playlistDetailView: some View {
        VStack(spacing: 0) {
            playlistDetailBar
            Divider()
            controlBar
            Divider()
            songList(
                displayed: visibleSongs,
                // 歌单内也能拖动排序，拖完写回歌单本身（不碰资料库顺序）
                isReorderEnabled: !isSearching,
                onReorder: persistPlaylistOrder
            )
        }
    }

    /// 歌单详情顶部：返回歌单（⌘[）+ 当前歌单名
    private var playlistDetailBar: some View {
        HStack(spacing: 0) {
            Button {
                openedPlaylist = nil
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                    Text("playlists.back")
                    Text("⌘[").foregroundColor(Color.blue.opacity(0.55))
                }
                .foregroundColor(.blue)
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.blue, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .keyboardShortcut("[", modifiers: .command)

            // 一个文字的宽度
            Text("字").font(.body).hidden()

            Text(openedPlaylist?.name ?? "")
                .font(.title3)
                .foregroundColor(.primary)
                // 名字再长也只占一行：否则详情页顶部会被撑开，按钮被挤走
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer()

            Button { isEditingSongs = true } label: {
                HStack(spacing: 4) {
                    Text("playlists.edit").foregroundColor(.blue)
                    Text("⌘E").foregroundColor(Color.blue.opacity(0.55))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.blue, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .keyboardShortcut("e", modifiers: .command)

            // 一个文字的宽度
            Text("字").font(.body).hidden()

            Button { isConfirmingDeletePlaylist = true } label: {
                HStack(spacing: 4) {
                    Text("playlists.delete")
                    Text("⌘D")
                }
                .foregroundColor(.red)
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.red, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .keyboardShortcut("d", modifiers: .command)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .sheet(isPresented: $isEditingSongs) { editSongsSheet }
        .confirmationDialog(
            "playlists.delete.confirm.title",
            isPresented: $isConfirmingDeletePlaylist,
            presenting: openedPlaylist
        ) { playlist in
            Button("playlists.delete", role: .destructive) { deleteOpenedPlaylist(playlist) }
            Button("common.cancel", role: .cancel) {}
        } message: { playlist in
            Text(deletePlaylistMessage(for: playlist))
        }
    }

    private func deleteOpenedPlaylist(_ playlist: Playlist) {
        PlaylistStore().delete(id: playlist.id)
        Diagnostics.log("删除歌单《\(playlist.name)》")
        openedPlaylist = nil
    }

    /// 重新归并专辑：套用 Elysia 里的改名，并记下哪些被屏蔽。
    ///
    /// 专辑列表与详情的名字、屏蔽状态都来自这一处，改完名或屏蔽之后调用它即可。
    private func reloadAlbums() {
        let settings = albumSettings.settings
        albums = AlbumLibrary.albums(from: songs, renamed: settings.renamed)
        hiddenAlbumIDs = Set(settings.hidden)
        // 正在看的专辑可能刚被屏蔽或已从资料库里消失，此时退回列表
        if let openedAlbumID, albums.first(where: { $0.id == openedAlbumID }).map({ hiddenAlbumIDs.contains($0.id) }) ?? true {
            self.openedAlbumID = nil
        }
        reloadArtists()
    }

    /// 重新归并歌手并记下屏蔽状态。
    ///
    /// 与专辑一样只有这一处口径：列表、详情、屏蔽状态都从它来。
    private func reloadArtists() {
        artists = ArtistLibrary.artists(from: songs)
        hiddenArtistKeys = artistSettings.hiddenKeys
        // 正在看的歌手可能刚被屏蔽或已从资料库里消失，此时退回列表
        if let openedArtistID {
            let stillThere = artists.contains { $0.id == openedArtistID }
                && !hiddenArtistKeys.contains(ArtistLibrary.comparisonKey(openedArtistID))
            if !stillThere { self.openedArtistID = nil }
        }
    }

    private func hideArtists(_ names: [String]) {
        artistSettings.hide(names)
        reloadArtists()
    }

    private func unhideArtists(_ names: [String]) {
        artistSettings.unhide(names)
        reloadArtists()
    }

    private func unhideAllArtists() {
        artistSettings.unhideAll()
        reloadArtists()
    }

    private func renameAlbums(_ changes: [(id: String, original: String, name: String)]) {
        albumSettings.rename(changes)
        reloadAlbums()
    }

    private func hideAlbums(_ ids: [String]) {
        albumSettings.hide(ids)
        reloadAlbums()
    }

    private func restoreAlbums(_ ids: [String]) {
        albumSettings.show(ids)
        reloadAlbums()
    }

    private func restoreAllAlbums() {
        albumSettings.showAll()
        reloadAlbums()
    }

    /// 专辑转歌单：每张专辑生成一个同名歌单，曲目与顺序都和这张专辑一致。
    ///
    /// 批量转换时是一张专辑一个歌单，而不是合成一个大歌单——转换该是可预期的，
    /// 「把这三张各自变成歌单」比「把三张混成一个」更接近点按时的意图。
    /// 名字与已有歌单重名时自动接上序号，转换不会因为重名而失败。
    private func convertAlbumsToPlaylists(_ albums: [Album]) {
        let store = PlaylistStore()
        var created: [String] = []
        for album in albums {
            let ids = album.songs.map(\.id)
            guard !ids.isEmpty else { continue }
            guard let playlist = store.createUnique(name: album.title, songIDs: ids) else {
                Diagnostics.log("专辑《\(album.title)》转歌单失败")
                continue
            }
            created.append(playlist.name)
        }
        if !created.isEmpty {
            Diagnostics.log("已转为歌单：\(created.map { "《\($0)》" }.joined(separator: "、"))")
        }
    }

    /// 当前打开的专辑。按 ID 从最新的分组结果里取，资料库刷新后曲目跟着更新。
    private var openedAlbum: Album? {
        guard let openedAlbumID else { return nil }
        return albums.first { $0.id == openedAlbumID }
    }

    /// 当前打开的歌手。按名字从最新的分组结果里取，资料库刷新后曲目跟着更新。
    private var openedArtist: Artist? {
        guard let openedArtistID else { return nil }
        return artists.first { $0.id == openedArtistID }
    }

    /// 进入某位歌手后的详情页。
    ///
    /// 与专辑详情页同一个控制条、同一个歌曲列表：「上一首 / 下一首」按这位歌手的曲目
    /// 顺序走。顺序就是资料库里的先后，因此不提供拖动排序。
    private var artistDetailView: some View {
        VStack(spacing: 0) {
            artistDetailBar
            Divider()
            controlBar
            Divider()
            songList(
                displayed: visibleSongs,
                isReorderEnabled: false,
                onReorder: { _ in }
            )
        }
    }

    /// 歌手详情顶部：返回歌手（⌘[）+ 歌手名 + 曲目数
    private var artistDetailBar: some View {
        HStack(spacing: 0) {
            Button {
                openedArtistID = nil
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                    Text("artists.back")
                    Text("⌘[").foregroundColor(Color.blue.opacity(0.55))
                }
                .foregroundColor(.blue)
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.blue, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .keyboardShortcut("[", modifiers: .command)

            // 一个文字的宽度
            Text("字").font(.body).hidden()

            Text(openedArtist?.name ?? "")
                .font(.title3)
                .foregroundColor(.primary)
                .lineLimit(1)
                .truncationMode(.tail)

            if let count = openedArtist?.songs.count {
                Text(String(format: songCountFormat, count))
                    .font(.callout)
                    .foregroundColor(.secondary)
                    .padding(.leading, 8)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var songCountFormat: String {
        Bundle.main.localizedString(forKey: "artists.songCount", value: nil, table: nil)
    }

    /// 进入某张专辑后的详情页。
    ///
    /// 与「歌单」详情页同一个控制条、同一个歌曲列表：播放、进度条、媒体键都一样，
    /// 「上一首 / 下一首」也按这张专辑的顺序走。专辑顺序由 Apple Music 的碟号、曲目号
    /// 决定，因此这里不提供拖动排序。
    private var albumDetailView: some View {
        VStack(spacing: 0) {
            albumDetailBar
            Divider()
            controlBar
            Divider()
            songList(
                displayed: visibleSongs,
                isReorderEnabled: false,
                onReorder: { _ in }
            )
        }
    }

    /// 专辑详情顶部：返回专辑（⌘[）+ 专辑名 + 歌手
    private var albumDetailBar: some View {
        HStack(spacing: 0) {
            Button {
                openedAlbumID = nil
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                    Text("albums.back")
                    Text("⌘[").foregroundColor(Color.blue.opacity(0.55))
                }
                .foregroundColor(.blue)
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.blue, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .keyboardShortcut("[", modifiers: .command)

            // 一个文字的宽度
            Text("字").font(.body).hidden()

            Text(openedAlbum?.title ?? "")
                .font(.title3)
                .foregroundColor(.primary)
                .lineLimit(1)
                .truncationMode(.tail)

            if let artist = openedAlbum?.artist, !artist.isEmpty {
                Text(artist)
                    .font(.callout)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.leading, 8)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func deletePlaylistMessage(for playlist: Playlist) -> String {
        let format = Bundle.main.localizedString(
            forKey: "playlists.delete.confirm.message", value: nil, table: nil
        )
        return String(format: format, playlist.name)
    }

    /// 编辑歌曲：与新建歌单同一个窗口，只是名字与已有曲目都已经填好。
    @ViewBuilder
    private var editSongsSheet: some View {
        if let playlist = openedPlaylist {
            PlaylistSheet(
                titleKey: "playlists.edit.title",
                songs: songs,
                initialName: playlist.name,
                initialOrder: playlist.songIDs,
                nameExists: { PlaylistStore().contains(name: $0, excluding: playlist.id) },
                onConfirm: { name, songIDs in
                    isEditingSongs = false
                    guard let updated = PlaylistStore().update(id: playlist.id, name: name, songIDs: songIDs) else { return }
                    Diagnostics.log("编辑歌单《\(updated.name)》，共 \(songIDs.count) 首")
                    // 详情页读的是这份值拷贝，改完要换掉，否则界面还显示旧的曲目
                    openedPlaylist = updated
                },
                onCancel: { isEditingSongs = false }
            )
        }
    }

    /// 当前播放曲目用于匹配 Apple Music 缓存歌词的元数据。
    private var lyricsTrack: LyricsTrack? {
        guard let id = nowPlayingID else { return nil }
        let song = songs.first { $0.id == id }
        let title = (song?.title ?? nowPlayingTitle ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let artist = (song?.artist ?? nowPlayingArtist ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return LyricsTrack(
            id: id,
            title: title,
            artist: artist,
            album: song?.album ?? "",
            duration: duration
        )
    }

    /// 歌词查找键：曲目或元数据/时长到位后重新匹配。
    private var lyricsCacheKey: String? {
        guard let id = nowPlayingID, let lyricsTrack else { return nil }
        return "\(id)|\(lyricsTrack.title)|\(lyricsTrack.artist)|\(Int(lyricsTrack.duration.rounded()))"
    }

    private func seekFromUI(_ seconds: Double) {
        MusicData.seek(to: seconds)
        // 关键：立刻把显示值也移到目标。否则松手瞬间 isDragging 变 false，
        // 显示值切回尚未更新的 position（旧位置），滑块先弹回去，等下一次
        // 轮询（最长 0.5s）才跳回来——看起来就是「跳一下」。
        position = seconds
        pendingSeekTarget = seconds
    }

    /// 播放控制条。两个页面共用，保证操作与样式一致。
    private var controlBar: some View {
        PlayerControlBar(
            isPlaying: isPlaying,
            mode: playbackMode,
            title: nowPlayingTitle,
            artist: nowPlayingArtist,
            artwork: nowPlayingArtwork,
            position: $position,
            duration: duration,
            isDragging: $isDragging,
            dragValue: $dragValue,
            volume: $volume,
            isDraggingVolume: $isDraggingVolume,
            dragVolumeValue: $dragVolumeValue,
            onPrevious: { playOffset(-1) },
            onNext: { playOffset(1) },
            onCycleMode: { cyclePlaybackMode() },
            onTogglePlayPause: { togglePlayPause() },
            onSeek: seekFromUI,
            onVolumeChange: { newVolume in
                applyVolumeWhileDragging(newVolume)
            },
            onVolumeCommit: { newVolume in
                commitVolume(newVolume)
            },
            onShowLyrics: { isShowingLyrics = true }
        )
    }

    private func songList(
        displayed: [Song],
        isReorderEnabled: Bool,
        onReorder: @escaping ([Song]) -> Void
    ) -> some View {
        SongListView(
            songs: displayed,
            isLoading: isLoading,
            nowPlayingID: nowPlayingID,
            isPlaying: isPlaying,
            isOnline: network.isOnline,
            isReorderEnabled: isReorderEnabled,
            isSearching: isSearching,
            onPlay: playFromList,
            onReorder: onReorder,
            playlists: songMenuPlaylists,
            onTogglePlaylist: togglePlaylist,
            onImportLyrics: requestImportLyrics,
            onPasteLyrics: { lyricPasteTarget = $0 },
            onRemoveLyrics: removeImportedLyrics,
            onRename: { songRenameTarget = $0 },
            onEditMetadata: { songMetadataTarget = $0 },
            onChangeCover: chooseCover,
            onShowInFinder: showInFinder,
            onRemoveFromLibrary: { songRemoveTarget = $0 }
        )
    }

    private var songMenuPlaylists: [Playlist] {
        _ = playlistRevision
        return PlaylistStore().all
    }

    private func togglePlaylist(_ song: Song, _ playlist: Playlist) {
        let store = PlaylistStore()
        let ids: [String]
        if playlist.songIDs.contains(song.id) {
            ids = playlist.songIDs.filter { $0 != song.id }
        } else {
            ids = playlist.songIDs + [song.id]
        }
        guard let updated = store.update(id: playlist.id, name: playlist.name, songIDs: ids) else {
            return
        }
        playlistRevision += 1
        Diagnostics.log("歌单《\(updated.name)》\(ids.contains(song.id) ? "加入" : "移除")《\(song.title)》")
    }

    private func requestImportLyrics(for song: Song) {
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
            do {
                let parsed = try LyricsImportStore.importFile(at: url, for: song.id)
                Diagnostics.log("导入歌词《\(song.title)》：\(parsed.lines.count) 行")
            } catch {
                songActionError = error.localizedDescription
            }
        }
    }

    private func importPastedLyrics(_ text: String, for song: Song) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            lyricPasteTarget = nil
            songActionError = LyricsImportError.empty.localizedDescription
            return
        }
        let fileExtension = trimmed.hasPrefix("<") ? "ttml" : "lrc"
        do {
            let parsed = try LyricsImportStore.importText(
                text,
                fileExtension: fileExtension,
                for: song.id
            )
            Diagnostics.log("粘贴歌词《\(song.title)》：\(parsed.lines.count) 行")
            lyricPasteTarget = nil
        } catch {
            lyricPasteTarget = nil
            songActionError = error.localizedDescription
        }
    }

    private func removeImportedLyrics(for song: Song) {
        LyricsImportStore.remove(for: song.id)
        Diagnostics.log("移除用户导入歌词《\(song.title)》")
    }

    private func chooseCover(for song: Song) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .tiff, .heic, .image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.title = String(localized: "songs.cover.chooseTitle")
        panel.prompt = String(localized: "playlists.confirm")
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            MusicData.setTrackArtwork(persistentID: song.id, imageURL: url) { ok in
                if ok {
                    Diagnostics.log("更换封面《\(song.title)》")
                    refreshLibrary()
                } else {
                    songActionError = String(localized: "songs.cover.failed")
                }
            }
        }
    }

    private func showInFinder(for song: Song) {
        MusicData.revealInFinder(persistentID: song.id) { ok in
            if !ok {
                songActionError = String(localized: "songs.showInFinder.failed")
            }
        }
    }

    /// 把这次读库的结果写进日志：曲目数、位置范围、按自定义顺序补位的新歌、
    /// 以及被自动跳过的坏条目（表现为位置空缺）。
    private func logLibraryRead(_ fetched: [Song], seconds: TimeInterval) {
        let positions = fetched.map(\.libraryPosition).filter { $0 > 0 }.sorted()
        var text = "读取资料库 \(fetched.count) 首，位置 \(positions.first ?? 0)..\(positions.last ?? 0)"
        text += String(format: "，用时 %.2f 秒", seconds)
        text += "；其中 \(fetched.filter { !$0.isDownloaded }.count) 首未下载（离线时播不了）"
        if let saved = orderStore.savedIDs {
            text += "；其中 \(fetched.filter { !saved.contains($0.id) }.count) 首不在自定义顺序里，已插回资料库中的位置"
        }
        if !hiddenAlbumIDs.isEmpty || !albumSettings.settings.renamed.isEmpty {
            text += "；专辑 \(albums.count) 张，其中 \(hiddenAlbumIDs.count) 张被屏蔽、\(albumSettings.settings.renamed.count) 张改过名"
        }
        if let highest = positions.last {
            let present = Set(positions)
            let gaps = (1...highest).filter { !present.contains($0) }
            if !gaps.isEmpty {
                text += "；位置 \(gaps.map(String.init).joined(separator: "、")) 的条目在资料库里读不出来，已自动跳过"
            }
        }
        Diagnostics.log(text)
    }

    /// 从 Apple Music 读取资料库，并套用已保存的顺序。
    ///
    /// 刚启动的那一次 Music 常常还没准备好，脚本会返回空列表。列表本来就是空的时候
    /// 不能就这么算了——否则界面一片空白，只能自己切一次窗口才恢复。这里自动重试
    /// 几次，间隔逐次拉长。
    private func loadSongs(attempt: Int = 1) async {
        let started = Date()
        let fetched = await Task.detached(priority: .userInitiated) {
            MusicData.fetchAllSongs()
        }.value
        let readSeconds = Date().timeIntervalSince(started)
        await MainActor.run {
            // 没读成（Music 正忙等）：保留原来的列表，否则界面会突然空掉，
            // 正在播的歌也对不上。下一次刷新（切回 Elysia 时）会再试。
            guard let fetched else {
                if self.songs.isEmpty, attempt < 4 {
                    Diagnostics.log("这次没读到资料库，\(attempt) 秒后重试第 \(attempt + 1) 次")
                    self.isLoading = true
                    self.isRefreshing = false
                    Task {
                        try? await Task.sleep(nanoseconds: UInt64(attempt) * 1_500_000_000)
                        await self.loadSongs(attempt: attempt + 1)
                    }
                    return
                }
                Diagnostics.log("这次没读到资料库，保留原列表（\(self.songs.count) 首）")
                self.isLoading = false
                self.isRefreshing = false
                return
            }
            self.librarySongs = fetched
            self.songs = orderStore.apply(to: fetched)
            self.reloadAlbums()
            self.isCustomOrder = orderStore.isCustomized
            self.isLoading = false
            self.isRefreshing = false
            self.lastRefreshed = Date()
            Diagnostics.dumpList(self.songs)
            self.logLibraryRead(fetched, seconds: readSeconds)
        }
    }

    /// 载入在播歌曲的封面（歌曲变化时触发）
    private func loadNowPlayingArtwork() async {
        guard let id = nowPlayingID else {
            await MainActor.run { nowPlayingArtwork = nil }
            return
        }
        let image = await MusicData.fetchArtwork(persistentID: id)
        await MainActor.run { nowPlayingArtwork = image }
    }

    /// 拖动音量条时持续下发，但做限流：每次下发都是一次 AppleScript 调用，
    /// 不加限流会堆积在串行队列里，反而更卡。末尾值由 commitVolume 保证。
    private func applyVolumeWhileDragging(_ newValue: Double) {
        // 界面立即跟随，避免依赖轮询
        volume = newValue
        pendingVolume = newValue
        if pendingVolumeSince == nil { pendingVolumeSince = Date() }

        let now = Date()
        guard now.timeIntervalSince(lastVolumeApply) > 0.08 else { return }
        lastVolumeApply = now
        MusicData.setVolume(newValue)
    }

    /// 松手时下发最终值
    private func commitVolume(_ newValue: Double) {
        // 关键：同时更新显示值。否则松手后 isDraggingVolume 变 false，
        // 滑块会读到尚未刷新的轮询值，先弹回旧位置再跳回来。
        volume = newValue
        pendingVolume = newValue
        pendingVolumeSince = Date()
        lastVolumeApply = Date()
        MusicData.setVolume(newValue)
    }

    /// 重新读取资料库，用于用户在 Apple Music 中增删歌曲之后
    private func refreshLibrary() {
        guard !isRefreshing, !isLoading else { return }
        isRefreshing = true
        Task { await loadSongs() }
    }

    private func startPolling() async {
        var tick = 0
        while !Task.isCancelled {
            let fetchStart = Date()
            let status = await MusicData.fetchPlayerStatus()
            let fetchSeconds = Date().timeIntervalSince(fetchStart)

            var newVolume: Double? = nil
            if tick % 4 == 0 {
                newVolume = await MusicData.fetchVolume()
            }
            tick += 1

            // 常规间隔轮询，临近曲末时贴着截止时刻醒
            var nextSleep: TimeInterval = TrackEnd.base

            await MainActor.run {
                // 在本轮改动 nowPlayingID 之前先判断曲目是否变了
                let trackChanged = status.persistentID != self.nowPlayingID

                // 曲目变了，但不是 Elysia 刚请求的那一首 —— 说明是外部改的
                // （Apple Music 自己的队列、或在 Music 窗口里的操作）。
                // 这类换曲 Elysia 无从阻止，但必须能看出来，否则「跳错歌」只能靠猜。
                if trackChanged, let newID = status.persistentID {
                    if self.pendingSongID == newID {
                        // 自己请求的，随后会清掉 pendingSongID
                    } else if let pending = self.pendingSongID {
                        Diagnostics.log("外部换曲：Elysia 请求的是 \(rowLabel(of: pending)) \(name(of: pending))，实际变为 \(rowLabel(of: newID)) \(name(of: newID))")
                    } else {
                        Diagnostics.log("外部换曲：变为 \(rowLabel(of: newID)) \(name(of: newID))（Elysia 未请求换曲）")
                    }
                }

                self.nowPlayingID = status.persistentID
                self.nowPlayingTitle = status.title
                self.nowPlayingArtist = status.artist

                // 把曲目发布给系统：认领「正在播放」位置后，F7/F8/F9 才会路由到 Elysia
                MediaKeys.update(
                    title: status.title,
                    artist: status.artist,
                    duration: status.duration,
                    position: status.position,
                    isPlaying: status.isPlaying
                )

                // 换曲会让 Apple Music 重新成为「正在播放」的 app（见 reclaimNowPlaying），
                // 媒体键随之改路由到它；这里把位置抢回来
                if trackChanged, status.persistentID != nil {
                    MediaKeys.reclaimNowPlaying()
                }

                // 用户请求的目标一旦被 Apple Music 采纳，锚点就完成使命；迟迟等不到
                // 则超时放弃，免得锚点永久停在一首已被跳过的歌上。
                if let pending = self.pendingSongID {
                    if status.persistentID == pending {
                        self.pendingSongID = nil
                        self.pendingSongIDTime = nil
                    } else if let t = self.pendingSongIDTime, Date().timeIntervalSince(t) > 2.0 {
                        self.pendingSongID = nil
                        self.pendingSongIDTime = nil
                    }
                }

                // 处理乐观播放/暂停状态
                if let expected = self.pendingPlayState {
                    if status.isPlaying == expected {
                        // Apple Music 跟上了
                        self.isPlaying = status.isPlaying
                        self.pendingPlayState = nil
                        self.pendingPlayStateTime = nil
                    } else {
                        // 还没跟上。检查是否超时
                        if let t = self.pendingPlayStateTime, Date().timeIntervalSince(t) > 1.0 {
                            // 超时了，回滚
                            self.isPlaying = status.isPlaying
                            self.pendingPlayState = nil
                            self.pendingPlayStateTime = nil
                        } else {
                            // 还在等待，保持乐观状态
                            self.isPlaying = expected
                        }
                    }
                } else {
                    self.isPlaying = status.isPlaying
                }

                // 已请求换曲、Music 还没跟上时，轮询报的仍是上一首的进度。
                // 此时进度条必须先显示 0，否则会被旧值顶回去。
                let awaitingSwitch = self.pendingSongID != nil && status.persistentID != self.pendingSongID

                switch PositionSync.resolve(
                    dragging: self.isDragging,
                    awaitingSwitch: awaitingSwitch,
                    trackChanged: trackChanged,
                    pendingSeek: self.pendingSeekTarget,
                    reported: status.position
                ) {
                case .dragging:
                    break
                case .reset:
                    self.position = 0
                case .useReported(let value):
                    self.position = value
                    self.pendingSeekTarget = nil
                case .keepPending(let target):
                    self.position = target
                }
                self.duration = status.duration

                // 音量：优先显示用户设定值，直到 Apple Music 跟上或超时
                if let v = newVolume {
                    let elapsed = self.pendingVolumeSince.map { Date().timeIntervalSince($0) } ?? 0
                    switch VolumeSync.resolve(
                        pending: self.pendingVolume,
                        reported: v,
                        dragging: self.isDraggingVolume,
                        elapsed: elapsed
                    ) {
                    case .keepPending:
                        self.volume = self.pendingVolume ?? v
                    case .acceptReported(let value), .useReported(let value):
                        self.pendingVolume = nil
                        self.pendingVolumeSince = nil
                        self.volume = value
                    case .noChange:
                        break
                    }
                }

                // 曲目结束时接管，按 Elysia 自己的顺序申请下一首。
                //
                // 连续两轮观察到同一首才认可为「稳定曲目」，用作「下一首」的锚点。
                // 切歌时 Music 会在几首之间来回报当前曲目，单次读数可能是过渡态。
                if let id = status.persistentID {
                    if id == self.candidateTrackID {
                        if self.stableTrackID != id {
                            self.stableTrackID = id
                            Diagnostics.log("曲目稳定 = \(self.rowLabel(of: id)) \(self.name(of: id))")
                            // 再认领一次：Apple Music 换曲时的 停止→播放 可能比上一轮轮询晚到
                            MediaKeys.reclaimNowPlaying()
                        }
                    } else {
                        if self.stableTrackID != id {
                            Diagnostics.log("曲目候选 \(self.rowLabel(of: id)) \(self.name(of: id))（上一候选 \(self.candidateTrackID.map { self.name(of: $0) } ?? "无")），等下一轮确认")
                        }
                        self.candidateTrackID = id
                        // 曲目变了，之前确认过的稳定值已经过期，作废以免长期滞后一首
                        self.stableTrackID = nil
                    }
                }

                // 曲目结束时由 Elysia 接管（见 TrackEnd 的说明：Music 的循环对
                // `play <track>` 启动的播放全部失效，必须自己处理）。
                //
                // 每轮都按当前进度判断，而不是每首歌只算一次。进度会变：用户拖动进度条
                // 或跳转到别处之后，先前算出的时刻就过期了。每轮判断则始终对准。
                // 换曲 / 跳转在途时不动手：此刻读到的是旧位置，据此判断会误触发。
                let remaining = status.duration > 0 ? status.duration - status.position : nil
                let inFlight = self.pendingSongID != nil || self.pendingSeekTarget != nil
                let cooling = self.takeoverBlockedUntil.map { Date() < $0 } ?? false

                // 单曲循环不依赖歌单；列表循环 / 不循环必须能查到当前曲目才算得出下一首，
                // 因此歌单尚未读完时要明确跳过（并记录），否则会静默失效、被 Music 队列接走。
                let canAct = self.playbackMode == .single || self.activeSongs.contains { $0.id == status.persistentID }
                let due = TrackEnd.shouldTakeOver(remaining: remaining, isPlaying: status.isPlaying)
                if !inFlight, !cooling, let id = status.persistentID, canAct, due {
                    Diagnostics.log("曲末接管：\(self.rowLabel(of: id)) \(self.name(of: id)) 模式=\(self.playbackMode.rawValue) 剩余=\(String(format: "%.1f", remaining ?? -1))s")
                    self.takeoverBlockedUntil = Date().addingTimeInterval(2.0)
                    self.handleTrackEnded(id)
                } else if due {
                    // 到了该动手的时候却没动手：把原因记下来，免得只能靠猜
                    var why: [String] = []
                    if inFlight { why.append("有切歌/跳转在途") }
                    if cooling { why.append("冷却中") }
                    if !canAct { why.append(self.activeSongs.isEmpty ? "歌单还没读完" : "当前曲不在歌单里") }
                    Diagnostics.log("该接管却跳过：\(why.joined(separator: "、"))")
                }

                nextSleep = TrackEnd.sleepInterval(
                    remaining: remaining,
                    isPlaying: status.isPlaying,
                    fetchSeconds: fetchSeconds
                )
            }
            try? await Task.sleep(nanoseconds: TrackEnd.sleepNanoseconds(nextSleep))
        }
    }

    /// 用户在列表里点选某一首（双击行，或点行内的播放按钮）。
    ///
    /// 与自动接管、上一首/下一首分开：只有这里会替用户挡下「离线又没下载」的曲目并
    /// 给出说明。自动接管若也弹窗，切歌时会连续弹；「下一首」若也弹窗，连按就更糟。
    private func playFromList(_ id: String) {
        guard let song = activeSongs.first(where: { $0.id == id }) else { return }

        // 已经在播的这首：此时按钮是「暂停」，与能否离线播放无关，照旧放行
        if id == nowPlayingID { playSong(id); return }

        guard canPlay(song) else {
            Diagnostics.log("离线且未下载，未播放：\(song.positionText) 《\(song.title)》")
            isShowingOfflineBlocked = true
            return
        }
        playSong(id)
    }

    /// 这首歌当前能否播放。
    ///
    /// 联网时一律交给 Apple Music 决定——能否连通由它判断，界面不替用户下结论。
    /// 只有离线这一种确定的情况才拦截：此时未下载到本机的曲目必然播不了。
    private func canPlay(_ song: Song) -> Bool {
        network.isOnline || song.isDownloaded
    }

    /// 播放指定歌曲，并记下乐观锚点。
    ///
    /// 顺序一律以 Elysia 自己的列表为准（含用户拖拽后的自定义顺序），不使用
    /// Apple Music 的播放队列：一旦下发具体歌曲，后续「上一首 / 下一首」就都按
    /// Elysia 的列表推算，与拖拽排序保持一致。
    private func playSong(_ id: String) {
        Diagnostics.log("playSong 申请播放 \(rowLabel(of: id)) \(name(of: id))  id=\(id)")
        pendingSongID = id
        pendingSongIDTime = Date()
        // 进度条立刻归零，不等下一次轮询；同时丢弃属于上一首的跳转目标，
        // 否则它会继续按旧目标校正，新歌的进度条会停在旧位置。
        position = 0
        pendingSeekTarget = nil
        MusicData.playSong(persistentID: id)
    }

    /// 日志里显示歌名，便于人工核对（找不到就显示截断的 ID）
    private func name(of id: String) -> String {
        activeSongs.first { $0.id == id }.map { "《\($0.title)》" } ?? "id:\(id.prefix(8))"
    }

    /// 日志里用位置标识曲目。位置与界面左侧显示的编号、诊断清单里的编号完全一致。
    private func rowLabel(of id: String) -> String {
        activeSongs.first { $0.id == id }?.positionText ?? "不在歌单里"
    }

    /// 上一首 / 下一首。
    ///
    /// 锚点顺序：本次显式指定 → 上一次请求的歌 → **现场向 Apple Music 询问当前在播
    /// 哪首** → 轮询值。
    ///
    /// 中间那一步是关键。轮询最长滞后半秒，而 Apple Music 会在曲末自己顺着资料库
    /// 往下走，此时缓存的 nowPlayingID 已经过期，用它推算就会跳到错的那一首（甚至
    /// 往回跳）。所以按下的这一刻现问一次，确保锚点与 Music 的实际进度一致。
    private func playOffset(_ offset: Int, fromID: String? = nil) {
        guard !activeSongs.isEmpty else { return }

        if let anchorID = fromID ?? pendingSongID {
            advance(offset: offset, anchorID: anchorID)
            return
        }

        // 现场询问 Music 当前在播哪首：按下这一刻的真相，优先于滞后的轮询值
        Task {
            let live = await MusicData.fetchCurrentTrackID()
            await MainActor.run {
                // 等待期间若另一次按键已经申请了目标，就接着那个目标往后算。
                // 连按时两次查询会同时落在同一首上，各算一步会得到同一个目标，
                // 后一次等于白按——表现就是「按了两下只跳一首」。
                if fromID == nil, let pending = pendingSongID {
                    advance(offset: offset, anchorID: pending)
                    return
                }
                let polled = stableTrackID ?? nowPlayingID
                let anchor = SongAdvance.fallbackAnchor(live: live, polled: polled)
                Diagnostics.log("按下 \(offset > 0 ? "下一首" : "上一首")：现场查询 = \(live.map { name(of: $0) } ?? "空")；稳定曲目 = \(stableTrackID.map { name(of: $0) } ?? "空")")
                guard let anchor else {
                    // 两者都取不到（例如 AppleScript 偶发失败）时宁可不动作。
                    // 若把 nil 当锚点，索引推算会从列表两端开始，跳到第一首毫不相干的歌。
                    Diagnostics.log("按下 \(offset > 0 ? "下一首" : "上一首")：取不到当前曲目，不动作")
                    return
                }
                advance(offset: offset, anchorID: anchor)
            }
        }
    }

    /// 按锚点算出目标歌并申请播放。顺序一律以 Elysia 自己的列表为准
    /// （含用户拖拽后的自定义顺序），不使用 Apple Music 的播放队列。
    private func advance(offset: Int, anchorID: String?) {
        let anchorIndex: Int?
        if let id = anchorID {
            // 知道有歌在播、却不在 Elysia 的列表里（例如正在播 Apple Music 目录里的
            // 曲目而非资料库曲目），就无从推算。此时宁可不动作——SongAdvance 对「锚点
            // 未知」的处理是从列表两端开始，那会跳到第一首毫不相干的歌，正是「跳错歌
            // 又找不出规律」的另一个来源。
            guard let found = activeSongs.firstIndex(where: { $0.id == id }) else {
                Diagnostics.log("advance 放弃：锚点 \(name(of: id)) 不在 Elysia 列表里（共 \(activeSongs.count) 首）")
                return
            }
            anchorIndex = found
        } else {
            anchorIndex = nil
        }

        guard let targetIndex = SongAdvance.targetIndex(
            anchorIndex: anchorIndex,
            count: activeSongs.count,
            offset: offset,
            repeatAll: isListLooping
        ) else {
            Diagnostics.log("advance 放弃：锚点 \(anchorIndex.map { "第\($0 + 1)行" } ?? "无") offset=\(offset) 不产生目标")
            return
        }

        let anchorText = anchorID.map { "\(rowLabel(of: $0)) \(name(of: $0))" } ?? "无"
        let target = activeSongs[targetIndex]
        Diagnostics.log("advance offset=\(offset) 锚点 \(anchorText) -> 目标 \(rowLabel(of: target.id)) 《\(target.title)》")
        playSong(activeSongs[targetIndex].id)
    }

    /// 列表是否首尾相接：列表循环与随机播放都算（随机播放播到表尾也回到表头）
    private var isListLooping: Bool {
        playbackMode == .loop || playbackMode == .shuffle
    }

    /// 模式按钮：顺序播放 → 列表循环 → 单曲循环 → 随机播放 → 顺序播放
    private func cyclePlaybackMode() {
        let all = PlaybackMode.allCases
        let next = all[(all.firstIndex(of: playbackMode)! + 1) % all.count]
        setPlaybackMode(next)
    }

    /// 切换播放模式。进随机播放时给当前列表排一张随机表（见 ShuffleTable），
    /// 离开时把表丢掉；再次进入会重新排一次。界面列表始终按 `orderedSongs` 显示。
    private func setPlaybackMode(_ mode: PlaybackMode) {
        let previous = playbackMode
        playbackMode = mode

        if mode == .shuffle {
            let table = ShuffleOrder.makeTable(from: orderedSongs)
            shuffleTable = table
            shuffleScope = listScope
            Diagnostics.log("随机播放：\(listScopeName)共 \(table.ids.count) 首，种子 \(table.seed)")
        } else if let table = shuffleTable {
            shuffleTable = nil
            shuffleScope = nil
            Diagnostics.log("关闭随机播放：\(listScopeName)恢复列表顺序，随机表已清除（原表共 \(table.ids.count) 首）")
        }
        Diagnostics.log("点击模式按钮：\(previous.rawValue) -> \(playbackMode.rawValue)")
    }

    /// 曲末接管：按当前模式决定下一步。
    ///
    /// 单曲循环用「把播放头绕回开头」（`play` 同一首是空操作，不会重新开始）；
    /// 列表循环与随机播放申请目标曲目（随机播放按随机表走，表尾回到表头）；
    /// 顺序播放只往后一格，到列表末尾就停下。
    private func handleTrackEnded(_ id: String) {
        switch playbackMode {
        case .single:
            // 单曲循环不需要歌单，因此启动后资料库尚未读完时也能正常工作
            MusicData.restartCurrentTrack()
        case .loop, .shuffle:
            playOffset(1, fromID: id)
        case .sequential:
            guard let index = activeSongs.firstIndex(where: { $0.id == id }) else { return }
            if index + 1 < activeSongs.count {
                playSong(activeSongs[index + 1].id)
            } else {
                MusicData.pause()
            }
        }
    }

    /// 播放 / 暂停（按钮与空格键共用）
    private func togglePlayPause() {
        let newState = !isPlaying
        isPlaying = newState
        pendingPlayState = newState
        pendingPlayStateTime = Date()
        MusicData.togglePlayPause()
    }

    /// 当前是否在搜索
    private var isSearching: Bool { SongSearch.isActive(searchText) }

    /// 当前详情页的曲目，按 Elysia 自己的顺序（不含随机播放）。
    ///
    /// 列表显示、搜索、编号都以它为准。未开随机播放时它也就是播放顺序；开随机播放时
    /// 界面仍显示它，播放另行套随机表（见 `activeSongs`）。歌单里对不上资料库的曲目
    /// （已被删除、或读不出属性的坏条目）在这里就被丢掉，编号因此始终连续。专辑的曲目
    /// 也按 ID 从当前资料库里取，标题、下载状态跟着刷新。
    private var orderedSongs: [Song] {
        if let artist = openedArtist {
            let index = Song.index(songs)
            return artist.songs.compactMap { index[$0.id] }
        }
        if let album = openedAlbum {
            let index = Song.index(songs)
            return album.songs.compactMap { index[$0.id] }
        }
        guard let playlist = openedPlaylist else { return songs }
        return playlist.resolvedSongs(in: Song.index(songs))
    }

    /// 播放实际使用的顺序：随机播放开启时套用随机表，否则就是 `orderedSongs`。
    ///
    /// 只给播放逻辑用（上一首 / 下一首、曲末接管、日志里的曲名），界面显示的仍是
    /// `orderedSongs`——随机表只留在程序里，用户看到的列表不跟着变。
    private var activeSongs: [Song] {
        guard let shuffleTable else { return orderedSongs }
        return shuffleTable.apply(to: orderedSongs)
    }

    /// 当前列表的身份：歌曲页、某个歌单、某张专辑或某位歌手。
    ///
    /// 随机表按它区分：换列表就重排，因此在歌单里随机播放只在歌单内随机。
    private var listScope: String {
        if let artist = openedArtist { return "artist:" + artist.id }
        if let album = openedAlbum { return "album:" + album.id }
        if let playlist = openedPlaylist { return "playlist:" + playlist.id.uuidString }
        return "songs"
    }

    /// 日志里给当前列表起的名字
    private var listScopeName: String {
        if let artist = openedArtist { return "歌手《\(artist.name)》" }
        if let album = openedAlbum { return "专辑《\(album.title)》" }
        if let playlist = openedPlaylist { return "歌单《\(playlist.name)》" }
        return "歌曲页"
    }

    /// 换了列表（歌曲 / 歌单 / 专辑 / 歌手）就按新列表重排一张表。
    ///
    /// 只重建表，不动正在播放的曲目：随机播放只是重新决定顺序，不该打断播放。
    private func syncShuffleTableScope() {
        guard playbackMode == .shuffle, listScope != shuffleScope else { return }
        let table = ShuffleOrder.makeTable(from: orderedSongs)
        shuffleTable = table
        shuffleScope = listScope
        Diagnostics.log("随机播放：换到\(listScopeName)，重新排表共 \(table.ids.count) 首，种子 \(table.seed)")
    }

    /// 列表实际显示的歌曲：始终是 `orderedSongs` 的顺序（随机播放不改界面），
    /// 搜索时再筛一遍。随机表只在程序内部决定播放的先后。
    private var visibleSongs: [Song] {
        SongSearch.filter(orderedSongs, query: searchText)
    }

    /// 拖动排序后保存新的顺序
    private func persistOrder(_ ordered: [Song]) {
        songs = ordered
        reloadAlbums()
        orderStore.save(ordered)
        isCustomOrder = true
    }

    /// 歌单内拖动排序：写回歌单本身，资料库顺序不受影响。
    ///
    /// 拖动时列表显示的就是歌单的全部曲目（搜索时已禁用拖动），所以这里拿到的顺序就是
    /// 歌单的新顺序。第一首变了，歌单列表里的封面也会跟着换。
    private func persistPlaylistOrder(_ ordered: [Song]) {
        guard let playlist = openedPlaylist else { return }
        let ids = ordered.map(\.id)
        guard let updated = PlaylistStore().update(id: playlist.id, name: playlist.name, songIDs: ids) else { return }
        Diagnostics.log("调整歌单《\(updated.name)》的顺序，共 \(ids.count) 首")
        openedPlaylist = updated
    }

    /// 恢复 Apple Music 资料库的原始顺序
    private func resetOrder() {
        orderStore.reset()
        songs = librarySongs
        reloadAlbums()
        isCustomOrder = false
    }
}

#Preview {
    ContentView()
}
