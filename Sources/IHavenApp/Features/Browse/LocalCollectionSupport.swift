import SwiftUI

// MARK: - 纯函数过滤（本地集合，零网络）

/// 本地集合过滤：大小写不敏感，空格分词 AND（全部词都命中才保留）。
/// 纯函数、不触碰 `viewModel` / 数据库 / 网络 —— 200 条量级的内存过滤远低于 300ms 验收线。
/// `key` 由调用方把 id、日期、可检索文本拼成一个字符串；标签类维度也可并入。
func filterLocalItems<T>(_ items: [T], query: String, key: (T) -> String) -> [T] {
    let tokens = query.split(whereSeparator: \.isWhitespace).map { $0.lowercased() }
    guard !tokens.isEmpty else { return items }
    return items.filter { item in
        let text = key(item).lowercased()
        return tokens.allSatisfy { text.contains($0) }
    }
}

/// 把本地项的可检索文本拼起来：id + 日期，供 `filterLocalItems` 的 key 使用。
func localSearchText(_ id: String, _ date: Date) -> String {
    "\(id) \(date.formatted(.dateTime.year().month().day().hour().minute()))"
}

// MARK: - 搜索框 + 结果计数

/// 本地集合搜索框：放大镜 + 输入框 + 清空按钮 + 「N / M 张」计数。
/// 与工具栏的网络搜索框分开：这里只做内存过滤，提交任何文字都不会触发 reload。
struct LocalCollectionSearchBar: View {
    @Binding var query: String
    let shown: Int
    let total: Int
    var placeholder: LocalizedStringKey = "搜索本地集合…"
    /// 计数单位：壁纸页「张」，相册列表「个」。
    var unit: String = "张"

    var body: some View {
        HStack(spacing: IHaven.Space.s3.rawValue) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(IHaven.Color.meta)
            TextField(placeholder, text: $query)
                .textFieldStyle(.plain)
                .accessibilityLabel(Text(placeholder))
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(IHaven.Color.meta)
                }
                .buttonStyle(.plain)
                .frame(width: IHaven.Layout.hitPointerMin, height: IHaven.Layout.hitPointerMin)
                .help("清空搜索词")
                .accessibilityLabel(Text("清空搜索词"))
            }
            Text("\(shown) / \(total) \(unit)")
                .font(IHaven.Font.system(.xs))
                .foregroundStyle(IHaven.Color.meta)
                .accessibilityLabel(Text("显示 \(shown) \(unit)，共 \(total) \(unit)"))
        }
        .padding(.horizontal, IHaven.Space.s4.rawValue)
        .frame(height: 30)
        .background(IHaven.Color.surface, in: RoundedRectangle(cornerRadius: IHaven.Radius.sm.rawValue))
        .overlay(RoundedRectangle(cornerRadius: IHaven.Radius.sm.rawValue).stroke(IHaven.Color.border))
    }
}

/// 搜索无结果空态：与 `browseEmptyState` 刻意不同 —— 这里说的是「没搜到」而不是「还没有」。
func localNoResultsView(query: String, onClear: @escaping () -> Void) -> some View {
    VStack(spacing: IHaven.Space.s4.rawValue) {
        Image(systemName: "magnifyingglass")
            .font(.system(size: IHaven.Icon.lg))
            .foregroundStyle(IHaven.Color.meta)
        Text("没有匹配的壁纸")
            .font(IHaven.Font.system(.lg, IHaven.Font.weightAnnounce))
            .foregroundStyle(IHaven.Color.fg)
        Text("没有找到与「\(query)」匹配的壁纸，换个关键词试试。")
            .font(IHaven.Font.system(.sm))
            .foregroundStyle(IHaven.Color.muted)
            .multilineTextAlignment(.center)
        Button(action: onClear) { Text("清空搜索") }
            .buttonStyle(.borderedProminent)
            .help("清空搜索词，显示全部本地项")
            .accessibilityLabel(Text("清空搜索词，显示全部本地项"))
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
}

// MARK: - 选中态

/// 在卡片外包一层 accent 描边 + 左上角勾选标记；内层卡片的 hover 按钮仍可点。
/// 不改 `FavoriteCard` / `AppliedWallpaperCard`（它们属于另一路的改动范围）。
struct LocalSelectionOverlay: ViewModifier {
    let isSelected: Bool
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        content.overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(IHaven.Color.accent, lineWidth: 2.5)
                    .allowsHitTesting(false)
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(IHaven.Color.accentOn, IHaven.Color.accent)
                    .padding(IHaven.Space.s1.rawValue)
                    .background(IHaven.Color.bg.opacity(0.85), in: Circle())
                    .padding(IHaven.Space.s2.rawValue)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .allowsHitTesting(false)
            }
        }
    }
}

extension View {
    func localSelectionOverlay(_ isSelected: Bool,
                               radius: CGFloat = IHaven.Radius.lg.rawValue) -> some View {
        modifier(LocalSelectionOverlay(isSelected: isSelected, cornerRadius: radius))
    }
}

// MARK: - 批量工具栏

