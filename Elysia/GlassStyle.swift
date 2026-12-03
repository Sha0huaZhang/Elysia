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
/// macOS 26 及以上是真正的液态玻璃；更早的系统没有这套材质，退成一层淡色底。
/// 两种情况下它都只是一个 background，不参与布局，因此指针扫过时行高不会变、
/// 列表不会跟着上下跳。
///
/// 玻璃走「更透、更白」的方向：`Glass.clear` 加淡淡的白色着色，压在白底列表上
/// 接近纯白（实测填充 253/255），像一层薄雾，只有内容自身与描边透出来。
///
/// 一个实测结论：`Glass.regular` 加白着色会更灰（230/255），越想白反而越暗；
/// 要「更白更透」必须用 `Glass.clear`。要更明显时加白色浓度或描边即可。
struct HoverGlassBackground<S: InsettableShape>: View {
    let isActive: Bool
    let shape: S

    var body: some View {
        if #available(macOS 26.0, *) {
            if isActive {
                shape
                    .fill(.clear)
                    .glassEffect(
                        .clear
                            .tint(Color.white.opacity(0.30))
                            .interactive(),
                        in: shape
                    )
                    .overlay {
                        shape.strokeBorder(Color.white.opacity(0.65), lineWidth: 1)
                    }
                    .transition(.opacity)
            }
        } else {
            shape.fill(Color.primary.opacity(isActive ? 0.09 : 0))
        }
    }
}
