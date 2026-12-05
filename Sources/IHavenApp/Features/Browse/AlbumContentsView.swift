import SwiftUI

/// 单个相册的内容视图：瀑布流展示成员，支持「设为壁纸」与「从相册移除」。
///
/// 复用 `FavoriteCard`（成员本就是 `Favorite`）；卡上的星标动作在此语境下意为「从相册移除」，
/// 与收藏页的取消收藏区分（相册是独立的组织层，见 `Album.swift` 说明）。
///
/// 拆成独立文件：`AlbumsView` 已把列表 + 新建 + 删除写完，内容视图再塞进去会破 ADR-009 的 300 行。
/// 搜索 / 多选 / 批量同样只走本地内存与数据库，不发任何网络请求。
struct AlbumContentsView: View {
    let album: Album
    @Bindable var viewModel: BrowseViewModel
    var onBack: () -> Void
    /// 带上 `Album`：详情页的 `←` `→` 要在这个相册的成员里翻，光给 `Favorite` 反查不到范围。
    var onOpen: (Album, Favorite) -> Void
    var onMessage: (String) -> Void
    @State private var items: [Favorite] = []
    @State private var query = ""
    @State private var isSelecting = false
    @State private var selectedIDs: Set<String> = []
    @State private var albumTarget: LocalBatchAlbumTarget?

    private var filtered: [Favorite] {
        filterLocalItems(items, query: query) { localSearchText($0.id, $0.addedAt) }
    }

    private var selectedItems: [Favorite] {
        items.filter { selectedIDs.contains($0.id) }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            HStack(spacing: 8) {
                LocalCollectionSearchBar(query: $query, shown: filtered.count, total: items.count)
                Button {
                    withAnimation { isSelecting.toggle(); if !isSelecting { selectedIDs.removeAll() } }
                } label: {
                    Image(systemName: isSelecting ? "xmark.circle" : "checkmark.circle")
                    Text(isSelecting ? "取消选择" : "选择")
                }
                .buttonStyle(.bordered)
                .help(isSelecting ? "退出选择模式" : "进入选择模式，可批量设为壁纸 / 加入相册 / 移除")
                .accessibilityLabel(Text(isSelecting ? "取消选择" : "选择"))
            }
            .padding(.horizontal, IHaven.Space.s6.rawValue)
            .padding(.top, IHaven.Space.s4.rawValue)
            if isSelecting {
                LocalSelectionBar(selectedCount: selectedIDs.count, removeLabel: "从相册移除",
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
        .task { reload() }
        .popover(item: $albumTarget) { target in
            LocalBatchAlbumPicker(viewModel: viewModel, wallpapers: target.wallpapers,
                                  onMessage: onMessage, onClose: { albumTarget = nil })
                .appLocale()
        }
    }

    @ViewBuilder
    private var content: some View {
        if items.isEmpty {
            browseEmptyState(title: "这个相册还是空的",
                             body: "去发现壁纸或收藏里，点开任意壁纸选「加入相册」即可。",
                             action: "返回") { onBack() }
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

    private var header: some View {
        HStack(spacing: 8) {
            BrowseIconButton(systemName: "chevron.left", help: "返回") { onBack() }
            Text(album.name)
                .font(IHaven.Font.system(.lg, IHaven.Font.weightAnnounce))
                .foregroundStyle(IHaven.Color.fg)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, IHaven.Space.s6.rawValue)
        .frame(height: IHaven.Layout.detailHeaderHeight)
    }

    private func card(_ fav: Favorite) -> some View {
        FavoriteCard(favorite: fav,
                     onOpen: { isSelecting ? toggle(fav.id) : onOpen(album, fav) },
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
                .help("把这张壁纸也加入其它相册")
                .accessibilityLabel(Text("加入相册"))
            Button(role: .destructive) { remove(fav) } label: { Label("从相册移除", systemImage: "trash") }
                .help("从「\(album.name)」移除这张壁纸")
                .accessibilityLabel(Text("从相册移除"))
        }
    }

    private func toggle(_ id: String) {
        if selectedIDs.contains(id) { selectedIDs.remove(id) } else { selectedIDs.insert(id) }
    }

    private func reload() {
        items = viewModel.albumItems(albumId: album.id)
    }

    private func remove(_ fav: Favorite) {
        if viewModel.batchRemoveFromAlbum(albumId: album.id, ids: [fav.id]) {
            selectedIDs.remove(fav.id)
            reload()
            onMessage(String(localized: "已从相册移除"))
        } else {
            onMessage(String(localized: "移除失败，已回滚，请重试"))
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
        if viewModel.batchRemoveFromAlbum(albumId: album.id, ids: ids) {
            selectedIDs.removeAll()
            reload()
            onMessage(String(localized: "已从相册移除 \(ids.count) 张"))
        } else {
            onMessage(String(localized: "移除失败，已回滚，请重试"))
        }
    }

    private func batchAddToAlbum() {
        albumTarget = LocalBatchAlbumTarget(wallpapers: selectedItems.map { Wallpaper(previewFrom: $0) })
    }
}
