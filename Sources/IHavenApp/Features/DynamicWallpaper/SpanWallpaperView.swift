import AppKit
import CoreGraphics
import SwiftUI

/// 跨屏拼接面板（F15，实验性）：选一张本地静态图 → 预览各屏切分区域与接缝误差 →
/// 交给注入的写入器切图并逐屏设置。
///
/// 依赖纪律：只消费本地图片 URL、屏幕几何与 Core 协议，写入器由主进程构造后以协议类型注入。
/// 这里不判断「拼接好不好看」—— PRD §5.4 明确「做出来错位比没有更糟」，
/// 所以误差提示始终显示，且永远标注实验性、要求真机验证。
struct SpanWallpaperView: View {
    /// 由主进程在装配点构造并注入；本视图不创建任何具体写入器。
    let writer: SpanWallpaperWriting
    /// 候选本地静态图（只取 `library.images`，动画与网络图不参与）。
    let images: [ImportedWallpaper]
    let onClose: () -> Void
    var onApplied: ((String) -> Void)?

    /// 屏幕几何默认从本机读出；主进程也可显式传入以便测试或固定配置。
    let screens: [SpanScreen]

    @State private var selectedID = ""
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var appliedCount = 0

    init(writer: SpanWallpaperWriting, images: [ImportedWallpaper],
         onClose: @escaping () -> Void, onApplied: ((String) -> Void)? = nil,
         screens: [SpanScreen] = SpanWallpaperView.detectedScreens()) {
        self.writer = writer
        self.images = images
        self.onClose = onClose
        self.onApplied = onApplied
        self.screens = screens
    }

    /// 本机屏幕的 point 几何 + backingScaleFactor。只在这里读一次系统几何。
    static func detectedScreens() -> [SpanScreen] {
        NSScreen.screens.map {
            SpanScreen(id: $0.cgDirectDisplayID ?? kCGNullDirectDisplay,
                       origin: $0.frame.origin,
                       size: $0.frame.size,
                       scale: $0.backingScaleFactor)
        }
    }

    private var selected: ImportedWallpaper? { images.first { $0.id == selectedID } }

    private var sourceSize: CGSize {
        guard let selected else { return .zero }
        return CGSize(width: selected.width, height: selected.height)
    }

    private var layout: SpanLayout { SpanLayout(sourceSize: sourceSize, screens: screens) }

