import Foundation

// MARK: - 当前版本
enum AppVersion {
    /// 取自 Info.plist 的 CFBundleShortVersionString，与打包出的 DMG 一致
    static var current: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    }

    /// 构建号。打包时由 Scripts/package-dmg.sh 写成构建时间戳（yyyyMMddHHmm），
    /// 让每一份内部构建都能被分辨，不必靠猜「装的是哪一版」。
    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
    }

    /// 形如 "1.0.8 (202610021633)"，用于界面显示与日志
    static var display: String { "\(current) (\(build))" }
}

// MARK: - 版本比较
//
// 与网络无关的纯逻辑，便于验证版本号高低的判断。
enum VersionCheck {
    enum Outcome: Equatable {
        /// 已是最新
        case upToDate
        /// 有更新的版本
        case updateAvailable(latest: String)
        /// 查不到（网络问题或返回内容不可解析）
        case failed
    }

    /// 把 "v1.2.3"、"1.2.3"、"1.2.3-beta.1" 拆成可比较的数字。
    /// 前导 v 与预发布后缀都不参与比较，解析不出的段按 0 处理。
    static func components(_ raw: String) -> [Int] {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.first == "v" || text.first == "V" { text.removeFirst() }
        if let dash = text.firstIndex(of: "-") { text = String(text[text.startIndex ..< dash]) }
        guard !text.isEmpty else { return [] }
        return text.split(separator: ".").map { part in
            Int(part.prefix(while: { $0.isNumber })) ?? 0
        }
    }

    /// candidate 是否比 current 新。逐段比较、缺的段补 0，所以 1.2 与 1.2.0 视为相同。
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let candidateParts = components(candidate)
        let currentParts = components(current)
        guard !candidateParts.isEmpty, !currentParts.isEmpty else { return false }

        for index in 0 ..< max(candidateParts.count, currentParts.count) {
            let lhs = index < candidateParts.count ? candidateParts[index] : 0
            let rhs = index < currentParts.count ? currentParts[index] : 0
            if lhs != rhs { return lhs > rhs }
        }
        return false
    }

    /// 拿到最新 tag 之后该给用户看什么
    static func outcome(current: String, latestTag: String?) -> Outcome {
        guard let tag = latestTag, !components(tag).isEmpty else { return .failed }
        return isNewer(tag, than: current) ? .updateAvailable(latest: display(tag)) : .upToDate
    }

    /// 显示用的版本号，去掉 tag 的 v 前缀
    static func display(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.first == "v" || text.first == "V" { text.removeFirst() }
        return text
    }

    /// 「有新版本 x.y.z」的成品文案。
    ///
    /// 显式按 key 取值，而不是写 `Text("settings.version.available \(latest)")`：
    /// 字符串插值交给 SwiftUI 时，查找键会变成带占位符的
    /// `settings.version.available %@`，与 .strings 里的键不一致，于是界面上会原样
    /// 显示键名。这里自己取键、自己填充，行为确定。
    static func availableMessage(
        latest: String,
        bundle: Bundle = .main,
        table: String? = nil
    ) -> String {
        let format = bundle.localizedString(forKey: "settings.version.available", value: nil, table: table)
        return String(format: format, latest)
    }
}

// MARK: - Homebrew Cask 安装的副本
//
// Homebrew Cask 装的副本应该用 `brew upgrade --cask` 更新，而不是让用户去下载页拖
// DMG —— 那样会把 brew 管理的副本覆盖掉，brew 的记录与实际版本就对不上了。
//
// 判断方式：`Caskroom/<token>/<当前版本>` 目录存在。用 DMG 覆盖安装后版本号对不上，
// 就按手动安装（DMG）处理，给下载页的指引。
enum HomebrewCask {
    static let token = "elysia"

    static var isInstalled: Bool {
        caskroomDirectory(for: AppVersion.current) != nil
    }

    static var upgradeCommand: String { "brew upgrade --cask \(token)" }

    private static let defaultPrefixes = ["/opt/homebrew", "/usr/local"]

    /// `prefixes` is a parameter only so the lookup can be tested on a temp tree.
    static func caskroomDirectory(
        for version: String,
        prefixes: [String] = defaultPrefixes
    ) -> URL? {
        for prefix in prefixes {
            let dir = URL(fileURLWithPath: prefix)
                .appendingPathComponent("Caskroom")
                .appendingPathComponent(token)
                .appendingPathComponent(version)
            if FileManager.default.fileExists(atPath: dir.path) { return dir }
        }
        return nil
    }
}

// MARK: - 查询最新版本
enum UpdateChecker {
    /// 官方下载页
    static let downloadPage = URL(string: "https://elysia.macwave.org/Downloads/")!

    private static let latestReleaseURL =
        URL(string: "https://api.github.com/repos/Sha0huaZhang/Elysia/releases/latest")!

    private struct Release: Decodable {
        let tag_name: String
    }

    /// 向 GitHub 询问最新 release 的 tag。失败时抛出，由调用方显示「查询失败」。
    static func latestTag() async throws -> String {
        var request = URLRequest(url: latestReleaseURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(Release.self, from: data).tag_name
    }
}
