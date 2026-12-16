import Foundation
import MediaPlayer

// MARK: - 媒体键接管（F7 上一首 / F8 播放暂停 / F9 下一首）
//
// macOS 把这三个键送给「当前正在播放」的那个 app，而不是最前面的窗口。要让 Elysia
// 优先于 Apple Music，需要两步：
//
//   1. 用 MPNowPlayingInfoCenter 认领「正在播放」这个位置——macOS 才会把键路由过来；
//   2. 用 MPRemoteCommandCenter 注册处理函数——才能真正收到按键。
//
// 两步都不需要辅助功能或输入监控权限，也不依赖任何特权。相比之下 NSEvent 的全局
// 监听不仅要权限，而且无法消费事件（Apple Music 会同时响应，变成一次按键跳两首）。
//
// 代价：认领之后系统「控制中心」的正在播放模块会显示 Elysia。对 Elysia 这种本来就在
// 展示当前曲目的 app 而言是合理的；Elysia 退出后该位置自动交还 Apple Music。
enum MediaKeys {

    /// 是否已经注册过。
    ///
    /// `addTarget(handler:)` 是叠加的：注册两次，一次按键就会触发两次。SwiftUI 的 `.task`
    /// 在视图身份变化时会重跑，因此这里自己兜住，只注册一次，免得一次 F9 连跳两首。
    private static var installed = false

    /// 注册媒体键处理，并认领「正在播放」位置。
    ///
    /// - Parameters:
    ///   - onPrevious: F7，与界面上的「上一首」走同一条逻辑
    ///   - onNext: F9，同上
    ///   - onTogglePlayPause: F8
    static func install(
        onPrevious: @escaping () -> Void,
        onNext: @escaping () -> Void,
        onTogglePlayPause: @escaping () -> Void
    ) {
        guard !installed else { return }
        installed = true

        let center = MPRemoteCommandCenter.shared()

        // 返回 .success 表示已处理；系统据此不再把该键交给其它 app。
        // 回调可能来自任意线程，统一切回主线程，与按钮点击的上下文一致。
        func onMain(_ name: String, _ action: @escaping () -> Void) -> (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus {
            { _ in
                DispatchQueue.main.async {
                    // 记下来：日志里有「媒体键」而后面没有动作，说明是 Elysia 自己算不出目标；
                    // 连这条都没有，说明键根本没路由到 Elysia（被别的 app 或系统接管了）。
                    Diagnostics.log("媒体键：\(name)")
                    action()
                }
                return .success
            }
        }

        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget(handler: onMain("上一首", onPrevious))

        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget(handler: onMain("下一首", onNext))

        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget(handler: onMain("播放/暂停", onTogglePlayPause))
        center.playCommand.isEnabled = true
        center.playCommand.addTarget(handler: onMain("播放", onTogglePlayPause))
        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget(handler: onMain("暂停", onTogglePlayPause))

        // 认领「正在播放」位置。曲目信息由 update 填充。
        MPNowPlayingInfoCenter.default().playbackState = .paused
        Diagnostics.log("媒体键已注册，并认领「正在播放」位置")
    }

    /// 把当前曲目发布给系统，让「控制中心」与媒体键路由都指向 Elysia。
    static func update(
        title: String?,
        artist: String?,
        duration: Double,
        position: Double,
        isPlaying: Bool
    ) {
        let center = MPNowPlayingInfoCenter.default()
        // 读不到曲名时（切歌过渡、AppleScript 偶发失败）**保留上一次的曲目信息**。
        // 早先这里会把 nowPlayingInfo 清空、状态置为 stopped，等于主动放弃「正在播放」
        // 这个位置：系统随即把媒体键路由回 Apple Music，F7/F9 就按在 Music 上了
        // ——表现就是「F9 经常失灵」，而且日志里连一条按键记录都没有。
        guard let title else { return }

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if let artist { info[MPMediaItemPropertyArtist] = artist }
        if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }

        center.nowPlayingInfo = info
        center.playbackState = isPlaying ? .playing : .paused
    }
}
