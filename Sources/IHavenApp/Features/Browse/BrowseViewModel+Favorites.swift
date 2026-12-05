import Foundation

/// 「从收藏直接设壁纸」（PRD F6 / F3）。
///
/// 单独成文件：`BrowseViewModel.swift` 已逼近 ADR-009 的 300 行上限，而 extension 分文件后
/// 各文件单独计行数 —— 这是不触门禁的唯一落点。
extension BrowseViewModel {
    /// 从收藏项直接设置壁纸（收藏视图与菜单栏面板共用；下载 originalURL 后调用引擎）。
    func setWallpaperFromFavorite(_ fav: Favorite) async -> String? {
        do {
            let file = try await localOrDownload(fav.originalURL)
            try wallpaperEngine.setWallpaper(fileURL: file, for: WallpaperTarget.resolveScreen(),
                                             mode: WallpaperTarget.fillMode(),
                                             // Favorite 不存主色（见 FavoriteCard 注释），用中性回退。
                                             fillColor: WallpaperTarget.neutralFillColor())
            // Favorite 不持有尺寸（见 FavoriteCard 注释），尺寸记 0 → 卡片不显示分辨率。
            recordApplied(id: fav.id, thumbnailURL: fav.thumbnailURL, originalURL: fav.originalURL,
                          localPath: file.path, width: 0, height: 0)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    // MARK: - 批量（PRD F6：全部成功或全部失败并回滚）

    /// 批量取消收藏：先快照，逐个删，读回校验；任一张没删掉就把快照整批写回。
    /// 返回 true 表示整批成功，false 表示已回滚到操作前状态。
    func batchRemoveFavorites(ids: [String]) -> Bool {
        let snapshot = (try? database.favorites()) ?? []
        do {
            for id in ids { try database.removeFavorite(id: id) }
        } catch {
            restoreFavorites(snapshot)
            return false
        }
        let remaining = Set(((try? database.favorites()) ?? []).map(\.id))
        guard Set(ids).isDisjoint(with: remaining) else {
            restoreFavorites(snapshot)
            return false
        }
        favoriteIDs = remaining
        return true
    }

    /// 批量从「已设置」移除：同样先快照再整批校验，失败回滚。
    func batchRemoveApplied(ids: [String]) -> Bool {
        let snapshot = (try? database.applied()) ?? []
        do {
            for id in ids { try database.removeApplied(id: id) }
        } catch {
            restoreApplied(snapshot)
            return false
        }
        let remaining = Set(((try? database.applied()) ?? []).map(\.id))
        guard Set(ids).isDisjoint(with: remaining) else {
            restoreApplied(snapshot)
            return false
        }
        applied = (try? database.applied()) ?? []
        return true
    }

    private func restoreFavorites(_ snapshot: [Favorite]) {
        let current = Set(((try? database.favorites()) ?? []).map(\.id))
        for fav in snapshot where !current.contains(fav.id) { try? database.addFavorite(fav) }
        favoriteIDs = Set(((try? database.favorites()) ?? []).map(\.id))
    }

    private func restoreApplied(_ snapshot: [AppliedWallpaper]) {
        let current = Set(((try? database.applied()) ?? []).map(\.id))
        for item in snapshot where !current.contains(item.id) { try? database.addApplied(item) }
        applied = (try? database.applied()) ?? []
    }
}
