import Foundation
import CoreGraphics

// MARK: - 平台无关的数据模型
//
// Song / PlayerStatus / VolumeSync / PlaybackMode 只依赖 Foundation，macOS 与 iOS 两份
// 实现共用，因此单独放在这里。取数据、控播放的那一层按平台各写一份（见 MusicData.swift
// 与 MediaLibrary.swift），它们的类型名都叫 MusicData，上层代码一行都不用改。

// MARK: - 歌曲数据模型
struct Song: Identifiable, Hashable {
    let id: String
    let title: String
    let artist: String
    /// 这首歌在 Apple Music 资料库中的位置（1 起）。0 表示读不出位置。
    ///
    /// 用的是 Apple Music 自己给出的位置，不显示在界面上，但日志里的「第 N 位」和
    /// ~/Library/Logs/Elysia-list.txt 里的位置都用它，因此核对时可以和 Apple Music 的
    /// 列表逐行对上。资料库里读不出属性的坏条目会占掉一个位置却不出现在列表里，
    /// 位置在那里就会出现空缺——空缺本身就是「这里少了一首」的提示。
    let libraryPosition: Int

    /// 日志里的位置标识，与诊断清单里的位置完全一致
    var positionText: String { libraryPosition > 0 ? "第\(libraryPosition)位" : "位置未知" }

    /// 封面的缓存键：同一张专辑的曲目共用一张封面，所以按专辑算。
    /// 没有专辑名的曲目按曲目自己算，否则会共用一张别人的封面。
    var artworkKey: String {
        let name = album.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return id }
        return name + "\u{1F}" + albumArtist.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 是否已下载到本机——决定了离线时能不能播。
    ///
    /// 判据是 Apple Music 能否给出这首歌的本地文件位置：已下载的读得到（订阅下载是
    /// `.movpkg` 本地包，购买或导入的是普通音频文件），云端未下载的读不到、会报错。
    /// 不用 `kind` 判断，那是本地化文字（中文系统显示「HLS媒体」，英文系统是别的），
    /// 换语言就会失效。
    let isDownloaded: Bool

    /// 专辑名。资料库里没填时为空串，这类曲目不出现在「专辑」页。
    let album: String

    /// 专辑歌手；资料库里没填时为空串，此时「专辑」页退回用曲目歌手分组。
    let albumArtist: String

    /// 碟号、曲目号（1 起，0 表示读不出）。「专辑」页据此把一张专辑排成唱片上的顺序。
    let discNumber: Int
    let trackNumber: Int

    init(
        id: String,
        title: String,
        artist: String,
        libraryPosition: Int,
        isDownloaded: Bool,
        album: String = "",
        albumArtist: String = "",
        discNumber: Int = 0,
        trackNumber: Int = 0
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.libraryPosition = libraryPosition
        self.isDownloaded = isDownloaded
        self.album = album
        self.albumArtist = albumArtist
        self.discNumber = discNumber
        self.trackNumber = trackNumber
    }
}

// MARK: - 播放状态
struct PlayerStatus {
    let persistentID: String?
    let isPlaying: Bool
    let isStopped: Bool
    let position: Double
    let duration: Double
    /// 当前曲目名（没有曲目时为 nil）
    let title: String?
    /// 当前曲目歌手
    let artist: String?
    /// Apple Music 的循环模式（off / all / one）。随状态一起读取，
    /// 使界面上的循环图标始终反映 Music 的真实状态，而不是 Elysia 自己的记忆。
    let repeatRaw: String?

    static let idle = PlayerStatus(
        persistentID: nil, isPlaying: false, isStopped: true,
        position: 0, duration: 0, title: nil, artist: nil, repeatRaw: nil
    )

    /// 解析状态脚本的 "|||" 分隔输出。
    ///
    /// 字段顺序：persistentID、播放状态、进度、时长、曲名、歌手、循环模式。
    /// 循环模式为后加字段，只有 6 段时按缺失处理（返回 nil 而不是整体失败）。
    /// 输出不符合预期时退回 `idle`，让界面显示为「未在播放」而不是崩溃。
    static func parse(_ output: String) -> PlayerStatus {
        let parts = output.components(separatedBy: "|||")
        guard parts.count >= 6 else { return .idle }

        return PlayerStatus(
            persistentID: parts[0].isEmpty ? nil : parts[0],
            isPlaying: parts[1] == "playing",
            isStopped: parts[1] == "stopped",
            position: Double(parts[2]) ?? 0,
            duration: Double(parts[3]) ?? 0,
            title: parts[4].isEmpty ? nil : parts[4],
            artist: parts[5].isEmpty ? nil : parts[5],
            repeatRaw: parts.count >= 7 && !parts[6].isEmpty ? parts[6] : nil
        )
    }
}

// MARK: - 音量同步
//
// Apple Music 的音量是异步生效的，而界面每两秒才轮询一次。松手后如果立刻
// 改用轮询值，滑块会先弹回旧音量、再跳回新值。这里保留用户设定值，直到
// Apple Music 跟上（或超时），从而避免这一跳。
enum VolumeSync {
    enum Outcome: Equatable {
        /// 继续显示用户设定值
        case keepPending
        /// 采用 Apple Music 报告的值，并清除待同步状态
        case acceptReported(Double)
        /// 无待同步值，沿用报告值
        case useReported(Double)
        /// 没有新数据，保持现状
        case noChange
    }

    static let tolerance: Double = 1.0
    static let timeout: TimeInterval = 1.5

    static func resolve(
        pending: Double?,
        reported: Double?,
        dragging: Bool,
        elapsed: TimeInterval,
        tolerance: Double = VolumeSync.tolerance,
        timeout: TimeInterval = VolumeSync.timeout
    ) -> Outcome {
        guard let reported else { return .noChange }

        guard let pending else {
            return dragging ? .noChange : .useReported(reported)
        }

        if abs(reported - pending) < tolerance {
            return .acceptReported(reported)
        }
        return elapsed > timeout ? .acceptReported(reported) : .keepPending
    }
}

// MARK: - 播放模式
//
// 控制条上只有一颗模式按钮，依次循环这四种。随机播放是其中之一，不是另开的开关：
// 它把当前列表（歌曲页 / 正在看的歌单、专辑、歌手）整张排成随机顺序，之后
// 「上一首 / 下一首」、曲末接管、列表显示都照这张表走，播到表尾回到表头。
enum PlaybackMode: String, CaseIterable {
    /// 顺序播放：播到列表末尾停下
    case sequential = "off"
    /// 列表循环：播到末尾回到列表开头
    case loop = "all"
    /// 单曲循环：反复播这一首
    case single = "one"
    /// 随机播放：整张列表排成随机顺序，按这个顺序循环播放
    case shuffle = "shuffle"
}

