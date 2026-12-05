import Foundation

/// 本地同步目录配置（Watch Folder，可用于监听 iCloud Drive / Syncthing 目录实现多机无服务器同步）。
public struct WatchFolderConfig: Codable, Sendable, Equatable {
    public var folderPath: String
    public var isEnabled: Bool

    public init(folderPath: String = "", isEnabled: Bool = false) {
        self.folderPath = folderPath
        self.isEnabled = isEnabled
    }
}

/// 目录变更快照：列出当前目录下所有受支持的静态壁纸文件 URL。
public struct WatchFolderSnapshot: Sendable, Equatable {
    public let folderURL: URL
    public let imageFiles: [URL]

    public init(folderURL: URL, imageFiles: [URL]) {
        self.folderURL = folderURL
        self.imageFiles = imageFiles
    }
}

/// 本地目录监听协议（Core 层）：Infrastructure 实现，Feature/App 仅依赖此协议。
public protocol FolderWatching: Sendable {
    func startWatching(folder: URL, onChange: @escaping @Sendable (WatchFolderSnapshot) -> Void) throws
    func stopWatching()
    func scanOnce(folder: URL) -> WatchFolderSnapshot
}
