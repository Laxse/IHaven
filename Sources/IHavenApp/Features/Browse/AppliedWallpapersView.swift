import SwiftUI

/// 侧栏「已设置」：已设为桌面壁纸的历史记录（按设置时间倒序），可「重新设置」/「移除记录」。
///
/// 数据源是本地 `applied` 表（`WallpaperDatabase.applied()`），与「收藏」同构：只存 URL 与本地路径，
/// 重新设置优先复用已下载的本地文件（见 `BrowseViewModel.reapply`）。
/// 搜索是纯内存过滤（`filterLocalItems`），任何输入都不会打网络请求（PRD F6 验收线）。
struct AppliedWallpapersView: View {
    @Bindable var viewModel: BrowseViewModel
    /// 「去发现壁纸」：回到发现页（由 BrowseView 提供，本视图不反向持有导航状态）。
    var onDiscover: () -> Void
    /// 单击卡片 → 进入详情页（二级页面）。
    var onOpen: (AppliedWallpaper) -> Void
    /// 操作结果提示（成功 / 失败文案），由 BrowseView 弹 toast。
    var onMessage: (String) -> Void

    @State private var query = ""
    @State private var isSelecting = false
    @State private var selectedIDs: Set<String> = []
    @State private var albumTarget: LocalBatchAlbumTarget?

    private var filtered: [AppliedWallpaper] {
        filterLocalItems(viewModel.applied, query: query) { localSearchText($0.id, $0.appliedAt) }
    }

