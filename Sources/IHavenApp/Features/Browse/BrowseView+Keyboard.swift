import SwiftUI

/// `BrowseView` 的键盘增强：侧栏 `⌘1`–`⌘9`、`空格`快速查看。
///
/// ⚠️ 不接 `addLocalMonitorForEvents(.keyDown)`：那种本地监视器会挡在按键投递链上，
/// 曾在 macOS 27 beta 让 sheet 里的文本框有光标却打不了字。这里只用 SwiftUI 公开的
/// `.keyboardShortcut` 键路——把快捷键挂到一组零尺寸、不可命中的隐藏按钮上，
/// 不干扰现有 UI，也不与 `⌥⌘S` / `⌘⇧K` / `⌘I` / `⌘↵` 冲突。
extension View {
    /// 在 `BrowseView` 根视图挂一次即可（见 `BrowseView.swift` 末尾）。
    func browseKeyboardSupport(quickLookURL: Binding<URL?>,
                               previewURL: URL?,
                               onSelect: @escaping (NavItem) -> Void,
                               onQuickLookUnavailable: @escaping () -> Void) -> some View {
        overlay(alignment: .topLeading) {
            BrowseKeyboardCommands(quickLookURL: quickLookURL,
                                   previewURL: previewURL,
                                   onSelect: onSelect,
                                   onQuickLookUnavailable: onQuickLookUnavailable)
        }
    }
}

/// 隐藏按钮层。`frame(0)` + `opacity(0)` + `allowsHitTesting(false)` 让它们完全不参与布局与命中，
/// 但仍在视图树里，`.keyboardShortcut` 因此照常注册到菜单键路。
private struct BrowseKeyboardCommands: View {
    let quickLookURL: Binding<URL?>
    /// 当前结果集第一张的原图 URL（可能是远程 https）。
    let previewURL: URL?
    let onSelect: (NavItem) -> Void
    let onQuickLookUnavailable: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            let items = NavItem.keyboardOrder
            ForEach(0..<items.count, id: \.self) { index in
                hiddenButton {
                    onSelect(items[index])
                }
                // 数字键必须显式构造 KeyEquivalent；字符串字面量会被当成修饰键描述。
                .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
            }
            // 使用 macOS 标准快速查看快捷键 ⌘Y（无修饰符空格会拦截所有搜索/输入框的空格输入）。
            hiddenButton { triggerQuickLook() }
                .keyboardShortcut("y", modifiers: .command)
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .allowsHitTesting(false)
    }

    private func hiddenButton(action: @escaping () -> Void) -> some View {
        Button(action: action) { Color.clear.frame(width: 0, height: 0) }
            .buttonStyle(.plain)
    }

    /// `QLPreviewView` 只认 file:// URL：本地导入项直接用 `path`，网络壁纸走
    /// `OfflineImageStore` 三级本地缓存查找；都没命中就提示，不做联网下载（快捷键不该偷偷打网络）。
    private func triggerQuickLook() {
        guard let previewURL else { onQuickLookUnavailable(); return }
        let file = previewURL.isFileURL ? previewURL : OfflineImageStore.localFile(for: previewURL)
        guard let file else { onQuickLookUnavailable(); return }
        quickLookURL.wrappedValue = file
    }
}

extension NavItem {
    /// `⌘1`–`⌘9` 对应的 9 个页签，与侧栏顺序一致（时间线 / 相册不占快捷键位）。
    /// 放在本文件而非 `BrowseSupport.swift`：那边由另一路并行任务占用。
    static let keyboardOrder: [NavItem] = [
        .discover, .general, .anime, .people, .favorites,
        .wallpaperSet, .live, .import, .settings
    ]
}
