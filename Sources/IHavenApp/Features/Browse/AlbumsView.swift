import SwiftUI

/// 相册列表（侧栏「相册」视图）：新建 / 删除相册，点开查看某个相册的内容。
///
/// 内部自己管理「列表 ↔ 内容」二级切换，外部（`BrowseView.mainArea`）只渲染本视图即可。
/// 拆成独立文件是因为 `BrowseView` 已逼近 ADR-009 的 300 行上限，相册整块没有落脚之处。
/// 列表按相册名本地检索（纯内存），支持多选批量删除； albums 数据来自数据库，不打网络请求。
struct AlbumsView: View {
    @Bindable var viewModel: BrowseViewModel
    var onDiscover: () -> Void
    /// 带上 `Album`：详情页的 `←` `→` 要在这个相册的成员里翻，光给 `Favorite` 反查不到范围。
    var onOpen: (Album, Favorite) -> Void
    var onMessage: (String) -> Void

    /// 当前打开查看内容的相册（nil = 停留在列表）。
    @State private var selected: Album?
    @State private var showCreate = false
    @State private var createName = ""
    @State private var pendingDelete: Album?
    @State private var query = ""
    @State private var isSelecting = false
    @State private var selectedIDs: Set<String> = []

    private var filtered: [Album] {
        filterLocalItems(viewModel.albums, query: query) { $0.name }
    }

    var body: some View {
        if let album = selected {
            AlbumContentsView(album: album, viewModel: viewModel, onBack: { selected = nil },
                             onOpen: onOpen, onMessage: onMessage)
                .id(album.id)
        } else {
            list
        }
    }

    // MARK: - 列表