/// 选择模式下的批量动作条。`removeLabel` 由各页签传语义一致的文案（取消收藏 / 从已设置移除 / 从相册移除）。
struct LocalSelectionBar: View {
    let selectedCount: Int
    let removeLabel: LocalizedStringKey
    var onSelectAll: () -> Void
    var onDeselectAll: () -> Void
    var onSetWallpaper: () -> Void
    var onAddToAlbum: () -> Void
    var onRemove: () -> Void
    var onDone: () -> Void

    var body: some View {
        HStack(spacing: IHaven.Space.s3.rawValue) {
            Text("已选 \(selectedCount) 张")
                .font(IHaven.Font.system(.sm, IHaven.Font.weightEmphasize))
                .foregroundStyle(IHaven.Color.fg)
            Divider().frame(height: IHaven.Icon.sm)
            button("checkmark.square", text: "全选", help: "选中当前全部结果", action: onSelectAll)
            button("square", text: "取消全选", help: "清空当前选择", action: onDeselectAll)
            button("desktopcomputer", text: "设为壁纸", help: "把选中项逐张设为壁纸", action: onSetWallpaper)
            button("folder.badge.plus", text: "加入相册", help: "把选中项加入同一相册", action: onAddToAlbum)
            button("trash", text: removeLabel, help: removeLabel, destructive: true, action: onRemove)
            Spacer(minLength: 0)
            Button(action: onDone) { Text("完成") }
                .buttonStyle(.borderedProminent)
                .help("退出选择模式")
                .accessibilityLabel(Text("退出选择模式"))
        }
        .padding(.horizontal, IHaven.Space.s4.rawValue)
        .frame(height: 36)
        .background(IHaven.Color.bgChrome)
    }

    private func button(_ icon: String, text: LocalizedStringKey, help: LocalizedStringKey,
                        destructive: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                Text(text)
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(destructive ? IHaven.Color.danger : IHaven.Color.fg)
        .disabled(selectedCount == 0 && !icon.contains("square"))
        .help(help)
        .accessibilityLabel(Text(text))
    }
}

// MARK: - 批量加入相册（复用 AlbumPickerSheet 的同一套 viewModel 写库入口）

/// `.popover(item:)` 需要一个 Identifiable 载荷；携带当前选中的壁纸快照。
struct LocalBatchAlbumTarget: Identifiable {
    let id = UUID()
    let wallpapers: [Wallpaper]
}

/// 与 `AlbumPickerSheet` 同构，但对**整批**生效：点一个相册就把全部选中项加进去。
/// 不用 `.sheet` 是因为子视图挂模态会被父级抑制（见 `AlbumPickerSheet` 注释），这里用 popover。
struct LocalBatchAlbumPicker: View {
    let viewModel: BrowseViewModel
    let wallpapers: [Wallpaper]
    var onMessage: (String) -> Void
    var onClose: () -> Void
    @State private var newName = ""
    @State private var addedAlbumIDs: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("批量加入相册")
                    .font(IHaven.Font.system(.md, IHaven.Font.weightEmphasize))
                    .foregroundStyle(IHaven.Color.fg)
                Text("\(wallpapers.count) 张")
                    .font(IHaven.Font.system(.xs))
                    .foregroundStyle(IHaven.Color.meta)
                Spacer(minLength: 0)
                Button(action: onClose) { Text("完成") }
                    .buttonStyle(.borderedProminent)
                    .help("关闭相册选择")
                    .accessibilityLabel(Text("关闭相册选择"))
            }
            .padding(IHaven.Space.s4.rawValue)
            Divider().foregroundStyle(IHaven.Color.border)
            HStack(spacing: 8) {
                TextField("新建相册…", text: $newName).textFieldStyle(.plain)
                Button("添加") { createAndAdd() }
                    .buttonStyle(.bordered)
                    .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                    .help("新建相册并把选中项全部加入")
                    .accessibilityLabel(Text("新建相册并把选中项全部加入"))
            }
            .padding(IHaven.Space.s4.rawValue)
            Divider().foregroundStyle(IHaven.Color.border)
            List(viewModel.albums) { album in
                Button { add(album) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: addedAlbumIDs.contains(album.id) ? "checkmark.circle.fill" : "folder")
                            .foregroundStyle(addedAlbumIDs.contains(album.id) ? IHaven.Color.accent : IHaven.Color.fg2)
                        Text(album.name).font(IHaven.Font.system(.md)).foregroundStyle(IHaven.Color.fg)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("把选中项加入「\(album.name)」")
                .accessibilityLabel(Text("把选中项加入「\(album.name)」"))
            }
            .listStyle(.plain)
            .frame(width: 320, height: 280)
        }
        .task { viewModel.loadAlbums() }
    }

    private func add(_ album: Album) {
        let ok = viewModel.batchAddToAlbum(albumId: album.id, wallpapers: wallpapers)
        if ok {
            addedAlbumIDs.insert(album.id)
            onMessage(String(localized: "已将 \(wallpapers.count) 张加入「\(album.name)」"))
        } else {
            onMessage(String(localized: "加入相册失败，已回滚，请重试"))
        }
    }

    private func createAndAdd() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        let album = viewModel.createAlbum(name: name)
        newName = ""
        add(album)
    }
}
