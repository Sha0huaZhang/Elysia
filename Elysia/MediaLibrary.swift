import Foundation
import MediaPlayer
import UIKit

// MARK: - 音乐数据访问（iOS：MediaPlayer 框架）
//
// iOS 上没有 AppleScript，不能像 macOS 那样驱动「音乐」App。这一侧改用 Apple 官方的
// MediaPlayer：`MPMediaLibrary` 读曲库，`MPMusicPlayerController` 控播放。
//
// 刻意让类型名与函数名和 macOS 的 `MusicData` 完全一致——上层（ContentView、各列表页）
// 一行都不用改，只是把「哪一份实现参与编译」交给平台决定。
//
// 与 macOS 的几处本质差别：
//   * 没有 `index`，资料库位置用查询顺序代替（只用于日志与清单）
//   * 已下载状态用 `isCloudItem`，不必再逐首读文件位置
//   * 系统会主动推送换歌与状态变化，不需要 500ms 轮询
//   * 不能设系统音量（`MPVolumeView` 交给界面，见 PlayerControlBar）
#if os(iOS)
enum MusicData {

    private static let player = MPMusicPlayerController.applicationQueuePlayer
    private static let queue = DispatchQueue(label: "org.macwave.elysia.media", qos: .userInitiated)

    // MARK: 读曲库

    /// 当前授权状态
    static var authorizationStatus: MPMediaLibraryAuthorizationStatus {
        MPMediaLibrary.authorizationStatus()
    }

    static func requestAuthorization() async -> MPMediaLibraryAuthorizationStatus {
        await withCheckedContinuation { continuation in
            MPMediaLibrary.requestAuthorization { continuation.resume(returning: $0) }
        }
    }

    /// 从资料库读出全部曲目，按查询顺序。
    ///
    /// 返回 nil 表示还没拿到授权；此时界面应提示去授权，而不是显示「没有歌曲」。
    static func fetchAllSongs() -> [Song]? {
        guard MPMediaLibrary.authorizationStatus() == .authorized else { return nil }

        let items = MPMediaQuery.songs().items ?? []
        var songs: [Song] = []
        songs.reserveCapacity(items.count)
        for (index, item) in items.enumerated() {
            songs.append(Song(
                id: identifier(of: item),
                title: item.title ?? "",
                artist: item.artist ?? "",
                // 没有 index 属性，用查询顺序；只用于日志与清单
                libraryPosition: index + 1,
                // 云端曲目没下载到本机；取代 macOS 上逐首读 location 的做法
                isDownloaded: !item.isCloudItem,
                album: item.albumTitle ?? "",
                albumArtist: item.albumArtist ?? "",
                discNumber: item.discNumber,
                // MediaPlayer 里曲目号叫 albumTrackNumber
                trackNumber: item.albumTrackNumber
            ))
        }
        return songs
    }

    /// 与 macOS 一致：16 位大写十六进制，这样两边存下的 ID 可以直接对照
    static func identifier(of item: MPMediaItem) -> String {
        String(format: "%016llX", item.persistentID)
    }

    // MARK: 播放

    /// 把「要播放的顺序」交给系统队列。
    ///
    /// Elysia 的核心价值是顺序由自己决定，而 `applicationQueuePlayer` 的队列完全由 App
    /// 设置，正好对得上：上层每次进入某页（歌曲 / 歌单 / 专辑 / 歌手）把它当时的列表交来，
    /// 之后「下一首」与自动续播都按这个顺序走。
    static func prepareQueue(_ ids: [String], startingAt id: String? = nil) {
        pendingQueue = ids
        if let id { pendingStartID = id }
    }

    private static var pendingQueue: [String] = []
    private static var pendingStartID: String?

    /// 播放指定曲目（对应 macOS 上 `play theTrack`）
    static func playSong(persistentID: String) {
        let ids = pendingQueue.isEmpty ? [persistentID] : pendingQueue
        guard let start = ids.firstIndex(of: persistentID) else {
            playItems([persistentID].compactMap(mediaItem(for:)))
            return
        }
        // 从这一首开始把剩下的顺序一并交给系统，于是曲末自动续播也是 Elysia 的顺序
        let slice = Array(ids[start...])
        playItems(slice.compactMap(mediaItem(for:)))
    }

    private static func playItems(_ items: [MPMediaItem]) {
        guard !items.isEmpty else { return }
        player.setQueue(with: MPMediaItemCollection(items: items))
        player.prepareToPlay()
        player.play()
        Diagnostics.log("iOS 队列 \(items.count) 首，开始播放")
    }

    /// 按 persistentID 找 `MPMediaItem`。资料库几千首时逐个线性查找太慢，用缓存。
    private static var itemCache: [String: MPMediaItem] = [:]
    private static var itemCacheBuilt = false

