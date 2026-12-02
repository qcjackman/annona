import SwiftUI
import AppKit

/// 面板内容的高度策略。
///
/// `visibleFrame` 已经是屏幕扣掉菜单栏/Dock 后的可用区域；popover 从菜单栏下方展开，
/// 窗口本身还有约 26pt 外框，所以再留 48pt 安全边距，避免窗口底边超出可见区。
enum PanelLayout {

    /// 纯函数，便于单测覆盖「矮屏幕要收缩」「高屏幕不无限长」两种边界
    nonisolated static func limit(visibleHeight: CGFloat,
                                  header: CGFloat,
                                  footer: CGFloat = 0,
                                  safeInset: CGFloat = 48) -> CGFloat {
        let available = visibleHeight - safeInset - header - footer
        // 再矮也要留出能点得动的一块，不能压成一条缝
        return max(240, available)
    }

    static func limit(header: CGFloat = 0, footer: CGFloat = 0) -> CGFloat {
        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame.height ?? 900
        return Self.limit(visibleHeight: visible, header: header, footer: footer)
    }
}

/// 内容放得下就把高度设成内容自然高度——此时没有可滚动空间，等于不滚动；
/// 只有内容超过屏幕安全高度时才限高并滚动。滚动条始终隐藏。
///
/// 测量方式：在内容背后挂一个 GeometryReader 读高度。ScrollView 给内容的高度建议是
/// 「不受限」，所以读到的是内容理想高度，而不是视口高度。
struct SafePanelContent<Content: View>: View {
    let header: CGFloat
    let footer: CGFloat
    let content: Content

    @State private var measured: CGFloat = 0

    init(header: CGFloat = 0,
         footer: CGFloat = 0,
         @ViewBuilder content: () -> Content) {
        self.header = header
        self.footer = footer
        self.content = content()
    }

    var body: some View {
        let maxHeight = PanelLayout.limit(header: header, footer: footer)

        ScrollView(.vertical, showsIndicators: false) {
            content
                .background(
                    GeometryReader { geo in
                        Color.clear
                            .onAppear { measured = geo.size.height }
                            .onChange(of: geo.size.height) { _, new in measured = new }
                    }
                )
        }
        // 首次布局还没测到高度时先用上限，避免 0 高度闪一下
        .frame(height: min(measured > 0 ? measured : maxHeight, maxHeight))
    }
}
