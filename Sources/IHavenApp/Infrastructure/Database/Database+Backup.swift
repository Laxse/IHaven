import Foundation
import GRDB

/// `WallpaperDatabase` 批量替换协议的 GRDB 实现（本地备份恢复专用）。
///
/// ⚠️ 破坏性操作：每条方法都在**单个事务**内先清空表再逐条 INSERT，任何一步失败整批回滚。
/// 只能由备份恢复流程在用户显式确认后调用，禁止用于日常 CRUD。
///
/// ⚠️ 沿用既有硬约束：`StatementArguments` 的 `[Element]` 构造器是 failable，
/// 必须把数组字面量直接交给 `arguments:`（走 `ExpressibleByArrayLiteral`），
/// 不能先 `let args = [...]` 再传 —— 后者会得到 nil 而不是报错。
extension GRDBWallpaperDatabase {
    func replaceAllFavorites(_ items: [Favorite]) throws {
        try db.write { db in
            try db.execute(sql: "DELETE FROM favorite")
            for fav in items {
                try db.execute(
                    sql: "INSERT INTO favorite (id, thumbnailURL, originalURL, addedAt) VALUES (?,?,?,?)",
                    arguments: [fav.id, fav.thumbnailURL?.absoluteString,
                                fav.originalURL.absoluteString, fav.addedAt.timeIntervalSince1970])
            }
        }
    }

    func replaceAllApplied(_ items: [AppliedWallpaper]) throws {
        try db.write { db in
            try db.execute(sql: "DELETE FROM applied")
            for item in items {
                try db.execute(sql: """
                    INSERT INTO applied
                        (id, thumbnailURL, originalURL, localPath, width, height, appliedAt)
                    VALUES (?,?,?,?,?,?,?)
                    """,
                    arguments: [item.id, item.thumbnailURL?.absoluteString,
                                item.originalURL.absoluteString, item.localPath,
                                item.width, item.height, item.appliedAt.timeIntervalSince1970])
            }
        }
    }

    func replaceAllImported(_ items: [ImportedWallpaper]) throws {
        try db.write { db in
            try db.execute(sql: "DELETE FROM imported")
            for item in items {
                try db.execute(sql: """
                    INSERT INTO imported
                        (id, fileName, filePath, thumbnailPath, kind, width, height,
                         duration, fileSize, addedAt)
                    VALUES (?,?,?,?,?,?,?,?,?,?)
                    """,
                    arguments: [item.id, item.fileName, item.filePath, item.thumbnailPath,
                                item.kind.rawValue, item.width, item.height, item.duration,
                                item.fileSize, item.addedAt.timeIntervalSince1970])
            }
        }
    }

    func replaceAllAlbums(_ albums: [Album], items: [(albumId: String, item: Favorite)]) throws {
        try db.write { db in
            // 先删成员再删相册头：即便将来加了外键也不会触发约束冲突。
            try db.execute(sql: "DELETE FROM album_item")
            try db.execute(sql: "DELETE FROM album")
            for album in albums {
                try db.execute(sql: "INSERT INTO album (id, name, createdAt) VALUES (?,?,?)",
                               arguments: [album.id, album.name, album.createdAt.timeIntervalSince1970])
            }
            for entry in items {
                try db.execute(sql: """
                    INSERT INTO album_item (albumId, wallpaperId, thumbnailURL, originalURL, addedAt)
                    VALUES (?,?,?,?,?)
                    """,
                    arguments: [entry.albumId, entry.item.id, entry.item.thumbnailURL?.absoluteString,
                                entry.item.originalURL.absoluteString,
                                entry.item.addedAt.timeIntervalSince1970])
            }
        }
    }

    func replaceAllSchedules(_ items: [WallpaperSchedule]) throws {
        try db.write { db in
            try db.execute(sql: "DELETE FROM schedule")
            for schedule in items {
                try db.execute(sql: """
                    INSERT INTO schedule
                    (id, name, isEnabled, mode, intervalMinutes, startMinute, endMinute,
                     weekdays, sourceKind, orderMode, cursor, lastRunAt, lastWallpaperID, createdAt,
                     targetDisplay, albumId)
                    VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
                    """,
                    arguments: [schedule.id, schedule.name, schedule.isEnabled, schedule.mode.rawValue,
                                schedule.intervalMinutes, schedule.startMinute, schedule.endMinute,
                                schedule.weekdays.map { String($0) }.joined(separator: ","),
                                schedule.source.rawValue, schedule.order.rawValue, schedule.cursor,
                                schedule.lastRunAt?.timeIntervalSince1970, schedule.lastWallpaperID,
                                schedule.createdAt.timeIntervalSince1970,
                                schedule.targetDisplay, schedule.albumID])
            }
        }
    }
}
