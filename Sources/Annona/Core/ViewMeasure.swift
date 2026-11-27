import SwiftUI

extension View {
    /// 把自身实际高度回传出去（用于布局诊断）。
    ///
    /// 用 background + GeometryReader 而不是 `onGeometryChange`：
    /// 后者要 macOS 15，而本项目的部署目标是 14。
    func measure(_ label: String, onChange: @escaping (CGFloat) -> Void) -> some View {
        background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { onChange(geo.size.height) }
                    .onChange(of: geo.size.height) { _, new in onChange(new) }
            }
        )
    }
}
