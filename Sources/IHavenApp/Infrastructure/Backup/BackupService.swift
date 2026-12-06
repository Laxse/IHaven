import AppKit
import Foundation
import Observation
import UniformTypeIdentifiers

/// 备份导出 / 导入失败的本地错误。
enum BackupError: LocalizedError {
    /// 文档版本高于或低于当前支持的格式版本。
    case unsupportedVersion(Int)

    var errorDescription: String? {
        switch self {
        case .unsupportedVersion(let version):
            return String(format: String(localized: "备份版本 %lld 不受支持（当前支持版本 %lld）"),
                          version, BackupDocument.currentVersion)
        }
    }
}

/// 本地数据备份服务：全量 JSON 导出 / 导入 / 恢复。
///
/// **纯本地**：保存 / 打开都由用户经面板自选路径，读写只走 `FileManager`，
/// 绝不联网、绝不上传（README Privacy）。日期统一 ISO8601，便于人眼检查与跨设备迁移。
///
/// 恢复是破坏性操作：调用 `restore(_:into:)` 前**必须**已取得用户显式确认，
/// 且版本必须匹配；每个批量替换各自在事务内完成，单表失败整表回滚。
@MainActor
@Observable
final class BackupService {
    /// App 级单例。由 `AppAssembly.assemble` 注入与主流程共享的单一 `WallpaperDatabase`
    /// 实例，避免对同一 `ihaven.sqlite` 打开第二个 `DatabasePool`。
    static let shared = BackupService(database: InMemoryWallpaperDatabase())

    /// 默认服务持有的库。显式注入用于装配点与测试。
    private(set) var database: WallpaperDatabase
    private var onDidRestore: (() -> Void)?

    init(database: WallpaperDatabase? = nil) {
        self.database = database ?? InMemoryWallpaperDatabase()
    }

    func configure(database: WallpaperDatabase, onDidRestore: (() -> Void)? = nil) {
        self.database = database
        self.onDidRestore = onDidRestore
    }

    // MARK: - 编解码

    func exportDocument(_ doc: BackupDocument, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(doc)
        try data.write(to: url, options: .atomic)
    }

    func importDocument(from url: URL) throws -> BackupDocument {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let doc = try decoder.decode(BackupDocument.self, from: Data(contentsOf: url))
        guard doc.version == BackupDocument.currentVersion else {
            throw BackupError.unsupportedVersion(doc.version)
        }
        return doc
    }

    // MARK: - 收集 / 恢复

    func collect(from db: WallpaperDatabase) throws -> BackupDocument {
        let albums = try db.albums()
        var albumItems: [AlbumBackupItem] = []
        for album in albums {
            for item in try db.albumItems(albumId: album.id) {
                albumItems.append(AlbumBackupItem(albumId: album.id, item: item))
            }
        }
        return BackupDocument(
            favorites: try db.favorites(),
            applied: try db.applied(),
            imported: try db.imported(),
            albums: albums,
            albumItems: albumItems,
            schedules: try db.schedules(),
            lastQuery: nil
        )
    }

    func restore(_ doc: BackupDocument, into db: WallpaperDatabase) throws {
        guard doc.version == BackupDocument.currentVersion else {
            throw BackupError.unsupportedVersion(doc.version)
        }
        try db.replaceAll(
            favorites: doc.favorites,
            applied: doc.applied,
            imported: doc.imported,
            albums: doc.albums,
            albumItems: doc.albumItems.map { (albumId: $0.albumId, item: $0.item) },
            schedules: doc.schedules
        )
    }

    // MARK: - 本服务持有的库（设置页便利入口）

    /// 收集当前库快照并写到用户选中的 URL。
    func exportCurrent(to url: URL) throws {
        try exportDocument(try collect(from: database), to: url)
    }

    /// 把文档恢复到本服务持有的库。调用方须先取得用户显式确认。
    func restoreCurrent(_ doc: BackupDocument) throws {
        try restore(doc, into: database)
        onDidRestore?()
    }

    // MARK: - 用户选路径（AppKit 仅在 Infrastructure 使用）

    func chooseExportURL(suggestedName: String) -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedName
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        panel.title = String(localized: "导出备份")
        panel.prompt = String(localized: "导出")
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    func chooseImportURL() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.resolvesAliases = true
        panel.allowedContentTypes = [.json]
        panel.title = String(localized: "选择备份文件")
        panel.prompt = String(localized: "恢复")
        guard panel.runModal() == .OK else { return nil }
        return panel.urls.first
    }
}
