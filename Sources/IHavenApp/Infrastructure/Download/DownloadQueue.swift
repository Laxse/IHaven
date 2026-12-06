import AppKit
import Foundation

/// 串行下载队列（实现 `DownloadQueueing`）。一次只下一个：避免同时打爆 wallhaven 配额与磁盘。
///
/// 依赖以领域协议注入，便于测试与替换；`ImageDownloading` 没有进度回调，
/// 所以进度只用 0 / 0.5 / 1 三档占位，不假造百分比。
@MainActor
@Observable
final class DownloadQueue: DownloadQueueing {
    private let downloader: ImageDownloading
    private let customDirectory: URL?

    /// 防止多个 `enqueue` / `retry` 同时驱动循环：其中一方在 `await` 时另一方只负责入队。
    private var isDraining = false
    /// 当前在途下载任务句柄，供 `cancel(id:)` 立即取消底层网络请求与文件拷贝。
    private var activeTaskID: UUID?
    private var activeFetchTask: Task<URL, Error>?

    init(downloader: ImageDownloading, downloadsDirectory: URL? = nil) {
        self.downloader = downloader
        self.customDirectory = downloadsDirectory
    }

    private(set) var tasks: [DownloadTask] = []

    var isActive: Bool { isDraining }

    // MARK: - DownloadQueueing

    func enqueue(url: URL, fileName: String) async {
        tasks.append(DownloadTask(sourceURL: url, fileName: fileName))
        await drain()
    }

    func retry(id: UUID) async {
        guard let task = current(id: id),
              task.state == .failed || task.state == .cancelled else { return }
        update(id: id) { task in
            task.state = .queued
            task.progress = 0
            task.localPath = nil
            task.errorMessage = nil
        }
        await drain()
    }

    func cancel(id: UUID) {
        guard let task = current(id: id),
              task.state == .queued || task.state == .downloading else { return }
        update(id: id) { task in
            task.state = .cancelled
            task.progress = 0
            task.errorMessage = nil
        }
        if activeTaskID == id {
            activeFetchTask?.cancel()
        }
    }

    func clearCompleted() {
        tasks.removeAll { $0.state == .completed }
    }

    func revealInFinder(id: UUID) {
        guard let task = current(id: id), let path = task.localPath else { return }
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    // MARK: - 串行驱动

    private func drain() async {
        guard !isDraining else { return }
        isDraining = true
        defer { isDraining = false }

        while let index = tasks.firstIndex(where: { $0.state == .queued }) {
            let task = tasks[index] // 快照：await 期间数组可能因 clearCompleted 而变。
            let id = task.id
            update(id: id) { current in
                current.state = .downloading
                current.progress = 0.5
                current.errorMessage = nil
                current.localPath = nil
            }

            let destination = uniqueDestination(for: task.fileName)
            let sourceURL = task.sourceURL
            let downloader = self.downloader
            let fetchTask = Task.detached(priority: .utility) {
                try await Self.fetchOffMain(sourceURL: sourceURL, destination: destination,
                                            downloader: downloader)
            }
            activeTaskID = id
            activeFetchTask = fetchTask

            let result: Result<URL, Error>
            do {
                result = .success(try await fetchTask.value)
            } catch {
                result = .failure(error)
            }
            activeTaskID = nil
            activeFetchTask = nil

            // 下载期间用户可能已取消：丢弃结果，不再写回状态。
            guard current(id: id)?.state == .downloading else { continue }
            switch result {
            case .success(let url):
                update(id: id) { current in
                    current.state = .completed
                    current.progress = 1
                    current.localPath = url.path
                    current.errorMessage = nil
                }
            case .failure(let error) where error is CancellationError:
                update(id: id) { current in
                    current.state = .cancelled
                    current.progress = 0
                    current.errorMessage = nil
                }
            case .failure(let error):
                update(id: id) { current in
                    current.state = .failed
                    current.errorMessage = error.localizedDescription
                }
            }
        }
    }

    /// 取回的文件一律在后台线程复制进队列自己的目录，completed 的 localPath 才稳定可 reveal。
    nonisolated private static func fetchOffMain(
        sourceURL: URL, destination: URL, downloader: ImageDownloading
    ) async throws -> URL {
        try Task.checkCancellation()
        if sourceURL.isFileURL {
            // [!] 安全红线：ImageFileDownloader.download 对 file:// 原样返回本地路径，
            // 那可能就是用户导入的原图（Application Support/Imports/...）。
            // 只能复制，绝不删除或搬移源文件 —— 否则用户自己的文件会丢失。
            try FileManager.default.copyItem(at: sourceURL, to: destination)
        } else {
            // 返回值同样可能是 OfflineImageStore 的只读缓存，只复制、不删除。
            let downloaded = try await downloader.download(sourceURL)
            try Task.checkCancellation()
            try FileManager.default.copyItem(at: downloaded, to: destination)
        }
        return destination
    }

    /// 队列自有落盘目录：`Application Support/IHaven/Downloads`。同名不覆盖，加 -1/-2 后缀。
    private func uniqueDestination(for rawName: String) -> URL {
        let dir: URL
        if let customDirectory {
            try? FileManager.default.createDirectory(at: customDirectory, withIntermediateDirectories: true)
            dir = customDirectory
        } else {
            dir = AppPaths.sub("Downloads")
        }
        var name = (rawName as NSString).lastPathComponent
        if name.isEmpty || name == "." || name == ".." { name = UUID().uuidString }
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var candidate = dir.appendingPathComponent(name)
        var suffix = 1
        while FileManager.default.fileExists(atPath: candidate.path) {
            name = ext.isEmpty ? "\(base)-\(suffix)" : "\(base)-\(suffix).\(ext)"
            candidate = dir.appendingPathComponent(name)
            suffix += 1
        }
        return candidate
    }

    private func current(id: UUID) -> DownloadTask? { tasks.first { $0.id == id } }

    private func update(id: UUID, _ mutate: (inout DownloadTask) -> Void) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        mutate(&tasks[index])
    }
}
