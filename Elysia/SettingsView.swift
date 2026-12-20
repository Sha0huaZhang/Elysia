import SwiftUI
import AppKit

// MARK: - 设置
struct SettingsView: View {
    let songCount: Int
    let isCustomOrder: Bool
    let isRefreshing: Bool
    let lastRefreshed: Date?
    let onResetOrder: () -> Void
    let onRefresh: () -> Void

    @State private var isConfirmingReset = false
    @AppStorage("appLanguage") private var appLanguageRawValue = AppLanguage.system.rawValue
    @State private var isConfirmingRestart = false

    @State private var isCheckingVersion = false
    @State private var versionOutcome: VersionCheck.Outcome? = nil
    /// 升级命令是否刚被复制（按钮临时显示「已复制」）
    @State private var didCopyUpgradeCommand = false

    /// macOS 26+ 用玻璃卡片；更早的系统保持原来的分组表单，外观不变
    var body: some View {
        Group {
            if #available(macOS 26.0, *) {
                glassLayout
            } else {
                formLayout
            }
        }
        .alert("settings.order.restore.title", isPresented: $isConfirmingReset) {
            Button("common.cancel", role: .cancel) {}
            Button("settings.order.restore.confirm", role: .destructive, action: onResetOrder)
                .keyboardShortcut(.defaultAction)
        } message: {
            Text("settings.order.restore.message")
        }
        .alert("settings.language.restart.title", isPresented: $isConfirmingRestart) {
            Button("common.later", role: .cancel) {}
            Button("common.restart", action: relaunch)
                .keyboardShortcut(.defaultAction)
        } message: {
            Text("settings.language.restart.message")
        }
    }

    private var glassLayout: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                GlassCard(title: "settings.language") { languageContent }
                GlassCard(title: "settings.library") { libraryContent }
                GlassCard(title: "settings.order") { orderContent }
                GlassCard(title: "settings.version") { versionContent }
            }
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
        }
        // 关掉滚动视图自带的底色，页面底色才铺得上去（玻璃需要背景衬托）
        .scrollContentBackground(.hidden)
        .background { GlassPageBackground() }
    }

    private var formLayout: some View {
        Form {
            Section("settings.language") { languageContent }
            Section("settings.library") { libraryContent }
            Section("settings.order") { orderContent }
            Section("settings.version") { versionContent }
        }
        .formStyle(.grouped)
    }

    // MARK: 各组内容（两条布局共用，避免两份定义走样）

    @ViewBuilder
    private var languageContent: some View {
        Picker("settings.language", selection: $appLanguageRawValue) {
            ForEach(AppLanguage.allCases) { language in
                Text(language.title).tag(language.rawValue)
            }
        }
        .labelsHidden()
        .onChange(of: appLanguageRawValue) { newValue in
            (AppLanguage(rawValue: newValue) ?? .system).apply()
            isConfirmingRestart = true
        }
    }

    @ViewBuilder
    private var libraryContent: some View {
        valueRow("settings.songCount", Text("\(songCount)"))
        valueRow("settings.lastRead", Text(lastRefreshedText))
        Text("settings.library.hint")
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

        HStack(spacing: 8) {
            Button("settings.refresh", action: onRefresh)
                .keyboardShortcut("r", modifiers: .command)
                .disabled(isRefreshing)

            if isRefreshing {
                ProgressView()
                    .controlSize(.small)
                Text("settings.refreshing")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var orderContent: some View {
        valueRow("settings.order.current", Text(isCustomOrder ? "settings.order.custom" : "settings.order.default"))
        Text("settings.order.hint")
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

        Button("settings.order.restore") {
            isConfirmingReset = true
        }
        .disabled(!isCustomOrder)
    }

    @ViewBuilder
    private var versionContent: some View {
        valueRow("settings.version.current", Text(AppVersion.current).textSelection(.enabled))
        valueRow("settings.version.source", Text(installSourceKey))

        HStack(spacing: 8) {
            Button("settings.version.check", action: checkForUpdates)
                .disabled(isCheckingVersion)

            if isCheckingVersion {
                ProgressView()
                    .controlSize(.small)
                Text("settings.version.checking")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }

        versionStatus
    }

    /// 一行「标题 …… 值」。用 HStack 而不是 LabeledContent：后者在玻璃卡片这种
    /// 非 Form 的容器里，值的对齐位置会跟着内容宽度漂，玻璃布局与表单布局对不上。
    private func valueRow<Value: View>(_ title: LocalizedStringKey, _ value: Value) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
            Spacer(minLength: 12)
            value.foregroundStyle(.secondary)
        }
    }

    /// 查询结果：已是最新、有新版本（附安装指引）、或查询失败
    @ViewBuilder
    private var versionStatus: some View {
        if let outcome = versionOutcome {
            switch outcome {
            case .upToDate:
                Label("settings.version.upToDate", systemImage: "checkmark.circle.fill")
                    .font(.callout)
                    .foregroundStyle(.secondary)

            case .updateAvailable(let latest):
                VStack(alignment: .leading, spacing: 8) {
                    // 不用 "settings.version.available \(latest)"：字符串插值会生成带
                    // 占位符的查找键（settings.version.available %@），和 .strings 里的
                    // 键对不上，查不到就原样显示键名。这里显式取值再用 %@ 填充。
                    Label {
                        Text(verbatim: VersionCheck.availableMessage(latest: latest))
                    } icon: {
                        Image(systemName: "arrow.down.circle.fill")
                    }
                    .font(.callout)
                    .fontWeight(.semibold)

                    if HomebrewCask.isInstalled {
                        // Homebrew Cask 装的副本：用 brew 更新，别让用户去拖 DMG
                        Text("settings.version.guide.cask")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: 8) {
                            Text(verbatim: HomebrewCask.upgradeCommand)
                                .font(.system(.callout, design: .monospaced))
                                .textSelection(.enabled)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    Color(nsColor: .controlBackgroundColor),
                                    in: RoundedRectangle(cornerRadius: 6)
                                )

                            Button(didCopyUpgradeCommand ? "settings.version.copied" : "settings.version.copy") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(HomebrewCask.upgradeCommand, forType: .string)
                                didCopyUpgradeCommand = true
                            }
                        }
                    } else {
                        Text("settings.version.guide")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("settings.version.download") {
                            NSWorkspace.shared.open(UpdateChecker.downloadPage)
                        }
                    }
                }

            case .failed:
                Label("settings.version.failed", systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// 安装方式：Homebrew Cask 还是手动拖的 DMG（判断见 HomebrewCask）
    private var installSourceKey: LocalizedStringKey {
        HomebrewCask.isInstalled ? "settings.version.source.cask" : "settings.version.source.dmg"
    }

    private func checkForUpdates() {
        isCheckingVersion = true
        versionOutcome = nil
        didCopyUpgradeCommand = false
        Task {
            let tag = try? await UpdateChecker.latestTag()
            await MainActor.run {
                versionOutcome = VersionCheck.outcome(current: AppVersion.current, latestTag: tag)
                isCheckingVersion = false
            }
        }
    }

    /// 重新启动应用，让新的语言设置生效
    private func relaunch() {
        let url = Bundle.main.bundleURL
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }

    private var lastRefreshedText: String {
        guard let lastRefreshed else { return String(localized: "settings.lastRead.never") }
        return lastRefreshed.formatted(date: .omitted, time: .shortened)
    }
}
