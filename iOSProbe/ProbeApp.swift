import SwiftUI
import MediaPlayer

// MARK: - Elysia 探针
//
// 目的只有一个：在 iPhone 上回答两个决定移植方案的问题。
//
// 1. `MPMediaQuery` 在这台设备上能看到多少曲目？其中多少是云端（未下载）、多少已在本地？
// 2. 同一首歌的 `persistentID` 与 Mac 上 Elysia 记录的十六进制串是否一致？
//    一致的话，现有的歌单与自定义顺序可以直接沿用。
//
// 只读，不写入、不修改资料库里的任何内容。

@main
struct ProbeApp: App {
    var body: some Scene {
        WindowGroup { ProbeView() }
    }
}

struct ProbeView: View {
    @State private var status: MPMediaLibraryAuthorizationStatus = MPMediaLibrary.authorizationStatus()
    @State private var summary = ""
    @State private var rows: [Row] = []
    @State private var allLines: [String] = []
    @State private var didCopy = false
    @State private var isLoading = false

    /// 一行展示用的曲目
    private struct Row: Identifiable {
        let id: String
        let title: String
        let artist: String
        let isCloud: Bool
    }

    var body: some View {
        NavigationView {
            List {
                Section("设备") {
                    Text(deviceSummary).font(.system(.footnote, design: .monospaced))
                }

                Section("授权") {
                    Text(statusText)
                    if status != .authorized {
                        Button("请求访问资料库") { requestAccess() }
                    }
                }

                if !summary.isEmpty {
                    Section("资料库") {
                        Text(summary).font(.system(.footnote, design: .monospaced))
                    }
                    Section("操作") {
                        Button(didCopy ? "已复制到剪贴板" : "复制全部 ID（id ⇥ 标题 ⇥ 云端）") {
                            UIPasteboard.general.string = allLines.joined(separator: "\n")
                            didCopy = true
                        }
                        .disabled(allLines.isEmpty)
                    }
                }

                if !rows.isEmpty {
                    Section("前 30 首（用来和 Mac 上的清单对照）") {
                        ForEach(rows) { row in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.id)
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundColor(.secondary)
                                Text(row.title).font(.body)
                                HStack(spacing: 6) {
                                    Text(row.artist)
                                    Text(row.isCloud ? "云端" : "本地")
                                        .foregroundColor(row.isCloud ? .orange : .green)
                                }
                                .font(.caption)
                                .foregroundColor(.secondary)
                            }
                        }
                    }
                }

                if isLoading {
                    Section { ProgressView("正在读取资料库…") }
                }
            }
            .navigationTitle("Elysia 探针")
            .onAppear { if status == .authorized { load() } }
        }
        // iPhone 上 NavigationView 就是单栏，这里只是借它的标题栏
        .navigationViewStyle(.stack)
    }

    // MARK: 读取

    private func requestAccess() {
        MPMediaLibrary.requestAuthorization { newStatus in
            DispatchQueue.main.async {
                status = newStatus
                if newStatus == .authorized { load() }
            }
        }
    }

    private func load() {
        isLoading = true
        didCopy = false

        // 查询放在主线程之外：几千首时它并不快，别把界面卡住
        DispatchQueue.global(qos: .userInitiated).async {
            let items = MPMediaQuery.songs().items ?? []
            let cloud = items.filter(\.isCloudItem).count
            let albumCount = MPMediaQuery.albums().collections?.count ?? 0
            let artistCount = MPMediaQuery.artists().collections?.count ?? 0

            let lines = items.map { item in
                "\(id(of: item))\t\(item.title ?? "")\t\(item.isCloudItem ? "cloud" : "local")"
            }
            let first = items.prefix(30).map { item in
                Row(
                    id: id(of: item),
                    title: item.title ?? "(无标题)",
                    artist: item.artist ?? "",
                    isCloud: item.isCloudItem
                )
            }

            var text = "曲目总数：\(items.count)\n"
            text += "其中云端（未下载）：\(cloud)\n"
            text += "其中本地：\(items.count - cloud)\n"
            text += "专辑数：\(albumCount)\n"
            text += "歌手数：\(artistCount)\n"
            if let firstItem = items.first {
                text += "第一首：\(id(of: firstItem)) 《\(firstItem.title ?? "")》\n"
            }

            DispatchQueue.main.async {
                summary = text
                rows = Array(first)
                allLines = lines
                isLoading = false
            }
        }
    }

    /// 与 Mac 上 Elysia 存下的格式保持一致：16 位大写十六进制
    private func id(of item: MPMediaItem) -> String {
        String(format: "%016llX", item.persistentID)
    }

    // MARK: 文案

    private var deviceSummary: String {
        let device = UIDevice.current
        return "\(device.model) · \(device.systemName) \(device.systemVersion)"
    }

    private var statusText: String {
        switch status {
        case .authorized:      return "已授权"
        case .denied:          return "已拒绝（到「设置 → 隐私与安全性 → 媒体与 Apple Music」里打开）"
        case .restricted:      return "受限制"
        case .notDetermined:   return "尚未询问"
        @unknown default:      return "未知"
        }
    }
}
