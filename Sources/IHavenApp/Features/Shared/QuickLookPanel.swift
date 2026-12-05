import AppKit
import QuickLookUI
import SwiftUI

/// Quick Look 预览面板：以 `.sheet` 呈现，用 **QuickLookUI 的 `QLPreviewView`**（macOS 公开
/// API，已在 macOS 26 SDK 头文件中核对签名）内嵌预览本地原图。`Esc` 与关闭按钮都走 `onClose`。
///
/// 只依赖系统框架 + SwiftUI + IHaven 设计 token，不引入任何上层类型。
/// ⚠️ `QLPreviewView` 的 `previewItem` 必须是 **file:// URL**（见 QLPreviewItem.h）；调用方
/// 负责先把网络 URL 解析成本地缓存文件（见 `BrowseView+Keyboard.swift`）。
struct QuickLookPanel: View {
    let url: URL
    var onClose: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            header
            QuickLookPreviewView(url: url)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 900, height: 620)
        .background(IHaven.Color.bg)
        .clipShape(RoundedRectangle(cornerRadius: IHaven.Radius.lg.rawValue, style: .continuous))
        // 兜底：焦点在面板子树内时 Esc 也关闭（按钮上的 ⌘/Esc 快捷键覆盖无焦点场景）。
        .onKeyPress(phases: .down) { press in
            guard press.key == .escape else { return .ignored }
            close()
            return .handled
        }
    }

    private var header: some View {
        HStack(spacing: IHaven.Space.s3.rawValue) {
            Image(systemName: "doc.plaintext")
                .font(.system(size: IHaven.Icon.sm))
                .foregroundStyle(IHaven.Color.muted)
            Text(url.lastPathComponent)
                .font(IHaven.Font.system(.sm, IHaven.Font.weightEmphasize))
                .foregroundStyle(IHaven.Color.fg)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
            Button { close() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: IHaven.Icon.sm, weight: .semibold))
                    .foregroundStyle(IHaven.Color.fg2)
            }
            .buttonStyle(.plain)
            .frame(width: IHaven.Layout.hitPointerMin, height: IHaven.Layout.hitPointerMin)
            .contentShape(Rectangle())
            .help("关闭预览")
            .accessibilityLabel("关闭预览")
            // SwiftUI 菜单键路，不拦按键投递链（与项目里不用本地 keyDown monitor 的约定一致）。
            .keyboardShortcut(.escape, modifiers: [])
        }
        .padding(.horizontal, IHaven.Space.s5.rawValue)
        .frame(height: IHaven.Layout.detailHeaderHeight)
        .background(IHaven.Color.bgChrome)
    }

    private func close() { onClose(); dismiss() }
}

/// `NSViewRepresentable` 桥接 `QLPreviewView`。签名来源：QuickLookUI.framework/QLPreviewView.h
/// （`initWithFrame:style:` 为指定构造器，`previewItem` 为 `id<QLPreviewItem>`）。
private struct QuickLookPreviewView: NSViewRepresentable {
    let url: URL

    // ObjC 的 `initWithFrame:style:` 在 Swift 里是可失败构造器（返回 QLPreviewView?），
    // 故 NSViewType 用 NSView 承接，失败时退化成空视图，不做强制解包。
    func makeNSView(context: Context) -> NSView {
        let view = QLPreviewView(frame: .zero, style: .normal) ?? NSView()
        (view as? QLPreviewView)?.previewItem = url as NSURL
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let view = nsView as? QLPreviewView else { return }
        let next = url as NSURL
        if (view.previewItem as? NSURL)?.absoluteString != next.absoluteString {
            view.previewItem = next
        }
    }
}

/// `.sheet(item:)` 要求 item 遵循 `Identifiable`，而 Foundation 的 `URL` 并不遵循；
/// 用极小包装承接，id 取 absoluteString 保持稳定，避免 SwiftUI 每次求值都当作新 item。
struct QuickLookItem: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}
