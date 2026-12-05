import Foundation

/// 下载队列能力（Domain 层协议）。Feature 只见此协议，不见 Infrastructure 的具体实现。
@MainActor
protocol DownloadQueueing: AnyObject {
    var tasks: [DownloadTask] { get }
    /// 是否有任务在途或排队（serial 队列：任一时刻最多一个任务在下载）。
    var isActive: Bool { get }

    /// 入队并驱动队列。`fileName` 仅用于展示与落盘命名。
    func enqueue(url: URL, fileName: String) async
    /// 失败 / 取消的任务重新入队。
    func retry(id: UUID) async
    /// 取消排队中或下载中的任务（不删除已落地文件）。
    func cancel(id: UUID)
    /// 清除已完成的任务。
    func clearCompleted()
    /// 在 Finder 中选中已完成任务落盘的文件。
    func revealInFinder(id: UUID)
}
