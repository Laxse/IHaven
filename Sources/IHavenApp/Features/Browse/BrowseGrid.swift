import SwiftUI

/// 瀑布流图片卡：外部由 MasonryView 给定固定（列宽 × 计算高度），图片 fill 填满并裁切。
/// Liquid Glass 仅用于侧栏/工具栏，卡片为内容层，禁止玻璃（DESIGN liquidGlass F1）。
struct WallpaperCard: View {
    let wallpaper: Wallpaper
    let isFavorite: Bool
    /// 单击整卡 → 进入详情页（二级页面）。
    var onOpen: () -> Void
    var onToggleFavorite: () -> Void
    var onSetWallpaper: () -> Void
    @State private var hovered = false

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                // 等比缩略图：`thumbs.small` 恒 300×200 硬裁件，配按声明比例算出的卡片框
                // 会把竖图裁成一条（瀑布流里每张竖图都中招）。
                ThumbnailImage(url: wallpaper.aspectThumb)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                    // 手势挂在**缩略图层**而不是整卡：hover 浮层里的「收藏 / 设为壁纸」在它上层，
                    // 会先吃到点击，两者不打架（整卡挂手势会把浮层按钮吞掉）。
                    .accessibilityLabel("壁纸卡片")
                    .accessibilityValue("\(wallpaper.width) × \(wallpaper.height)")
                    .accessibilityHint("双击查看详情")
                    .onTapGesture(perform: onOpen)
                if hovered {
                    CardHoverDecoration {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(wallpaper.width) × \(wallpaper.height)")
                                .font(.system(size: IHaven.Font.Size.sm.rawValue, design: .monospaced))
                                .foregroundStyle(IHaven.Color.onImage).shadow(radius: 1)
                            HStack(spacing: 4) {
                                Image(systemName: "star.fill").foregroundStyle(IHaven.Color.accent)
                                Text("\(wallpaper.favorites)")
                                    .font(IHaven.Font.system(.sm))
                                    .foregroundStyle(IHaven.Color.onImageMuted)
                            }
                        }
                    }
                    .transition(.opacity)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: IHaven.Radius.lg.rawValue, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: IHaven.Radius.lg.rawValue, style: .continuous)
            .stroke(IHaven.Color.borderSoft, lineWidth: 1))
        // ⚠️ 命中测试（这是「单击卡片进不了详情页」的根因）：
        // 浮层整片盖在缩略图之上，而 SwiftUI 的命中区域就是 View 的边框 —— 渐变层铺满整卡、
        // 按钮容器原先还写了 `maxWidth/maxHeight:.infinity`（视觉上是右上角两个小按钮，命中区域
        // 却是整张卡）。鼠标一进卡片就 hover，浮层立刻出现，于是**每一次点击都被浮层吃掉**，
        // 挂在缩略图上的 `onTapGesture` 永远收不到。
        // 修法：装饰层整层 `allowsHitTesting(false)` 让点击穿透到下面的缩略图；两个按钮必须是
        // **挂在最外层的独立 overlay**，不能放进那个禁用层里 —— `allowsHitTesting(false)`
        // 会连带禁用它的整个子树，挂在它身上的 overlay 也算子树，按钮会变成点不到的死按钮。
        .overlay(alignment: .topTrailing) {
            if hovered {
                HStack(spacing: 6) {
                    HoverActionButton(systemName: isFavorite ? "heart.fill" : "heart",
                                      label: isFavorite ? "取消收藏" : "收藏",
                                      hint: "双击切换这张壁纸的收藏状态",
                                      foreground: isFavorite ? IHaven.Color.accent : IHaven.Color.onImage,
                                      action: onToggleFavorite)
                    HoverActionButton(systemName: "desktopcomputer", label: "设为壁纸",
                                      hint: "双击把这张壁纸设为当前桌面", action: onSetWallpaper)
                }
                .padding(8)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .animation(IHaven.Motion.fast, value: hovered)
    }
}

/// 收藏卡：复用瀑布流布局，缩略图按 16:10 估算（Favorite 不持有尺寸），hover 浮层仅含快捷动作。
/// 单击整卡 → 进入详情页（二级页面），与发现页 `WallpaperCard` 同款交互（见命中注释）。
struct FavoriteCard: View {
    let favorite: Favorite
    var onOpen: () -> Void
    var onToggleFavorite: () -> Void
    var onSetWallpaper: () -> Void
    @State private var hovered = false

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                // 手势挂在缩略图层：hover 浮层里的快捷按钮在它上层，会先吃到点击，两者不打架。
                ThumbnailImage(url: favorite.thumbnailURL)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                    .accessibilityLabel("收藏的壁纸")
                    .accessibilityHint("双击查看详情")
                    .onTapGesture(perform: onOpen)
                if hovered { CardHoverDecoration { EmptyView() }.transition(.opacity) }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: IHaven.Radius.lg.rawValue, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: IHaven.Radius.lg.rawValue, style: .continuous)
            .stroke(IHaven.Color.borderSoft, lineWidth: 1))
        // 装饰层整层不吃命中，点击穿透到下面的缩略图；快捷按钮必须是独立的最外层 overlay（见上面）。
        .overlay(alignment: .topTrailing) {
            if hovered {
                HStack(spacing: 6) {
                    HoverActionButton(systemName: "heart.fill", label: "取消收藏",
                                      hint: "双击取消收藏这张壁纸",
                                      foreground: IHaven.Color.accent, action: onToggleFavorite)
                    HoverActionButton(systemName: "desktopcomputer", label: "设为壁纸",
                                      hint: "双击把这张壁纸设为当前桌面", action: onSetWallpaper)
                }
                .padding(8)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .animation(IHaven.Motion.fast, value: hovered)
    }
}

// MARK: - 两类卡片共用的 hover 装饰与快捷按钮（Shared 层语义，留在同文件不新建文件）

/// 纯装饰层：底部 scrim + 可选元信息。**整体不吃命中**，点击穿透到下面的缩略图。
/// 两种卡片此前各写一份几乎相同的渐变，色值是硬编码的黑/白；统一走 IHaven.Color 图上前景 token。
private struct CardHoverDecoration<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [.clear, IHaven.Color.scrimSoft, IHaven.Color.scrimStrong],
                           startPoint: .center, endPoint: .bottom)
            content
        }
        .allowsHitTesting(false)
    }
}

/// hover 浮层右上角快捷按钮：统一 28pt 命中区、`.help()` 与 VoiceOver 标签/提示。
/// 必须挂在卡片**最外层** overlay，不能塞进禁用命中的装饰层里。
private struct HoverActionButton: View {
    let systemName: String
    let label: LocalizedStringKey
    var hint: LocalizedStringKey = ""
    var foreground: SwiftUI.Color = IHaven.Color.onImage
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName).foregroundStyle(foreground)
        }
        .frame(width: IHaven.Layout.hitPointerMin, height: IHaven.Layout.hitPointerMin)
        .buttonStyle(.borderless)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityHint(hint)
    }
}
