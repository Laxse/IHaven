import SwiftUI

/// 右侧信息栏（300px，可滚动）：分辨率 → 来源 → 色板 → 操作区 → PROPERTIES → TAGS → 短链接条。
///
/// **降级**：`tags` 为空时整个 TAGS 区块不渲染（不显示空态占位）；`uploader` 为 nil 时上传者行
/// 不渲染（PROPERTIES 变 6 行）；详情请求失败时信息栏仍用列表项带过来的 `Wallpaper` 渲染。
struct DetailInspector: View {
    let wallpaper: Wallpaper
    let detail: WallpaperDetail?
    @Bindable var state: DetailViewState
    var onSearch: (String) -> Void
    var onMessage: (String) -> Void
    /// 裁剪入口，一路透传给 `DetailActions`（sheet 本身挂在 `BrowseView` 上）。
    var onCrop: () -> Void
    /// 「加入相册」入口，透传给 `DetailActions`（sheet 挂在 `BrowseView` 上）。
    var onAddToAlbum: () -> Void
    /// 「加入下载队列」入口，透传给 `DetailActions`；nil 时不显示该按钮。
    var onEnqueueDownload: (() -> Void)? = nil
    /// 标签 >8 个折叠为「+N」（DESIGN §6.5 详情 Edge 态）。展开态由本视图持有，
    /// 不影响每个标签 chip 原有的 `+tag` 搜索语义。
    @State private var tagsExpanded = false
    private static let tagFoldLimit = 8

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: IHaven.Space.s6.rawValue) {
                    resolutionBlock
                    sourceBlock
                    detailColorStrip(colors: source.colors)
                    // 404（壁纸已下架）才隐藏操作区：其余失败都是瞬时的，两个动作走的是列表项
                    // `wallpaper.path`、不依赖详情请求，禁掉它们是纯自伤。
                    if !isGone {
                        DetailActions(state: state, onMessage: onMessage, onCrop: onCrop,
                                      onAddToAlbum: onAddToAlbum, onEnqueueDownload: onEnqueueDownload)
                    }
                    propertiesSection
                    tagsSection
                }
                // 左右各 16pt：300 - 32 = 268 内容宽（底部短链接条不受此限制，整宽 300）。
                .padding(IHaven.Space.s6.rawValue)
            }
            if !isGone && !isLocal {
                detailShortLinkBar(url: wallpaper.shortURL) {
                    state.copyShortURL()
                    onMessage(String(localized: "已复制链接"))
                }
            }
        }
        .frame(width: IHaven.Layout.inspectorWidth)
        .frame(maxHeight: .infinity)
        .background(IHaven.Color.bg)
    }

    // MARK: - 区块

    /// 壁纸已下架（404）：没有内容可操作，动作与短链一并隐藏。
    private var isGone: Bool { state.detailFailure == .gone }

    /// 本地导入项：没有 wallhaven 元数据，短链也是假的（`shortURL` 就是本地 file URL），
    /// 属性行改从文件系统现读（见 `localFile`）。
    private var isLocal: Bool { wallpaper.isLocalImport }

    /// 本地文件的名字 / 字节数 / 时间。`nil` = 不是导入项。
    ///
    /// 为什么不复用 `source.fileSize` / `source.createdAt`：`Wallpaper(previewFrom:)` 给导入项
    /// 造的是空壳（0 / 空串），照搬会在信息栏里显示「0.0 KiB」和一行空白 —— 假值比缺失更糟。
    private struct LocalFile { let name: String; let size: Int; let date: Date? }

    private var localFile: LocalFile? {
        guard isLocal else { return nil }
        let url = wallpaper.path
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let size = (attrs?[.size] as? NSNumber)?.intValue ?? 0
        let date = (attrs?[.creationDate] as? Date) ?? (attrs?[.modificationDate] as? Date)
        return LocalFile(name: url.lastPathComponent, size: size, date: date)
    }

    /// 摘要字段的数据源：详情请求成功（`detail` 非 nil）时以服务端下发的 `detail.base` 为准
    /// （真实分辨率 / 文件大小 / 浏览 / 收藏 / 分类 / 纯度 / 时间 / 色板）；请求未完成或失败
    /// （含本地导入项无 wallhaven 数据）时回退列表项 `wallpaper`。列表项对收藏 / 已设置 里重建
    /// 出来的预览 Wallpaper 这些字段是 0 / 空，必须用详情数据覆盖，否则「收藏 / 浏览」恒显 0。
    private var source: Wallpaper { detail?.base ?? wallpaper }

    /// 分辨率大字（22pt mono semibold，字距 -0.33）+ 副行（`PNG · 4.5 MB`）。
    private var resolutionBlock: some View {
        VStack(alignment: .leading, spacing: IHaven.Space.s1.rawValue) {
            Text("\(source.width) × \(source.height)")
                .font(.system(size: IHaven.Font.Size.xxl.rawValue,
                              weight: IHaven.Font.weightAnnounce,
                              design: .monospaced))
                .tracking(-0.33)
                .foregroundStyle(IHaven.Color.fg)
            Text(subtitleText)
                .font(IHaven.Font.system(.sm))
                .foregroundStyle(IHaven.Color.fg2)
        }
    }

    /// 副行：`PNG · 4.5 MB`。导入项的类型取文件扩展名、大小现读文件（`source.fileType` 是空串）。
    private var subtitleText: String {
        if let file = localFile {
            return "\(detailFileTypeLabel(wallpaper.path.pathExtension)) · \(detailByteString(file.size))"
        }
        return "\(detailFileTypeLabel(source.fileType)) · \(detailByteString(source.fileSize))"
    }

    /// `source` 是空串（wallhaven 对无来源壁纸的返回值）或非法 URL 时整块不渲染。
    @ViewBuilder
    private var sourceBlock: some View {
        if let src = source.source, !src.isEmpty, let url = URL(string: src) {
            DetailSourceRow(url: url)
        }
    }

    /// 属性行：key 用 `muted`（比全局 `detailPropertyRow` 的 `fg2` 离背景更远、对比更高），
    /// value 一律 `fg`（时间行原本的 `muted` 已提亮）。字号沿用 11/12pt 的既定密度。
    private func inspectorPropertyRow<Value: View>(_ label: LocalizedStringKey,
                                                  @ViewBuilder value: () -> Value) -> some View {
        HStack(spacing: 0) {
            Text(label)
                .font(IHaven.Font.system(.xs))
                .foregroundStyle(IHaven.Color.muted)
                .frame(width: 72, alignment: .leading)
            value().frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: 28)
    }

    private var propertiesSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            detailSectionHeader("属性") { EmptyView() }
            if let file = localFile {
                localProperties(file)
            } else {
                remoteProperties
            }
        }
    }

    /// 导入项：只列文件系统里真有的东西。
    ///
    /// [!] 不能照搬 wallhaven 那套行：`category` 空串会经 `detailCategoryLabel` 落成「一般」，
    /// 而空 `purity` 在 `DetailPurityChip` 里落到 `default` 分支显示成**红色的 NSFW** ——
    /// 对一张自己的图显示 NSFW 是纯粹的假信息（用户实测截图，2026-10-20）。
    @ViewBuilder
    private func localProperties(_ file: LocalFile) -> some View {
        inspectorPropertyRow("文件") {
            Text(file.name)
                .font(.system(size: IHaven.Font.Size.sm.rawValue, design: .monospaced))
                .foregroundStyle(IHaven.Color.fg)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(file.name)
        }
        inspectorPropertyRow("大小") { detailMonoText(detailByteString(file.size)) }
        inspectorPropertyRow("时间") {
            Text(detailFileDateText(file.date))
                .font(.system(size: IHaven.Font.Size.sm.rawValue, design: .monospaced))
                .foregroundStyle(IHaven.Color.fg)
        }
    }

    @ViewBuilder
    private var remoteProperties: some View {
        inspectorPropertyRow("分类") { DetailAccentChip(title: detailCategoryLabel(source.category)) }
        inspectorPropertyRow("纯度") { DetailPurityChip(purity: source.purity) }
        inspectorPropertyRow("大小") { detailMonoText(detailByteString(source.fileSize)) }
        inspectorPropertyRow("浏览") { detailMonoText(detailCountString(source.views)) }
        inspectorPropertyRow("收藏") { detailMonoText(detailCountString(source.favorites)) }
        if let uploader = detail?.uploader {
            inspectorPropertyRow("上传者") { uploaderValue(uploader) }
        }
        inspectorPropertyRow("时间") {
            Text(detailDateText(source.createdAt))
                .font(.system(size: IHaven.Font.Size.sm.rawValue, design: .monospaced))
                .foregroundStyle(IHaven.Color.fg)
        }
    }

    /// 32px 圆形头像 + 用户名（12pt mono）。
    private func uploaderValue(_ uploader: WallpaperDetail.Uploader) -> some View {
        HStack(spacing: IHaven.Space.s3.rawValue) {
            ThumbnailImage(url: uploader.avatar.px32)
                .frame(width: 32, height: 32)
                .clipShape(Circle())
            Text(verbatim: uploader.username)
                .font(.system(size: IHaven.Font.Size.sm.rawValue, design: .monospaced))
                .foregroundStyle(IHaven.Color.fg)
                .lineLimit(1)
        }
    }

    /// TAGS：无标签时整块不渲染（含「更多类似」，没有标签就无从找相似）。
    /// 超过 8 个折叠为「+N」，点击展开；展开后给「收起」入口。
    @ViewBuilder
    private var tagsSection: some View {
        if let detail, !detail.tags.isEmpty {
            VStack(alignment: .leading, spacing: IHaven.Space.s4.rawValue) {
                detailSectionHeader("标签") {
                    // 「更多类似」：`similarSearchQuery`（前 3 个标签拼 `+a +b +c`，空格原样保留）。
                    Button { onSearch(detail.similarSearchQuery) } label: {
                        DetailAccentChip(title: "更多类似")
                    }
                    .buttonStyle(.plain)
                }
                ChipFlowLayout(spacing: IHaven.Space.s3.rawValue) {
                    ForEach(visibleTags(detail), id: \.id) { tag in
                        DetailTagChip(name: tag.name) { onSearch("+\(tag.name)") }
                    }
                    if detail.tags.count > Self.tagFoldLimit {
                        DetailTagChip(name: foldLabel(detail)) { tagsExpanded.toggle() }
                            .accessibilityLabel(foldAccessibilityLabel(detail))
                    }
                }
            }
        }
    }

    /// 折叠只给前 8 个、展开给全部；每个 chip 的 `onSearch("+name")` 原样保留。
    private func visibleTags(_ detail: WallpaperDetail) -> [WallpaperDetail.Tag] {
        tagsExpanded ? detail.tags : Array(detail.tags.prefix(Self.tagFoldLimit))
    }

    /// 折叠态「+N」= 被隐藏的标签数；展开态换成「收起」。沿用 `DetailTagChip` 样式。
    private func foldLabel(_ detail: WallpaperDetail) -> String {
        tagsExpanded ? "收起" : "+\(detail.tags.count - Self.tagFoldLimit)"
    }

    /// 折叠按钮的 VoiceOver 文案比字面「+N」更明确。
    private func foldAccessibilityLabel(_ detail: WallpaperDetail) -> String {
        tagsExpanded ? "收起标签"
                     : "展开另外 \(detail.tags.count - Self.tagFoldLimit) 个标签"
    }
}
