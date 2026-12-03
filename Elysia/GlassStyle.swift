import SwiftUI

// MARK: - 液态玻璃（Liquid Glass）
//
// macOS 26 起系统提供液态玻璃，更早的系统没有这套材质。Elysia 的部署目标是 macOS 13，
// 所以「新系统用液态玻璃、旧系统退回毛玻璃」收在这一个文件里：调用方只写一个修饰符，
// 不必到处重复 `#available`，也不会出现某处漏掉回退分支、风格半新半旧的情况。

enum GlassStyle {
    /// 当前系统是否支持液态玻璃
    static var isLiquidGlassAvailable: Bool {
        if #available(macOS 26.0, *) { return true }
        return false
    }
}

extension View {
    /// 一块玻璃表面：macOS 26+ 用液态玻璃，更早的系统铺上传入的毛玻璃样式。
    ///
    /// - Parameters:
    ///   - shape: 玻璃的形状，通常与内容的外形一致
    ///   - fallback: 旧系统上铺在内容后面的样式。传入改造前用的那一种，回退就与原来一模一样
    ///   - interactive: 是否随指针与按压产生形变（按钮组这类可点内容用 true）
    @ViewBuilder
    func glassSurface<S: Shape, F: ShapeStyle>(
        in shape: S,
        fallback: F,
        interactive: Bool = false
    ) -> some View {
        if #available(macOS 26.0, *) {
            glassEffect(interactive ? Glass.regular.interactive() : Glass.regular, in: shape)
        } else {
            background(fallback, in: shape)
        }
    }
}

/// 一组浮在玻璃上的控件（例如播放 / 上一首 / 下一首）。
///
/// 只有存在液态玻璃时才加内边距并铺上玻璃胶囊；旧系统上不加背景、不加内边距，
/// 控件的位置与尺寸与改造前分毫不差。
struct GlassControlCluster<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        if #available(macOS 26.0, *) {
            content()
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .glassEffect(.regular.interactive(), in: Capsule())
        } else {
            content()
        }
    }
}

/// 悬停时垫在内容后面的一层玻璃。
///
/// macOS 26 及以上是真正的液态玻璃；更早的系统没有这套材质，退成一层淡色底，
/// 与改造前的悬停效果一致。两种情况下它都只是一个 background，不参与布局，
/// 因此指针扫过时行高不会变、列表不会跟着上下跳。
struct HoverGlassBackground<S: Shape>: View {
    let isActive: Bool
    let shape: S

    var body: some View {
        if #available(macOS 26.0, *) {
            if isActive {
                shape
                    .fill(.clear)
                    .glassEffect(.regular, in: shape)
                    .transition(.opacity)
            }
        } else {
            shape.fill(Color.primary.opacity(isActive ? 0.07 : 0))
        }
    }
}

// MARK: - 设置 / 关于 页的玻璃卡片

/// 一组设置项的卡片：macOS 26+ 是液态玻璃，更早的系统仍用系统分组表单。
///
/// 只在 macOS 26+ 的布局里使用（见 SettingsView / AboutView 的两条分支）：
/// 旧系统继续用 Form + .grouped，外观与改造前完全一致。
struct GlassCard<Content: View>: View {
    let title: LocalizedStringKey?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)
            }
            VStack(alignment: .leading, spacing: 10) {
                content()
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassSurface(in: RoundedRectangle(cornerRadius: 16), fallback: Color(white: 0.969))
        }
    }
}

/// 设置 / 关于页在 macOS 26+ 上的页面底：铺 System Settings 那种浅灰底。
///
/// 不能铺白：玻璃压在纯白上几乎与背景同色，卡片会「消失」。用窗口底色也不行——
/// macOS 27 起 `windowBackgroundColor` 就是纯白（实测 255）。`underPageBackgroundColor`
/// 是内容区背后的那层浅灰（实测 246），玻璃卡片压在它上面呈现 232 并自带白边，
/// 才看得出是一块玻璃。
struct GlassPageBackground: View {
    var body: some View {
        if #available(macOS 26.0, *) {
            Color(nsColor: .underPageBackgroundColor)
                .ignoresSafeArea()
        } else {
            Color.clear
        }
    }
}