    private var list: some View {
        VStack(spacing: 0) {
            header
            HStack(spacing: 8) {
                LocalCollectionSearchBar(query: $query, shown: filtered.count, total: viewModel.albums.count,
                                         placeholder: "搜索相册…", unit: "个")
                Button {
                    withAnimation { isSelecting.toggle(); if !isSelecting { selectedIDs.removeAll() } }
                } label: {
                    Image(systemName: isSelecting ? "xmark.circle" : "checkmark.circle")
                    Text(isSelecting ? "取消选择" : "选择")
                }
                .buttonStyle(.bordered)
                .help(isSelecting ? "退出选择模式" : "进入选择模式，可批量删除相册")
                .accessibilityLabel(Text(isSelecting ? "取消选择" : "选择"))
            }
            .padding(.horizontal, IHaven.Space.s6.rawValue)
            .padding(.top, IHaven.Space.s4.rawValue)
            if isSelecting { selectionBar }
            Divider().foregroundStyle(IHaven.Color.border)
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(IHaven.Color.bg)
        .alert("新建相册", isPresented: $showCreate) {
            TextField("相册名称", text: $createName)
            Button("取消", role: .cancel) { createName = "" }
            Button("创建") { create() }
        }
        .alert(item: $pendingDelete) { album in
            Alert(title: Text("确定删除这个相册？"),
                  message: Text(album.name),
                  primaryButton: .destructive(Text("删除")) { delete(album) },
                  secondaryButton: .cancel(Text("取消")))
        }
    }

    @ViewBuilder
    private var content: some View {
        if viewModel.albums.isEmpty {
            browseEmptyState(title: "还没有相册",
                             body: "把任意壁纸加入相册，按主题整理你的收藏。",
                             action: "新建相册") { showCreate = true }
        } else if filtered.isEmpty {
            localNoResultsView(query: query) { query = "" }
        } else {
            ScrollView {
                LazyVStack(spacing: IHaven.Space.s3.rawValue) {
                    ForEach(filtered) { row($0) }
                        .padding(IHaven.Space.s6.rawValue)
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("相册")
                .font(IHaven.Font.system(.xl, IHaven.Font.weightAnnounce))
                .foregroundStyle(IHaven.Color.fg)
            Spacer(minLength: 0)
            Button(action: { showCreate = true }) {
                HStack(spacing: 6) {
                    Image(systemName: "plus").font(.system(size: 12))
                    Text("新建相册")
                }
                .font(IHaven.Font.system(.sm, IHaven.Font.weightEmphasize))
                .foregroundStyle(IHaven.Color.accentOn)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(IHaven.Color.accent, in: RoundedRectangle(cornerRadius: IHaven.Radius.sm.rawValue))
            }
            .buttonStyle(.plain)
            .help("新建一个相册")
            .accessibilityLabel(Text("新建相册"))
        }
        .padding(.horizontal, IHaven.Space.s6.rawValue)
        .frame(height: IHaven.Layout.detailHeaderHeight)
    }

    /// 相册选择栏：动作是「打开 / 全选 / 取消全选 / 批量删除 / 完成」，与壁纸批量条区分。
    private var selectionBar: some View {
        HStack(spacing: IHaven.Space.s3.rawValue) {
            Text("已选 \(selectedIDs.count) 个相册")
                .font(IHaven.Font.system(.sm, IHaven.Font.weightEmphasize))
                .foregroundStyle(IHaven.Color.fg)
            Spacer(minLength: 0)
            Button("全选") { selectedIDs = Set(filtered.map(\.id)) }
                .buttonStyle(.plain).foregroundStyle(IHaven.Color.fg)
                .help("选中当前全部相册").accessibilityLabel(Text("全选"))
            Button("取消全选") { selectedIDs.removeAll() }
                .buttonStyle(.plain).foregroundStyle(IHaven.Color.fg)
                .help("清空当前选择").accessibilityLabel(Text("取消全选"))
            Button("批量删除") { batchDelete() }
                .buttonStyle(.plain).foregroundStyle(IHaven.Color.danger)
                .disabled(selectedIDs.isEmpty)
                .help("删除选中的相册及其成员，失败则整批回滚")
                .accessibilityLabel(Text("批量删除相册"))
            Button("完成") { withAnimation { isSelecting = false; selectedIDs.removeAll() } }
                .buttonStyle(.borderedProminent)
                .help("退出选择模式").accessibilityLabel(Text("退出选择模式"))
        }
        .padding(.horizontal, IHaven.Space.s4.rawValue)
        .frame(height: 36)
        .background(IHaven.Color.bgChrome)
    }

    private func row(_ album: Album) -> some View {
        let count = viewModel.albumItems(albumId: album.id).count
        let chosen = selectedIDs.contains(album.id)
        return Button {
            if isSelecting { toggle(album.id) } else { selected = album }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: chosen ? "checkmark.circle.fill" : "photo.on.rectangle.angled")
                    .font(.system(size: IHaven.Icon.md))
                    .foregroundStyle(IHaven.Color.accent)
                    .frame(width: 32, height: 32)
                    .background(IHaven.Color.surface, in: RoundedRectangle(cornerRadius: IHaven.Radius.sm.rawValue))
                VStack(alignment: .leading, spacing: 2) {
                    Text(album.name)
                        .font(IHaven.Font.system(.md, IHaven.Font.weightEmphasize))
                        .foregroundStyle(IHaven.Color.fg)
                    Text("\(count) 张")
                        .font(IHaven.Font.system(.sm))
                        .foregroundStyle(IHaven.Color.muted)
                }
                Spacer(minLength: 0)
                Button {
                    pendingDelete = album
                } label: {
                    Image(systemName: "trash").font(.system(size: IHaven.Icon.sm))
                        .foregroundStyle(IHaven.Color.muted)
                }
                .buttonStyle(.plain)
                .help("删除相册")
                .accessibilityLabel(Text("删除相册「\(album.name)」"))
            }
            .padding(.horizontal, IHaven.Space.s4.rawValue)
            .frame(height: 56)
            .background(IHaven.Color.surface, in: RoundedRectangle(cornerRadius: IHaven.Radius.sm.rawValue))
            .overlay(RoundedRectangle(cornerRadius: IHaven.Radius.sm.rawValue)
                .stroke(chosen ? IHaven.Color.accent : IHaven.Color.border, lineWidth: chosen ? 2 : 1))
        }
        .buttonStyle(.plain)
        .help("打开相册「\(album.name)」")
        .accessibilityLabel(Text("相册「\(album.name)」，\(count) 张，\(chosen ? "已选中" : "未选中")"))
        .contextMenu {
            Button { selected = album } label: { Label("打开相册", systemImage: "folder") }
                .help("打开这个相册").accessibilityLabel(Text("打开相册"))
            Button { toggle(album.id) } label: {
                Label(chosen ? "取消选中" : "选中此相册", systemImage: chosen ? "square" : "checkmark.circle")
            }
            .help(chosen ? "取消选中这个相册" : "选中这个相册")
            .accessibilityLabel(Text(chosen ? "取消选中" : "选中此相册"))
            Button(role: .destructive) { pendingDelete = album } label: { Label("删除相册", systemImage: "trash") }
                .help("删除这个相册及其成员").accessibilityLabel(Text("删除相册"))
        }
    }

    private func toggle(_ id: String) {
        if selectedIDs.contains(id) { selectedIDs.remove(id) } else { selectedIDs.insert(id) }
    }

    // MARK: - 行为

    private func create() {
        let name = createName.trimmingCharacters(in: .whitespaces)
        createName = ""
        guard !name.isEmpty else { return }
        let album = viewModel.createAlbum(name: name)
        selected = album
    }

    private func delete(_ album: Album) {
        viewModel.removeAlbum(id: album.id)
        if selected?.id == album.id { selected = nil }
    }

    private func batchDelete() {
        let ids = selectedIDs
        if viewModel.batchRemoveAlbums(ids: Array(ids)) {
            selectedIDs.removeAll()
            onMessage(String(localized: "已删除 \(ids.count) 个相册"))
        } else {
            onMessage(String(localized: "删除失败，已回滚，请重试"))
        }
    }
}
