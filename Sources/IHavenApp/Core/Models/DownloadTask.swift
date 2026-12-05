import Foundation

/// 下载队列中的单项任务（纯值类型，可持久化/可跨隔离区传递）。
///
/// 进度只有 0 / 0.5 / 1 三档：`ImageDownloading` 没有进度回调，不假造更细的百分比。
struct DownloadTask: Identifiable, Sendable, Codable {
    /// 任务状态。queued → downloading → completed / failed / cancelled，
    /// failed / cancelled 可经 `retry` 重新回到 queued。
    enum State: String, Codable, Sendable {
        case queued
        case downloading
        case completed
        case failed
        case cancelled
    }

    let id: UUID
    /// 原始下载地址（远程 http(s) 或本地 file://）。
    let sourceURL: URL
    /// 展示用的文件名（已做路径分割符清洗）。
    let fileName: String
    var state: State
    /// 0...1，队列只写 0 / 0.5 / 1。
    var progress: Double
    /// 完成后的本地文件路径（指向队列自己的 `Application Support/IHaven/Downloads` 目录）。
    var localPath: String?
    var errorMessage: String?
    let createdAt: Date

    init(id: UUID = UUID(),
         sourceURL: URL,
         fileName: String,
         state: State = .queued,
         progress: Double = 0,
         localPath: String? = nil,
         errorMessage: String? = nil,
         createdAt: Date = Date()) {
        self.id = id
        self.sourceURL = sourceURL
        self.fileName = fileName
        self.state = state
        self.progress = progress
        self.localPath = localPath
        self.errorMessage = errorMessage
        self.createdAt = createdAt
    }
}
