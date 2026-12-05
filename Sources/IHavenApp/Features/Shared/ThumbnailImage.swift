import NukeUI
import SwiftUI

/// 缩略图视图：封装 NukeUI.LazyImage，将 Nuke 类型隔离在 Infrastructure 渲染边界之外。
///
/// 放在 `Features/Shared` 而不是某个 Feature 目录内：瀑布流卡（`BrowseGrid`）、已设置卡
/// （`AppliedWallpapersView`）与详情页上传者头像（`DetailInspector`）三处都要用。
/// 若留在 `Features/Browse` 里让 `Features/Detail` 反向借用，就形成目录级依赖环 ——
/// 同一 module 编得过、门禁也查不出，但环是真的。
///
/// 加载中给**宽高比预留**的骨架（由调用方 `.frame` 定尺寸，这里填满，CLS = 0）；失败给
/// 中性色图标 + 重试，不用 `danger`（单张图 404 是局部问题，DESIGN §4.1）。
/// `url: nil` 也渲染骨架，`browseSkeletonGrid` 直接复用，避免两处各写一份微光。
struct ThumbnailImage: View {
    let url: URL?
    /// 重试图片请求之外的副作用（如清掉上层缓存）；仅重发请求时留空即可。
    var onRetry: (() -> Void)? = nil
    @State private var reloadToken = 0
    @State private var shimmer = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let url {
                LazyImage(url: url) { state in
                    if let image = state.image {
                        image.resizable().aspectRatio(contentMode: .fill)
                            .accessibilityLabel("壁纸缩略图")
                    } else if state.error != nil {
                        failureView
                    } else {
                        skeleton
                    }
                }
                // 与 DetailImage 同款：id 变化即重建 LazyImage，重新发起图片请求。
                .id(reloadToken)
            } else {
                skeleton
            }
        }
        .clipped()
    }

    /// 骨架微光：0.25↔1 的透明度呼吸，1.6s 一个来回；禁止弹跳/位移，减弱动效时静态。
    private var skeleton: some View {
        Rectangle()
            .fill(IHaven.Color.surfaceSunken)
            .overlay {
                LinearGradient(colors: [.clear, IHaven.Color.skeletonSheen, .clear],
                               startPoint: .leading, endPoint: .trailing)
                    .opacity(shimmer ? 1 : 0.25)
            }
            .animation(reduceMotion ? nil
                       : SwiftUI.Animation.easeInOut(duration: 0.8).repeatForever(autoreverses: true),
                       value: shimmer)
            .onAppear { shimmer = true }
            .accessibilityLabel("图片加载中")
    }

    private var failureView: some View {
        VStack(spacing: IHaven.Space.s2.rawValue) {
            Image(systemName: "photo.badge.exclamationmark")
                .font(.system(size: IHaven.Icon.md))
                .foregroundStyle(IHaven.Color.muted)
            Text("加载失败")
                .font(IHaven.Font.system(.xs))
                .foregroundStyle(IHaven.Color.muted)
            Button {
                onRetry?()
                reloadToken += 1
            } label: {
                Label("重试", systemImage: "arrow.clockwise")
                    .font(IHaven.Font.system(.xs))
                    .foregroundStyle(IHaven.Color.focus)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("重试加载图片")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
    }
}
