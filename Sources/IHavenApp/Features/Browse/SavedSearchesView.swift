import SwiftUI

/// 已保存的搜索管理面板（通常作为 sheet 呈现）。
///
/// - `store` 用 `@Bindable`：增删直接改可观察状态，界面即时刷新。
/// - `currentQuery` 是「保存当前搜索」用的查询；带默认值，三参调用也合法。
/// - 用 `ScrollView` + `Button` 而非 `List(selection:)`，延续侧栏的键盘安全设计。
struct SavedSearchesView: View {
    @Bindable var store: SavedSearchStore
    var currentQuery: BrowseQuery = BrowseQuery()
    var onApply: (BrowseQuery) -> Void
    var onDismiss: () -> Void

    @State private var newName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: IHaven.Space.s5.rawValue) {
            header
            addRow
            if let error = store.lastError {
                Text(error)
                    .font(IHaven.Font.system(.xs))
                    .foregroundStyle(IHaven.Color.danger)
                    .accessibilityLabel("保存搜索错误：\(error)")
            }
            list
        }
        .padding(IHaven.Space.s6.rawValue)
        .frame(width: 440, height: 480)
        .background(IHaven.Color.bg)
    }

    private var header: some View {
        HStack {
            Text("已保存的搜索")
                .font(IHaven.Font.system(.lg, IHaven.Font.weightAnnounce))
                .foregroundStyle(IHaven.Color.fg)
            Spacer(minLength: 0)
            Button { onDismiss() } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: IHaven.Icon.md))
                    .foregroundStyle(IHaven.Color.meta)
            }
            .buttonStyle(.plain)
            .help("关闭")
            .accessibilityLabel("关闭已保存的搜索")
        }
    }

    private var addRow: some View {
        HStack(spacing: IHaven.Space.s3.rawValue) {
            TextField("给当前搜索起个名字", text: $newName)
                .textFieldStyle(.plain)
                .padding(.horizontal, IHaven.Space.s4.rawValue)
                .frame(height: 28)
                .background(IHaven.Color.surface, in: RoundedRectangle(cornerRadius: IHaven.Radius.sm.rawValue))
                .overlay(RoundedRectangle(cornerRadius: IHaven.Radius.sm.rawValue).stroke(IHaven.Color.border))
                .accessibilityLabel("新搜索名称")
            Button {
                store.add(name: newName, query: currentQuery)
                newName = ""
            } label: {
                Text("保存当前搜索").font(IHaven.Font.system(.sm, IHaven.Font.weightEmphasize))
            }
            .buttonStyle(.plain)
            .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .help("把当前筛选条件存成一条可一键恢复的搜索")
            .accessibilityLabel("保存当前搜索")
        }
    }

    @ViewBuilder
    private var list: some View {
        if store.searches.isEmpty {
            VStack(spacing: IHaven.Space.s3.rawValue) {
                Image(systemName: "magnifyingglass").font(.system(size: 28)).foregroundStyle(IHaven.Color.meta)
                Text("还没有保存的搜索").font(IHaven.Font.system(.md)).foregroundStyle(IHaven.Color.muted)
                Text("在上方输入名字，即可保存当前的筛选条件。")
                    .font(IHaven.Font.system(.xs)).foregroundStyle(IHaven.Color.meta)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: IHaven.Space.s2.rawValue) {
                    ForEach(store.searches) { item in row(item) }
                }
            }
        }
    }

    private func row(_ item: SavedSearch) -> some View {
        HStack(spacing: IHaven.Space.s3.rawValue) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.smartAlbumName ?? item.name)
                        .font(IHaven.Font.system(.md, IHaven.Font.weightEmphasize))
                        .foregroundStyle(IHaven.Color.fg)
                        .lineLimit(1)
                    if item.isSmartAlbum {
                        Text("智能相册")
                            .font(IHaven.Font.system(.xs))
                            .foregroundStyle(IHaven.Color.accentHover)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(IHaven.Color.accent.opacity(0.12), in: Capsule())
                            .accessibilityLabel("智能相册标签")
                    }
                }
                Text(item.summary)
                    .font(IHaven.Font.system(.xs))
                    .foregroundStyle(IHaven.Color.meta)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button("应用") { onApply(item.query) }
                .buttonStyle(.plain)
                .font(IHaven.Font.system(.sm))
                .foregroundStyle(IHaven.Color.focus)
                .help("应用这条搜索的筛选条件")
                .accessibilityLabel("应用 \(item.name)")
            Button {
                store.remove(id: item.id)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: IHaven.Icon.sm))
                    .foregroundStyle(IHaven.Color.danger)
            }
            .buttonStyle(.plain)
            .help("删除这条搜索")
            .accessibilityLabel("删除 \(item.name)")
        }
        .padding(.horizontal, IHaven.Space.s4.rawValue)
        .padding(.vertical, IHaven.Space.s3.rawValue)
        .background(IHaven.Color.surface, in: RoundedRectangle(cornerRadius: IHaven.Radius.sm.rawValue))
        .overlay(RoundedRectangle(cornerRadius: IHaven.Radius.sm.rawValue).stroke(IHaven.Color.borderSoft))
    }
}
