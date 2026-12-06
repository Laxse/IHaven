import SwiftUI

/// 新功能的 UI 接线（保存的搜索 / 下载队列 / 菜单栏收藏跳转）。
///
/// 从 `BrowseView.swift` 迁出，为守住 ADR-009 的 300 行上限（该文件已 294 行）。
/// 本文件只做「挂 sheet + 响应跳转 + 应用已保存 query」，业务逻辑都在各自的
/// ViewModel / Store 里，这里不重复实现。
extension BrowseView {
    /// 把两个面板挂到传入的视图上（调用点：`rootView.withIntegrationSheets()`）。
    @ViewBuilder
    func withIntegrationSheets(_ content: some View) -> some View {
        content
            // 已保存的搜索：应用 query 后回到「发现」并重查。
            .sheet(isPresented: $showSavedSearches) {
                SavedSearchesView(store: savedSearchStore,
                                  currentQuery: viewModel.query,
                                  onApply: { applySavedQuery($0) },
                                  onDismiss: { showSavedSearches = false })
                    .appLocale()
            }
            // 下载队列：传输面板只读队列状态，不持有生命周期。
            .sheet(isPresented: $showDownloads) {
                VStack(spacing: 0) {
                    DownloadQueueView(queue: downloadQueue)
                    HStack {
                        Spacer()
                        Button("完成") { showDownloads = false }
                            .keyboardShortcut(.escape, modifiers: [])
                    }
                    .padding(IHaven.Space.s5.rawValue)
                }
                .padding(IHaven.Space.s5.rawValue)
                .frame(minWidth: 420, minHeight: 260)
                .background(IHaven.Color.bg)
                .appLocale()
            }
    }

    /// 菜单栏「查看全部收藏」跳转：token 变化时切到收藏页。
    func reactToFavoritesJump(_ token: Int) {
        guard token > 0 else { return }
        select(.favorites)
    }

    /// 应用一条已保存搜索：把它携带的 query 写回视图模型并回到第 1 页重查。
    func applySavedQuery(_ query: BrowseQuery) {
        showSavedSearches = false
        detail = nil
        detailSource = .wallpapers
        viewModel.query = query
        viewModel.query.page = 1
        viewModel.lastFilterKey = viewModel.query.filterKey
        nav = .discover
        Task { await reloadForNav() }
    }

    /// 侧栏点单条保存搜索的便捷入口（复用同一套应用逻辑）。
    func applySavedSearch(_ saved: SavedSearch) {
        applySavedQuery(saved.query)
    }

    /// 详情页「加入下载队列」：不弹保存面板，交给队列串行落盘到应用内 Downloads。
    func enqueueDownload(_ wp: Wallpaper) {
        let ext = wp.path.pathExtension
        let name = "\(wp.id).\(ext.isEmpty ? "jpg" : ext)"
        Task { await downloadQueue.enqueue(url: wp.path, fileName: name) }
        showDownloads = true
    }
}
