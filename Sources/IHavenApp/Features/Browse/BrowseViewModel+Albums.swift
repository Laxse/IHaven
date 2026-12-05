import Foundation

/// 相册（F-组织）：把收藏 / 任意壁纸按主题分组的本地组织层。
///
/// 单独成文件：`BrowseViewModel.swift` 已逼近 ADR-009 的 300 行上限，extension 分文件后
/// 各文件单独计行数 —— 这是不触门禁的唯一落点（与 `BrowseViewModel+Favorites.swift` 同路子）。
extension BrowseViewModel {
    /// 载入相册列表（侧栏「相册」视图用）。
    /// `albums` 的存储属性定义在主类 `BrowseViewModel.swift`，此处仅做加载入口。
    func loadAlbums() {
        albums = (try? database.albums()) ?? []
        loadState = .loaded
    }

    /// 新建相册（返回创建后的相册；id 由调用方生成，便于 UI 立即选中）。
    func createAlbum(name: String) -> Album {
        let album = Album(id: UUID().uuidString, name: name.trimmingCharacters(in: .whitespaces),
                          createdAt: Date())
        try? database.addAlbum(album)
        loadAlbums()
        return album
    }

    /// 删除相册（连带删除其成员）。
    func removeAlbum(id: String) {
        try? database.removeAlbum(id: id)
        loadAlbums()
    }

    /// 取相册内的成员（按加入时间倒序），供相册内容视图渲染。
    func albumItems(albumId: String) -> [Favorite] {
        (try? database.albumItems(albumId: albumId)) ?? []
    }

    /// 把一张壁纸加入相册（成员自带缩略图 / 原图 URL，独立于收藏存在）。
    func addToAlbum(albumId: String, wallpaper: Wallpaper) {
        let item = Favorite(id: wallpaper.id,
                            thumbnailURL: wallpaper.aspectThumb,
                            originalURL: wallpaper.path,
                            addedAt: Date())
        try? database.addAlbumItem(albumId: albumId, item: item)
    }

    /// 从相册移除一张壁纸。
    func removeFromAlbum(albumId: String, wallpaperId: String) {
        try? database.removeAlbumItem(albumId: albumId, wallpaperId: wallpaperId)
    }

    /// 一张壁纸被哪些相册收录（详情页「加入相册」反查勾选态）。
    func albumIDsContaining(wallpaperId: String) -> Set<String> {
        Set((try? database.albumIDs(forWallpaper: wallpaperId)) ?? [])
    }

    /// 某相册内的壁纸 id 集合（用于相册内容视图的收藏态反查等）。
    func albumItemIDs(albumId: String) -> Set<String> {
        Set(albumItems(albumId: albumId).map(\.id))
    }

    // MARK: - 批量（PRD F6：全部成功或全部失败并回滚）

    /// 把一批壁纸加入同一相册：先快照成员，逐个写，读回校验；失败整批回滚。
    /// 复用 `addToAlbum` 的同一条写库入口，只把「单张」换成「整批」。
    func batchAddToAlbum(albumId: String, wallpapers: [Wallpaper]) -> Bool {
        let snapshot = (try? database.albumItems(albumId: albumId)) ?? []
        let wanted = wallpapers.map {
            Favorite(id: $0.id, thumbnailURL: $0.aspectThumb, originalURL: $0.path, addedAt: Date())
        }
        do {
            for item in wanted where !Set(snapshot.map(\.id)).contains(item.id) {
                try database.addAlbumItem(albumId: albumId, item: item)
            }
        } catch {
            restoreAlbumItems(albumId: albumId, snapshot: snapshot)
            return false
        }
        let after = albumItemIDs(albumId: albumId)
        guard wanted.allSatisfy({ after.contains($0.id) }) else {
            restoreAlbumItems(albumId: albumId, snapshot: snapshot)
            return false
        }
        return true
    }

    /// 从相册批量移除成员：先快照再整批校验，失败回滚。
    func batchRemoveFromAlbum(albumId: String, ids: [String]) -> Bool {
        let snapshot = (try? database.albumItems(albumId: albumId)) ?? []
        do {
            for id in ids { try database.removeAlbumItem(albumId: albumId, wallpaperId: id) }
        } catch {
            restoreAlbumItems(albumId: albumId, snapshot: snapshot)
            return false
        }
        let remaining = albumItemIDs(albumId: albumId)
        guard Set(ids).isDisjoint(with: remaining) else {
            restoreAlbumItems(albumId: albumId, snapshot: snapshot)
            return false
        }
        return true
    }

    private func restoreAlbumItems(albumId: String, snapshot: [Favorite]) {
        let snapshotIDs = Set(snapshot.map(\.id))
        for id in albumItemIDs(albumId: albumId).subtracting(snapshotIDs) {
            try? database.removeAlbumItem(albumId: albumId, wallpaperId: id)
        }
        let current = albumItemIDs(albumId: albumId)
        for item in snapshot where !current.contains(item.id) {
            try? database.addAlbumItem(albumId: albumId, item: item)
        }
    }

    /// 批量删除相册（连带成员）：先快照相册头与成员，失败整批回滚。
    func batchRemoveAlbums(ids: [String]) -> Bool {
        let snapshotAlbums = (try? database.albums()) ?? []
        var snapshotItems: [(albumId: String, items: [Favorite])] = []
        for album in snapshotAlbums where ids.contains(album.id) {
            snapshotItems.append((albumId: album.id, items: (try? database.albumItems(albumId: album.id)) ?? []))
        }
        do {
            for id in ids { try database.removeAlbum(id: id) }
        } catch {
            restoreAlbums(snapshotAlbums, snapshotItems: snapshotItems)
            return false
        }
        let remaining = Set(((try? database.albums()) ?? []).map(\.id))
        guard Set(ids).isDisjoint(with: remaining) else {
            restoreAlbums(snapshotAlbums, snapshotItems: snapshotItems)
            return false
        }
        loadAlbums()
        return true
    }

    private func restoreAlbums(_ albums: [Album], snapshotItems: [(albumId: String, items: [Favorite])]) {
        let current = Set(((try? database.albums()) ?? []).map(\.id))
        for album in albums where !current.contains(album.id) { try? database.addAlbum(album) }
        for entry in snapshotItems {
            let existing = Set(((try? database.albumItems(albumId: entry.albumId)) ?? []).map(\.id))
            for item in entry.items where !existing.contains(item.id) {
                try? database.addAlbumItem(albumId: entry.albumId, item: item)
            }
        }
        loadAlbums()
    }
}
