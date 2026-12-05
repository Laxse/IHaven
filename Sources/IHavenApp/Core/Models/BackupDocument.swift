import Foundation

/// 本地备份文档（一次全量导出的 JSON 结构）。
///
/// 纯本地：只由用户通过保存面板写到自选位置，恢复时只从用户选中的本地文件读，
/// 全程不联网、不上传（README Privacy）。`version` 是格式版本，恢复时只接受 1 ——
/// 未来格式变更必须递增，避免旧备份被新代码误读成另一套字段语义。
public struct BackupDocument: Codable, Sendable {
    /// 当前格式版本。递增时必须同步更新 `BackupService` 的兼容判断。
    public static let currentVersion = 1

    public let version: Int
    public let exportedAt: Date
    public let favorites: [Favorite]
    public let applied: [AppliedWallpaper]
    public let imported: [ImportedWallpaper]
    public let albums: [Album]
    public let albumItems: [AlbumBackupItem]
    public let schedules: [WallpaperSchedule]
    /// 导出时的搜索快照。当前版本没有持久化源，恒为 nil —— 字段先占位，
    /// 免得将来要存时再改格式版本号。
    public let lastQuery: BrowseQuery?

    public init(version: Int = BackupDocument.currentVersion,
                exportedAt: Date = Date(),
                favorites: [Favorite] = [],
                applied: [AppliedWallpaper] = [],
                imported: [ImportedWallpaper] = [],
                albums: [Album] = [],
                albumItems: [AlbumBackupItem] = [],
                schedules: [WallpaperSchedule] = [],
                lastQuery: BrowseQuery? = nil) {
        self.version = version
        self.exportedAt = exportedAt
        self.favorites = favorites
        self.applied = applied
        self.imported = imported
        self.albums = albums
        self.albumItems = albumItems
        self.schedules = schedules
        self.lastQuery = lastQuery
    }
}

/// 相册成员在备份里的扁平表示：`album_item` 表的行 + 自带缩略图 / 原图 URL 的 `Favorite`。
/// 不用 `[albumId: [Favorite]]` 字典：JSON 的 key 必须是 String，且扁平数组恢复时逐条 INSERT 更直接。
public struct AlbumBackupItem: Codable, Sendable {
    public let albumId: String
    public let item: Favorite

    public init(albumId: String, item: Favorite) {
        self.albumId = albumId
        self.item = item
    }
}
