import SwiftUI

/// 侧栏「时间线」：把「已设置」记录按设置日期分组、倒序呈现的时间轴视图。
///
/// 与「已设置」(`AppliedWallpapersView`) 共用同一份本地 `applied` 数据，只是换了呈现方式——
/// 按天聚合后，用户可以回看「某一天用了哪些壁纸」。数据层零新增（applied 已按 appliedAt 倒序），
/// 纯展示重组。卡片复用 `AppliedWallpaperCard`，单击进详情、hover 可重新设置 / 移除记录。
/// 搜索先过滤再分组（纯内存，不打网络）；选择与批量语义与「已设置」页完全一致。
struct AppliedTimelineView: View {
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

    /// 按「设置日期」聚合并倒序：键是当天零点，值是当天的记录（保持 appliedAt 倒序）。
    private var sections: [(date: Date, items: [AppliedWallpaper])] {
        let cal = Calendar.current
        let grouped = Dictionary(grouping: filtered) { cal.startOfDay(for: $0.appliedAt) }
        return grouped
            .sorted { $0.key > $1.key }
            .map { (date: $0.key, items: $0.value.sorted { $0.appliedAt > $1.appliedAt }) }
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
                             body: "把任意壁纸设为桌面后，这里会留下按日期排列的记录，可随时回看或一键重新设置。",
                             action: "去发现壁纸", onAction: onDiscover)
        } else if filtered.isEmpty {
            localNoResultsView(query: query) { query = "" }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: IHaven.Space.s7.rawValue) {
                    ForEach(sections, id: \.date) { timelineSection($0) }
                        .padding(IHaven.Space.s6.rawValue)
                }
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

    private func timelineSection(_ section: (date: Date, items: [AppliedWallpaper])) -> some View {
        VStack(alignment: .leading, spacing: IHaven.Space.s4.rawValue) {
            HStack(spacing: IHaven.Space.s3.rawValue) {
                Text(section.date.formatted(.dateTime.year().month().day().weekday()))
                    .font(IHaven.Font.system(.md, IHaven.Font.weightEmphasize))
                    .foregroundStyle(IHaven.Color.fg)
                Text("\(section.items.count) 张")
                    .font(IHaven.Font.system(.xs))
                    .foregroundStyle(IHaven.Color.meta)
            }
            MasonryView(items: section.items,
                        spacing: IHaven.Layout.masonryGap,
                        minColumnWidth: IHaven.Layout.masonryColMin,
                        aspectRatio: { item in
                            item.width > 0 && item.height > 0
                                ? CGFloat(item.width) / CGFloat(item.height) : 1.6
                        }) { item in
                card(item)
            }
        }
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
