import SwiftUI

// MARK: - 尚未实现的栏目
struct ComingSoonView: View {
    let item: SidebarItem

    var body: some View {
        if #available(macOS 26.0, *) {
            // 与其他页面一致的浅灰底 + 一块玻璃面板，避免这一页看起来像没做完
            VStack(spacing: 10) {
                Image(systemName: "hammer")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text(item.title)
                    .font(.title3)
                Text("comingSoon.message")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 44)
            .padding(.vertical, 34)
            .glassSurface(in: RoundedRectangle(cornerRadius: 16), fallback: Color(white: 0.969))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { GlassPageBackground() }
        } else {
            VStack(spacing: 8) {
                Image(systemName: "hammer")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text(item.title)
                    .font(.title3)
                Text("comingSoon.message")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
