import Foundation

/// 跨屏拼接写入端口（Core 侧）：几何计算在 `SpanLayout`，系统写入在 Platform 实现。
/// Feature 只认这个协议，不持有任何具体写入器，便于替换实现与在主进程统一装配。
@MainActor
protocol SpanWallpaperWriting: AnyObject {
    /// 按 `layout.slices` 逐块切出本地文件，返回顺序与 `layout.screens` 一一对应。
    /// 失败必须抛出，不允许静默跳过某块屏。
    func render(source: URL, layout: SpanLayout) async throws -> [URL]

    /// 把 `images` 逐屏设置为静态壁纸；`images` 与 `screens` 必须一一对应。
    /// 失败必须抛出（屏已拔掉 / 数量不符 / 文件不是本地 URL）。
    func apply(images: [URL], screens: [SpanScreen]) throws
}