    private var selectedItems: [AppliedWallpaper] {
        viewModel.applied.filter { selectedIDs.contains($0.id) }
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            if isSelecting {
                LocalSelectionBar(selectedCount: selectedIDs.count, removeLabel: "从已设置移除",
                                  onSelectAll: { selectedIDs = Set(filtered.map(\.id)) },
                                  onDeselectAll: { selectedIDs.removeAll() },
                                  onSetWallpaper: batchReapply,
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
        if viewModel.applied.isEmpty {
            browseEmptyState(title: "还没有设置过壁纸",
                             body: "把任意壁纸设为桌面后，这里会留下记录，可随时一键重新设置。",
                             action: "去发现壁纸", onAction: onDiscover)
        } else if filtered.isEmpty {
            localNoResultsView(query: query) { query = "" }
        } else {
            ScrollView {
                MasonryView(items: filtered,
                            spacing: IHaven.Layout.masonryGap,
                            minColumnWidth: IHaven.Layout.masonryColMin,
                            aspectRatio: { item in
                                // 从收藏设置的记录不持有尺寸（0）→ 退回 16:10，避免 0 除。
                                item.width > 0 && item.height > 0
                                    ? CGFloat(item.width) / CGFloat(item.height) : 1.6
                            }) { item in
                    card(item)
                }
                .padding(IHaven.Space.s6.rawValue)
            }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            LocalCollectionSearchBar(query: $query, shown: filtered.count, total: viewModel.applied.count)
            Button {
                withAnimation { isSelecting.toggle(); if !isSelecting { selectedIDs.removeAll() } }
            } label: {
                Image(systemName: isSelecting ? "xmark.circle" : "checkmark.circle")
                Text(isSelecting ? "取消选择" : "选择")
            }
            .buttonStyle(.bordered)
            .help(isSelecting ? "退出选择模式" : "进入选择模式，可批量重新设置 / 移除 / 加入相册")
            .accessibilityLabel(Text(isSelecting ? "取消选择" : "选择"))
        }
        .padding(.horizontal, IHaven.Space.s6.rawValue)
        .padding(.top, IHaven.Space.s4.rawValue)
    }

    private func card(_ item: AppliedWallpaper) -> some View {
        AppliedWallpaperCard(item: item,
                             onOpen: { isSelecting ? toggle(item.id) : onOpen(item) },
                             onReapply: { reapply(item) },
                             onRemove: { remove(item) })
        .localSelectionOverlay(selectedIDs.contains(item.id))
        .accessibilityLabel(Text("壁纸 \(item.id)，\(selectedIDs.contains(item.id) ? "已选中" : "未选中")"))
        .contextMenu {
            Button { reapply(item) } label: { Label("重新设为壁纸", systemImage: "desktopcomputer") }
                .help("重新设为壁纸")
                .accessibilityLabel(Text("重新设为壁纸"))
            Button { albumTarget = LocalBatchAlbumTarget(wallpapers: [Wallpaper(previewFrom: item)]) }
                label: { Label("加入相册", systemImage: "folder.badge.plus") }
                .help("把这张壁纸加入相册")
                .accessibilityLabel(Text("加入相册"))
            Button(role: .destructive) { remove(item) } label: { Label("从已设置移除", systemImage: "trash") }
                .help("从已设置中移除这条记录")
                .accessibilityLabel(Text("从已设置移除"))
        }
    }

    private func toggle(_ id: String) {
        if selectedIDs.contains(id) { selectedIDs.remove(id) } else { selectedIDs.insert(id) }
    }

    private func reapply(_ item: AppliedWallpaper) {
        Task { onMessage((await viewModel.reapply(item)) ?? String(localized: "已重新设为壁纸")) }
    }

    private func remove(_ item: AppliedWallpaper) {
        if viewModel.batchRemoveApplied(ids: [item.id]) {
            selectedIDs.remove(item.id)
            onMessage(String(localized: "已从已设置移除"))
        } else {
            onMessage(String(localized: "移除失败，已回滚，请重试"))
        }
    }

    // MARK: - 批量（串行，不并发打 API）

    private func batchReapply() {
        let items = selectedItems
        Task {
            var failed = 0
            for item in items { if await viewModel.reapply(item) != nil { failed += 1 } }
            onMessage(failed == 0
                ? String(localized: "已将 \(items.count) 张重新设为壁纸")
                : String(localized: "\(failed) 张设置失败，其余已设为壁纸"))
        }
    }

    private func batchRemove() {
        let ids = selectedItems.map(\.id)
        if viewModel.batchRemoveApplied(ids: ids) {
            selectedIDs.removeAll()
            onMessage(String(localized: "已从已设置移除 \(ids.count) 张"))
        } else {
            onMessage(String(localized: "移除失败，已回滚，请重试"))
        }
    }

    private func batchAddToAlbum() {
        albumTarget = LocalBatchAlbumTarget(wallpapers: selectedItems.map { Wallpaper(previewFrom: $0) })
    }
}

/// 已设置卡：复用瀑布流布局；hover 浮层为「重新设置」+「移除记录」，左下角常驻分辨率与设置时间。
/// 单击整卡 → 进入详情页（二级页面），与发现页 `WallpaperCard` 同款交互。
struct AppliedWallpaperCard: View {
    let item: AppliedWallpaper
    /// 单击整卡 → 进入详情页（二级页面）。
    var onOpen: () -> Void
    var onReapply: () -> Void
    var onRemove: () -> Void
    @State private var hovered = false

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                // 手势挂在缩略图层：hover 浮层里的快捷按钮在它上层，会先吃到点击，两者不打架。
                ThumbnailImage(url: item.thumbnailURL)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                    .onTapGesture(perform: onOpen)
                if hovered { hoverDecoration.transition(.opacity) }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: IHaven.Radius.lg.rawValue, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: IHaven.Radius.lg.rawValue, style: .continuous)
            .stroke(IHaven.Color.borderSoft, lineWidth: 1))
        // 快捷按钮必须是独立的最外层 overlay（见 `WallpaperCard` 的命中注释），不能放进禁用层。
        .overlay(alignment: .topTrailing) {
            if hovered {
                HStack(spacing: 6) {
                    Button(action: onReapply) {
                        Image(systemName: "desktopcomputer").foregroundStyle(.white)
                    }
                    .frame(width: IHaven.Layout.hitPointerMin, height: IHaven.Layout.hitPointerMin)
                    .buttonStyle(.borderless)
                    .help("重新设为壁纸")
                    .accessibilityLabel(Text("重新设为壁纸"))
                    Button(action: onRemove) {
                        Image(systemName: "trash").foregroundStyle(.white)
                    }
                    .frame(width: IHaven.Layout.hitPointerMin, height: IHaven.Layout.hitPointerMin)
                    .buttonStyle(.borderless)
                    .help("从已设置中移除")
                    .accessibilityLabel(Text("从已设置中移除"))
                }
                .padding(8)
            }
        }
        .overlay(alignment: .bottomLeading) {
            HStack(spacing: 6) {
                if let res = item.resolutionText {
                    Text(res)
                    Text("·")
                }
                Text(item.appliedAt.formatted(.dateTime.month().day().hour().minute()))
            }
            .font(IHaven.Font.system(.xs))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(Color.black.opacity(0.55))
            .clipShape(RoundedRectangle(cornerRadius: IHaven.Radius.sm.rawValue, style: .continuous))
            .padding(8)
            // 信息条不拦截点击，穿透到下面的缩略图（整卡单击进详情）。
            .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .animation(IHaven.Motion.fast, value: hovered)
    }

    /// 纯装饰层：渐变。**整体不吃命中**，点击穿透到下面的缩略图。
    private var hoverDecoration: some View {
        LinearGradient(colors: [.black.opacity(0.45), .clear, .black.opacity(0.6)],
                      startPoint: .top, endPoint: .bottom)
        .allowsHitTesting(false)
    }
}
