import SwiftUI

/// 侧栏（208px，chrome 底 + 1px hairline）。从 `BrowseView` 拆出：该文件已到 295 行，
/// 逼近单文件 300 行的门禁上限（ADR-009），而侧栏是纯展示 + 一个回调，拆出去零风险。
struct BrowseSidebar: View {
    let nav: NavItem
    var onSelect: (NavItem) -> Void

    /// 已保存的搜索，由上层注入；默认空，现有调用点零改动。
    var savedSearches: [SavedSearch] = []
    /// 点击某条已保存搜索：上层应用其 query。
    var onSavedSearch: ((SavedSearch) -> Void)? = nil
    /// 点击「查看全部…」：上层弹出 SavedSearchesView。
    var onManageSavedSearches: (() -> Void)? = nil

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                sidebarRow(.discover)
                sidebarDivider
                sidebarRow(.general); sidebarRow(.anime); sidebarRow(.people)
                sidebarDivider
                savedSearchesSection
                sidebarDivider
                sidebarRow(.favorites); sidebarRow(.wallpaperSet); sidebarRow(.timeline); sidebarRow(.albums)
                sidebarDivider
                sidebarRow(.live); sidebarRow(.import)
                sidebarDivider
                sidebarRow(.settings)
            }
            .padding(.vertical, 8)
        }
        // 先固定宽度再填充高度，保证 ScrollView 恰好 208px、不溢出挤偏主区
        .frame(width: IHaven.Layout.sidebarWidth)
        .frame(maxHeight: .infinity)
        .background(IHaven.Color.bgChrome)
        .overlay(alignment: .trailing) {
            Rectangle().fill(IHaven.Color.border).frame(width: 1)
        }
    }

    /// 「已保存的搜索」分区：最多 5 条，超出给「查看全部…」。
    /// 仍是 ScrollView + Button，不用 `List(selection:)` 抢键盘焦点（搜索框要能输入）。
    @ViewBuilder
    private var savedSearchesSection: some View {
        HStack(spacing: 4) {
            Text("已保存的搜索")
                .font(IHaven.Font.system(.xs, IHaven.Font.weightEmphasize))
                .foregroundStyle(IHaven.Color.meta)
            Spacer(minLength: 0)
            if let onManageSavedSearches {
                Button { onManageSavedSearches() } label: {
                    Image(systemName: savedSearches.isEmpty ? "plus" : "slider.horizontal.3")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(IHaven.Color.meta)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("管理已保存的搜索")
                .accessibilityLabel("管理已保存的搜索")
            }
        }
        .padding(.horizontal, IHaven.Space.s4.rawValue)
        .padding(.top, IHaven.Space.s2.rawValue)
        if !savedSearches.isEmpty {
            ForEach(savedSearches.prefix(5)) { item in
                Button { onSavedSearch?(item) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: item.isSmartAlbum ? "rectangle.stack" : "magnifyingglass")
                            .font(.system(size: IHaven.Icon.sm))
                            .foregroundStyle(IHaven.Color.fg2)
                            .frame(width: 20, alignment: .center)
                        Text(item.smartAlbumName ?? item.name)
                            .font(IHaven.Font.system(.md))
                            .foregroundStyle(IHaven.Color.fg2)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, IHaven.Space.s4.rawValue)
                    .frame(height: IHaven.Layout.rowHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(item.summary)
                .accessibilityLabel(item.isSmartAlbum ? "智能相册 \(item.name)" : item.name)
                .padding(.horizontal, IHaven.Space.s4.rawValue)
            }
            if savedSearches.count > 5, let onManageSavedSearches {
                Button { onManageSavedSearches() } label: {
                    HStack(spacing: 6) {
                        Text("查看全部…").font(IHaven.Font.system(.sm)).foregroundStyle(IHaven.Color.focus)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, IHaven.Space.s4.rawValue)
                    .frame(height: IHaven.Layout.rowHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("查看全部已保存的搜索")
                .padding(.horizontal, IHaven.Space.s4.rawValue)
            }
        }
    }

    private var sidebarDivider: some View {
        Rectangle().fill(IHaven.Color.borderSoft).frame(height: 1)
            .padding(.horizontal, IHaven.Space.s5.rawValue).padding(.vertical, IHaven.Space.s2.rawValue)
    }

    private func sidebarRow(_ item: NavItem) -> some View {
        let selected = nav == item
        return Button { onSelect(item) } label: {
            HStack(spacing: 10) {
                Image(systemName: item.icon)
                    .font(.system(size: IHaven.Icon.sm))
                    .foregroundStyle(selected ? IHaven.Color.fg : IHaven.Color.fg2)
                    // 固定图标槽：SF Symbol 宽窄不一，槽内居中使图标成列、标签对齐到同一 x
                    .frame(width: 20, alignment: .center)
                Text(item.label)
                    .font(IHaven.Font.system(.md))
                    .foregroundStyle(selected ? IHaven.Color.fg : IHaven.Color.fg2)
                Spacer(minLength: 0)
            }
            // 行内 8pt：图标槽落在 16~36（中心 26，与工具栏开关图标同列）、标签左缘 46（线稿基准）
            .padding(.horizontal, IHaven.Space.s4.rawValue)
            .frame(height: IHaven.Layout.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(selected ? IHaven.Color.void : SwiftUI.Color.clear,
                    in: RoundedRectangle(cornerRadius: IHaven.Radius.sm.rawValue))
        .padding(.horizontal, IHaven.Space.s4.rawValue)
    }
}