    var body: some View {
        VStack(alignment: .leading, spacing: IHaven.Space.s5.rawValue) {
            header
            Divider()
            if images.isEmpty {
                Text("本地库里还没有静态图。先导入一张图片，再来做跨屏拼接。")
                    .font(IHaven.Font.system(.sm)).foregroundStyle(IHaven.Color.fg2)
            } else {
                sourcePicker
                if let selected {
                    Text("源图 \(selected.resolutionText) 像素 · \(selected.fileName)")
                        .font(IHaven.Font.system(.xs)).foregroundStyle(IHaven.Color.meta)
                        .lineLimit(1).truncationMode(.middle)
                }
            }
            Text("切分预览")
                .font(IHaven.Font.system(.sm, IHaven.Font.weightEmphasize))
                .foregroundStyle(IHaven.Color.fg)
            preview
            screenList
            seamNotice(layout.seamErrorPixels)
            if let errorMessage { errorBanner(errorMessage) }
            Spacer(minLength: 0)
            footer
        }
        .padding(IHaven.Space.s6.rawValue)
        .frame(width: 540, height: 600)
        .background(IHaven.Color.surface)
        .overlay(RoundedRectangle(cornerRadius: IHaven.Radius.lg.rawValue, style: .continuous)
            .stroke(IHaven.Color.borderSoft, lineWidth: 1))
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("跨屏拼接").font(IHaven.Font.system(.lg, IHaven.Font.weightAnnounce))
                    .foregroundStyle(IHaven.Color.fg)
                Text("一张图切给多块屏 · 实验性功能")
                    .font(IHaven.Font.system(.xs)).foregroundStyle(IHaven.Color.warn)
            }
            Spacer(minLength: 0)
            Button { onClose() } label: { Image(systemName: "xmark") }
                .buttonStyle(.plain).accessibilityLabel("关闭跨屏拼接面板")
        }
    }

    private var sourcePicker: some View {
        Picker("源图片", selection: $selectedID) {
            ForEach(images) { image in
                Text(image.fileName).tag(image.id)
            }
        }
        .pickerStyle(.menu)
        .accessibilityLabel("选择用于跨屏拼接的本地静态图")
        .onAppear {
            if selectedID.isEmpty { selectedID = images.first?.id ?? "" }
        }
    }

    /// 源图上叠每屏的切分矩形：接缝是否落在预期位置一眼可见，不靠文字猜。
    private var preview: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: IHaven.Radius.xs.rawValue)
                    .fill(IHaven.Color.surfaceSunken)
                ForEach(Array(layout.slices.enumerated()), id: \.element.screenID) { index, slice in
                    let r = slice.sourceRect
                    let x = sourceSize.width > 0 ? r.minX / sourceSize.width * geo.size.width : 0
                    let y = sourceSize.height > 0 ? r.minY / sourceSize.height * geo.size.height : 0
                    let w = sourceSize.width > 0 ? r.width / sourceSize.width * geo.size.width : 0
                    let h = sourceSize.height > 0 ? r.height / sourceSize.height * geo.size.height : 0
                    Rectangle()
                        .fill(previewColor(index).opacity(0.25))
                        .overlay(Rectangle().stroke(previewColor(index), lineWidth: 1))
                        .frame(width: max(2, w), height: max(2, h))
                        .offset(x: x, y: y)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: IHaven.Radius.xs.rawValue, style: .continuous))
        }
        .frame(height: 88)
        .accessibilityLabel("各屏幕在源图上的切分区域预览，共 \(screens.count) 块屏")
    }

    private var screenList: some View {
        VStack(alignment: .leading, spacing: IHaven.Space.s3.rawValue) {
            ForEach(screens, id: \.id) { screen in
                if let slice = layout.slices.first(where: { $0.screenID == screen.id }) {
                    HStack(alignment: .top, spacing: IHaven.Space.s3.rawValue) {
                        Image(systemName: "display").foregroundStyle(IHaven.Color.accent)
                            .frame(width: IHaven.Icon.md)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("显示器 \(screen.id) · \(Int(screen.size.width))×\(Int(screen.size.height)) pt @\(Int(screen.scale))x")
                                .font(IHaven.Font.system(.xs, IHaven.Font.weightEmphasize))
                                .foregroundStyle(IHaven.Color.fg)
                            Text("源矩形 x \(Int(slice.sourceRect.minX)) · y \(Int(slice.sourceRect.minY)) · \(Int(slice.sourceRect.width))×\(Int(slice.sourceRect.height)) px")
                                .font(IHaven.Font.system(.xs)).foregroundStyle(IHaven.Color.meta)
                        }
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("显示器 \(screen.id)，源矩形 x \(Int(slice.sourceRect.minX))，y \(Int(slice.sourceRect.minY))，宽 \(Int(slice.sourceRect.width))，高 \(Int(slice.sourceRect.height)) 像素")
                }
            }
        }
    }

    /// 误差提示：0 也不许说「保证完美」，> 0 必须用 warn 色写明像素数与真机验证。
    private func seamNotice(_ pixels: CGFloat) -> some View {
        let value = Int(pixels.rounded(.up))
        let risky = value > 0
        return HStack(alignment: .top, spacing: IHaven.Space.s3.rawValue) {
            Image(systemName: risky ? "exclamationmark.triangle" : "checkmark.circle")
                .foregroundStyle(risky ? IHaven.Color.warn : IHaven.Color.success)
            VStack(alignment: .leading, spacing: 2) {
                Text(risky
                     ? "当前屏幕组合可能产生接缝错位（\(value) px），建议真机验证"
                     : "当前屏幕组合未检测到明显错位，仍建议真机验证")
                    .font(IHaven.Font.system(.xs, IHaven.Font.weightEmphasize))
                    .foregroundStyle(risky ? IHaven.Color.warn : IHaven.Color.fg2)
                Text("实验性功能：Retina 与非 Retina 混用、异高度双屏下务必目视确认接缝；「显示器具有单独 Spaces」未开启时多屏写入可能被系统合并。")
                    .font(IHaven.Font.system(.xs)).foregroundStyle(IHaven.Color.meta)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(IHaven.Space.s4.rawValue)
        .background(IHaven.Color.surfaceSunken,
                    in: RoundedRectangle(cornerRadius: IHaven.Radius.sm.rawValue, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(risky
            ? "接缝风险：可能产生 \(value) 像素错位，建议真机验证"
            : "接缝提示：未检测到明显错位，仍建议真机验证")
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: IHaven.Space.s3.rawValue) {
            Image(systemName: "exclamationmark.circle").foregroundStyle(IHaven.Color.danger)
            Text(message).font(IHaven.Font.system(.xs)).foregroundStyle(IHaven.Color.danger)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("拼接失败：\(message)")
    }

    private var footer: some View {
        HStack(spacing: IHaven.Space.s4.rawValue) {
            if appliedCount > 0 {
                Text("已应用到 \(appliedCount) 块屏")
                    .font(IHaven.Font.system(.xs)).foregroundStyle(IHaven.Color.success)
            }
            Spacer(minLength: 0)
            Button("取消") { onClose() }
                .buttonStyle(.bordered).controlSize(.small)
                .accessibilityLabel("取消跨屏拼接")
            Button {
                apply()
            } label: {
                if isWorking { ProgressView().controlSize(.small) }
                Text("应用拼接")
            }
            .buttonStyle(.borderedProminent).controlSize(.small)
            .disabled(isWorking || selected == nil || screens.count < 2)
            .help(screens.count < 2 ? "至少需要两块屏才能拼接" : "切图并逐屏设为壁纸")
            .accessibilityLabel("应用跨屏拼接")
        }
    }

    private func apply() {
        guard let selected, !isWorking else { return }
        errorMessage = nil
        isWorking = true
        let source = URL(fileURLWithPath: selected.filePath)
        let layout = SpanLayout(sourceSize: CGSize(width: selected.width, height: selected.height),
                                screens: screens)
        Task { @MainActor in
            do {
                let urls = try await writer.render(source: source, layout: layout)
                try writer.apply(images: urls, screens: screens)
                isWorking = false
                appliedCount = urls.count
                onApplied?("已为 \(urls.count) 块屏应用拼接壁纸（实验性，请目视确认接缝）")
                onClose()
            } catch {
                errorMessage = error.localizedDescription
                isWorking = false
            }
        }
    }

    private func previewColor(_ index: Int) -> Color {
        let palette = [IHaven.Color.accent, IHaven.Color.focus, IHaven.Color.success, IHaven.Color.warn]
        return palette[index % palette.count]
    }
}
