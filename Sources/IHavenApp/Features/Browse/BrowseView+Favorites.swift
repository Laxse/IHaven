import SwiftUI

/// 收藏库（PRD F6）：本地检索 + 多选批量 + 右键菜单。
///
/// 从 `BrowseView.swift` 的内联 `favoritesContent` 搬出：主文件已顶到 300 行上限，而本页签
/// 新增的搜索 / 选择状态与批量动作没有落脚之处。外部接线只需一行：
/// `case .favorites: favoritesContentV2`（见下方 extension）。
/// 所有过滤都在内存完成，输入搜索词不会触发 `viewModel.reload()` / 网络请求。
struct FavoritesView: View {
    @Bindable var viewModel: BrowseViewModel
    /// 「去发现壁纸」：回到发现页（由 BrowseView 提供，本视图不反向持有导航状态）。
    var onDiscover: () -> Void
    /// 单击卡片 → 进入详情页（二级页面）。
    var onOpen: (Favorite) -> Void
    /// 操作结果提示（成功 / 失败文案），由 BrowseView 弹 toast。
    var onMessage: (String) -> Void

    @State private var query = ""
    @State private var isSelecting = false
    @State private var selectedIDs: Set<String> = []
    @State private var albumTarget: LocalBatchAlbumTarget?

    private var filtered: [Favorite] {
        filterLocalItems(viewModel.favorites, query: query) { localSearchText($0.id, $0.addedAt) }
    }

    private var selectedItems: [Favorite] {
        viewModel.favorites.filter { selectedIDs.contains($0.id) }
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            if isSelecting {
                LocalSelectionBar(selectedCount: selectedIDs.count, removeLabel: "取消收藏",
                                  onSelectAll: { selectedIDs = Set(filtered.map(\.id)) },
                                  onDeselectAll: { selectedIDs.removeAll() },
                                  onSetWallpaper: batchSetWallpaper,
                                  onAddToAlbum: batchAddToAlbum,
                                  onRemove: batchRemove,
                                  onDone: { withAnimation { isSelecting = false; selectedIDs.removeAll() } })
            }
            Divider().foregroundStyle(IHaven.Color.border)
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(IHaven.Color.bg)
        .popover(item: $albumTarget) { target in
            LocalBatchAlbumPicker(viewModel: viewModel, wallpapers: target.wallpapers,
                                  onMessage: onMessage, onClose: { albumTarget = nil })
                .appLocale()
        }
    }

    @ViewBuilder
    private var content: some View {
        if viewModel.favorites.isEmpty {
            browseEmptyState(title: "还没有收藏",
                             body: "在瀑布流中悬停任意壁纸并点亮星标，或按 ⌘D。",
                             action: "去发现壁纸", onAction: onDiscover)
        } else if filtered.isEmpty {
            localNoResultsView(query: query) { query = "" }
        } else {
            ScrollView {
                MasonryView(items: filtered,
                            spacing: IHaven.Layout.masonryGap,
                            minColumnWidth: IHaven.Layout.masonryColMin,
                            aspectRatio: { _ in 1.6 }) { fav in
                    card(fav)
                }
                .padding(IHaven.Space.s6.rawValue)
            }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            LocalCollectionSearchBar(query: $query, shown: filtered.count, total: viewModel.favorites.count)
            Button {
                withAnimation { isSelecting.toggle(); if !isSelecting { selectedIDs.removeAll() } }
            } label: {
                Image(systemName: isSelecting ? "xmark.circle" : "checkmark.circle")
                Text(isSelecting ? "取消选择" : "选择")
            }
            .buttonStyle(.bordered)
            .help(isSelecting ? "退出选择模式" : "进入选择模式，可批量设为壁纸 / 加入相册 / 取消收藏")
            .accessibilityLabel(Text(isSelecting ? "取消选择" : "选择"))
        }
        .padding(.horizontal, IHaven.Space.s6.rawValue)
        .padding(.top, IHaven.Space.s4.rawValue)
    }

    private func card(_ fav: Favorite) -> some View {
        FavoriteCard(favorite: fav,
                     onOpen: { isSelecting ? toggle(fav.id) : onOpen(fav) },
                     onToggleFavorite: { remove(fav) },
                     onSetWallpaper: { setFromFavorite(fav) })
        .localSelectionOverlay(selectedIDs.contains(fav.id))
        .accessibilityLabel(Text("壁纸 \(fav.id)，\(selectedIDs.contains(fav.id) ? "已选中" : "未选中")"))
        .contextMenu {
            Button { setFromFavorite(fav) } label: { Label("设为壁纸", systemImage: "desktopcomputer") }
                .help("把这张壁纸设为桌面")
                .accessibilityLabel(Text("设为壁纸"))
            Button { albumTarget = LocalBatchAlbumTarget(wallpapers: [Wallpaper(previewFrom: fav)]) }
                label: { Label("加入相册", systemImage: "folder.badge.plus") }
                .help("把这张壁纸加入相册")
                .accessibilityLabel(Text("加入相册"))
            Button(role: .destructive) { remove(fav) } label: { Label("取消收藏", systemImage: "trash") }
                .help("从收藏库移除这张壁纸")
                .accessibilityLabel(Text("取消收藏"))
        }
    }

    private func toggle(_ id: String) {
        if selectedIDs.contains(id) { selectedIDs.remove(id) } else { selectedIDs.insert(id) }
    }

    private func remove(_ fav: Favorite) {
        if viewModel.batchRemoveFavorites(ids: [fav.id]) {
            selectedIDs.remove(fav.id)
            viewModel.loadFavorites()
            onMessage(String(localized: "已取消收藏"))
        } else {
            onMessage(String(localized: "取消收藏失败，已回滚，请重试"))
        }
    }

    private func setFromFavorite(_ fav: Favorite) {
        Task { onMessage((await viewModel.setWallpaperFromFavorite(fav)) ?? String(localized: "已设为壁纸")) }
    }

    // MARK: - 批量（串行，不并发打 API）

    private func batchSetWallpaper() {
        let chosen = selectedItems
        Task {
            var failed = 0
            for fav in chosen { if await viewModel.setWallpaperFromFavorite(fav) != nil { failed += 1 } }
            onMessage(failed == 0
                ? String(localized: "已将 \(chosen.count) 张设为壁纸")
                : String(localized: "\(failed) 张设置失败，其余已设为壁纸"))
        }
    }

    private func batchRemove() {
        let ids = selectedItems.map(\.id)
        if viewModel.batchRemoveFavorites(ids: ids) {
            selectedIDs.removeAll()
            viewModel.loadFavorites()
            onMessage(String(localized: "已取消收藏 \(ids.count) 张"))
        } else {
            onMessage(String(localized: "取消收藏失败，已回滚，请重试"))
        }
    }

    private func batchAddToAlbum() {
        albumTarget = LocalBatchAlbumTarget(wallpapers: selectedItems.map { Wallpaper(previewFrom: $0) })
    }
}

// MARK: - 接线

extension BrowseView {
    /// 收藏页签入口。正在改 `BrowseView.swift` 的一路只需把
    /// `case .favorites: favoritesContent` 改为 `case .favorites: favoritesContentV2`。
    var favoritesContentV2: some View {
        FavoritesView(viewModel: viewModel,
                      onDiscover: { select(.discover) },
                      onOpen: { detailSource = .favorites; detail = Wallpaper(previewFrom: $0) },
                      onMessage: { showToast($0) })
    }
}
