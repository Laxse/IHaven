import Foundation

/// 全局热键的装配（#68）。放在 App 层：它要把 `GlobalHotkeyManager`（Platform）的
/// 「换一张」接到 `BrowseViewModel` / `LocalLibraryViewModel`（Feature）上 —— 这正是
/// 「入口只装配」的活，Feature 层不该知道热键，Platform 层不该知道 ViewModel。
///
/// 由 `IHavenApp.bootstrap()` 在 ViewModel 就绪后调用一次（见 `IHavenApp.swift`）。
enum GlobalHotkeys {
    /// 注入「换一张」动作并启动热键监听。viewModel / library 传可空是为让调用点保持一行；
    /// 两者在 bootstrap 里刚赋值，正常非空，空则热键静默不装（不影响其余功能）。
    @MainActor
    static func install(viewModel: BrowseViewModel?, library: LocalLibraryViewModel?) {
        guard let viewModel, let library else { return }
        // 与菜单栏面板同一条优先级：结果集 → 收藏 → 本地导入。
        // 同一个闭包同时喂给全局热键与 App Intent，保证「换一张」只有一份实现。
        let shuffle: () async -> String? = {
            if let wp = viewModel.randomShuffleCandidate() {
                return await viewModel.setAsWallpaper(wp)
            }
            if library.images.isEmpty { library.load() }
            if let item = library.images.randomElement() {
                return await library.setAsWallpaper(item)
            }
            return String(localized: "没有可换的壁纸，先在主窗口浏览或搜索。")
        }
        GlobalHotkeyManager.shared.onShuffle = shuffle
        let randomFavorite: () async -> String? = {
            // 用户可能没打开过收藏页，先以数据库为准刷新一次再随机（不改 loadState）。
            viewModel.syncFavoritesFromDatabase()
            guard let fav = viewModel.favorites.randomElement() else {
                return String(localized: "还没有收藏，先收藏几张壁纸。")
            }
            // 项目内既有的 Favorite → Wallpaper 转换（path 取收藏的原图 URL）。
            return await viewModel.setAsWallpaper(Wallpaper(previewFrom: fav))
        }
        let switchAlbum: (String) async -> String? = { rawName in
            let target = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !target.isEmpty else {
                return String(localized: "请提供要切换的相册名称。")
            }
            viewModel.loadAlbums()
            guard let album = viewModel.albums.first(where: {
                $0.name.compare(target, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
            }) else {
                return String(localized: "未找到对应相册，请检查相册名称。")
            }
            guard let item = viewModel.albumItems(albumId: album.id).randomElement() else {
                return String(localized: "该相册里还没有壁纸。")
            }
            return await viewModel.setAsWallpaper(Wallpaper(previewFrom: item))
        }
        AppActions.install(shuffle: shuffle, randomFavorite: randomFavorite, switchAlbum: switchAlbum)
        GlobalHotkeyManager.shared.start()
    }
}
