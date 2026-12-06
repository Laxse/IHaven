import Dispatch
import Foundation

enum WatchFolderError: LocalizedError, Sendable {
    case directoryUnavailable(String)

    var errorDescription: String? {
        switch self {
        case .directoryUnavailable(let path):
            return String(localized: "无法监听所选文件夹，请确认目录存在且具有读取权限") + " (\(path))"
        }
    }
}

/// 本地目录实时监听服务（实现 `FolderWatching`）。
///
/// 通过内核 `DispatchSourceFileSystemObject`（`O_EVTONLY`）监听目录写入事件，
/// 配合 1 秒防抖扫描，适用于绑定 iCloud Drive / Syncthing 目录实现多台 Mac 无服务器同步。
final class WatchFolderService: FolderWatching, @unchecked Sendable {
    static let storageKey = "ihaven.watchFolderConfig"
    static let shared = WatchFolderService()
    static let supportedExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "webp"]

    private let queue = DispatchQueue(label: "com.ihaven.watch-folder", qos: .utility)
    private let lock = NSLock()
    private var source: DispatchSourceFileSystemObject?
    private var debounceWork: DispatchWorkItem?
    private var fileDescriptor: Int32 = -1
    /// 会话代数：防止 `stopWatching()` 或切换目录后，已在队列里排队的防抖任务回调旧目录快照。
    private var generation: UInt64 = 0

    deinit {
        stopWatching()
    }

    func startWatching(folder: URL, onChange: @escaping @Sendable (WatchFolderSnapshot) -> Void) throws {
        stopWatching()
        let fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else {
            throw WatchFolderError.directoryUnavailable(folder.path)
        }

        let dispatchSource = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete],
            queue: queue
        )
        lock.lock()
        generation &+= 1
        let activeGen = generation
        fileDescriptor = fd
        source = dispatchSource
        lock.unlock()

        dispatchSource.setEventHandler { [weak self] in
            self?.scheduleScan(folder: folder, expectedGeneration: activeGen, onChange: onChange)
        }
        dispatchSource.setCancelHandler {
            close(fd)
        }

        dispatchSource.resume()
        // 启动时先发一次全量快照，让调用方立刻同步已有图片。
        let initial = scanOnce(folder: folder)
        onChange(initial)
    }

    func stopWatching() {
        lock.lock()
        generation &+= 1
        let currentSource = source
        let currentDebounce = debounceWork
        source = nil
        debounceWork = nil
        fileDescriptor = -1
        lock.unlock()

        currentDebounce?.cancel()
        currentSource?.cancel()
    }

    func scanOnce(folder: URL) -> WatchFolderSnapshot {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isHiddenKey]
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]
        ) else {
            return WatchFolderSnapshot(folderURL: folder, imageFiles: [])
        }
        let images = entries
            .filter { url in
                let ext = url.pathExtension.lowercased()
                guard Self.supportedExtensions.contains(ext) else { return false }
                let values = try? url.resourceValues(forKeys: Set(keys))
                return values?.isRegularFile == true
            }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        return WatchFolderSnapshot(folderURL: folder, imageFiles: images)
    }

    private func scheduleScan(
        folder: URL, expectedGeneration: UInt64, onChange: @escaping @Sendable (WatchFolderSnapshot) -> Void
    ) {
        lock.lock()
        guard source != nil, generation == expectedGeneration else {
            lock.unlock()
            return
        }
        debounceWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let valid = self.source != nil && self.generation == expectedGeneration
            self.lock.unlock()
            guard valid else { return }
            let snapshot = self.scanOnce(folder: folder)
            onChange(snapshot)
        }
        debounceWork = work
        lock.unlock()

        queue.asyncAfter(deadline: .now() + 1.0, execute: work)
    }
}