    private static func mediaItem(for id: String) -> MPMediaItem? {
        if let cached = itemCache[id] { return cached }
        if !itemCacheBuilt {
            itemCacheBuilt = true
            for item in MPMediaQuery.songs().items ?? [] {
                itemCache[identifier(of: item)] = item
            }
        }
        return itemCache[id]
    }

    // MARK: 播放控制

    static func togglePlayPause() {
        if player.playbackState == .playing {
            player.pause()
        } else {
            player.play()
        }
    }

    static func pause() {
        player.pause()
    }

    static func seek(to seconds: Double) {
        player.currentPlaybackTime = seconds
    }

    static func restartCurrentTrack() {
        player.currentPlaybackTime = 0
    }

    /// macOS 上用来关掉「音乐」App 自己的顺序播放；iOS 的队列本就是 App 自己的，无需处理
    static func forceSequentialPlayback() {}

    // MARK: 播放状态

    static func fetchPlayerStatus() async -> PlayerStatus {
        let item = player.nowPlayingItem
        let state = player.playbackState
        return PlayerStatus(
            persistentID: item.map { identifier(of: $0) },
            isPlaying: state == .playing,
            isStopped: state == .stopped,
            position: player.currentPlaybackTime,
            duration: item?.playbackDuration ?? 0,
            title: item?.title,
            artist: item?.artist,
            repeatRaw: repeatRaw(from: player.repeatMode)
        )
    }

    private static func repeatRaw(from mode: MPMusicRepeatMode) -> String {
        switch mode {
        case .one: return "one"
        case .all: return "all"
        default:   return "off"
        }
    }

    static func fetchCurrentTrackID() async -> String? {
        player.nowPlayingItem.map { identifier(of: $0) }
    }

    /// 设置播放模式（对应界面上那颗播放模式按钮）
    static func setRepeat(_ mode: PlaybackMode) {
        switch mode {
        case .sequential:
            player.shuffleMode = .off
            player.repeatMode = .none
        case .loop:
            player.shuffleMode = .off
            player.repeatMode = .all
        case .single:
            player.shuffleMode = .off
            player.repeatMode = .one
        case .shuffle:
            // iOS 这边的随机交给系统播放器：整张列表按随机顺序播，并循环
            player.shuffleMode = .songs
            player.repeatMode = .all
        }
    }

    // MARK: 音量
    //
    // iOS 不允许 App 直接设置系统音量。界面上放一个 `MPVolumeView`（见 PlayerControlBar
    // 的平台分支），它就是一整套系统音量控件，拖动即可生效。

    static func fetchVolume() async -> Double { 50 }
    static func setVolume(_ volume: Double) {}

    // MARK: 封面

    private static let artworkCache = NSCache<NSString, UIImage>()

    static func configureArtworkCache() {
        artworkCache.countLimit = 200
        artworkCache.totalCostLimit = 24 * 1024 * 1024
    }

    /// 取一张封面并按专辑缓存（与 macOS 同一套思路：同一张专辑只取一次）
    static func artwork(for key: String, persistentID: String) async -> UIImage? {
        if let cached = artworkCache.object(forKey: key as NSString) { return cached }
        guard let image = await fetchArtwork(persistentID: persistentID) else { return nil }
        artworkCache.setObject(image, forKey: key as NSString, cost: Int(image.size.width * image.size.height * 4))
        return image
    }

    static func fetchArtwork(persistentID: String) async -> UIImage? {
        guard let item = mediaItem(for: persistentID) else { return nil }
        return item.artwork?.image(at: CGSize(width: 128, height: 128))
    }

    /// 预取：iOS 取封面是本地读取，很快，这里只把缓存填上，无需限流
    static func prefetchArtwork(for songs: [Song], centre: Int, limit: Int = 40) async {
        guard !songs.isEmpty else { return }
        let safeCentre = max(0, min(centre, songs.count - 1))
        let lower = max(0, safeCentre - 100)
        let upper = min(songs.count - 1, safeCentre + 100)
        var seen = Set<String>()
        var attempts = 0
        for index in (lower...upper).sorted(by: { abs($0 - safeCentre) < abs($1 - safeCentre) }) {
            if Task.isCancelled || attempts >= limit { return }
            let song = songs[index]
            guard seen.insert(song.artworkKey).inserted else { continue }
            if artworkCache.object(forKey: song.artworkKey as NSString) != nil { continue }
            attempts += 1
            _ = await artwork(for: song.artworkKey, persistentID: song.id)
        }
    }

    static func prefetchAlbumCovers(_ songs: [Song], limit: Int = 30) async {
        var attempts = 0
        for song in songs {
            if Task.isCancelled || attempts >= limit { return }
            if artworkCache.object(forKey: song.artworkKey as NSString) != nil { continue }
            attempts += 1
            _ = await artwork(for: song.artworkKey, persistentID: song.id)
        }
    }
}
#endif
