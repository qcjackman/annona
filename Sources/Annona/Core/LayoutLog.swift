import Foundation

/// 布局诊断日志。
///
/// 起因：详情页内容 529pt、高度上限 660pt，按理不该滚动，但实际在滚。
/// 说明「SwiftUI 给的高度」和「MenuBarExtra 窗口真正给的高度」不是一回事。
/// 这类问题看不到数值就只能猜，所以把测量结果落到文件里。
///
/// 看日志：`cat /tmp/annona-layout.log`
enum LayoutLog {

    static let path = "/tmp/annona-layout.log"

    static func write(_ message: String) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        let line = "[\(f.string(from: Date()))] \(message)\n"
        guard let data = line.data(using: .utf8) else { return }

        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile()
            handle.write(data)
            handle.closeFile()
        } else {
            try? data.write(to: URL(fileURLWithPath: path))
        }
    }

    /// 内容比可用空间高时记一条醒目警告
    static func check(_ label: String, content: CGFloat, available: CGFloat) {
        if content > available + 0.5 {
            write("⚠️ \(label) 溢出：内容 \(Int(content)) > 可用 \(Int(available))，会滚动")
        } else {
            write("✓ \(label)：内容 \(Int(content)) / 可用 \(Int(available))")
        }
    }
}
