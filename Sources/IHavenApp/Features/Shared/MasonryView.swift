import SwiftUI

/// 真 masonry 瀑布流：按各卡真实宽高比分配列，列宽 240–340 / 沟槽 8（design-tokens grid）。
///
/// 放在 `Features/Shared` 而不是 `Features/Browse`：导入页、动态壁纸页、瀑布流三处都要用。
/// 同 module 内不需要 import，但 `Features/DynamicWallpaper` 目录被 convention-gate 的
/// F9 依赖方向规则扫描（禁出现 `Features/Browse` / `WallhavenClient` 字样）——
/// 留在 Browse 里会逼着 DynamicWallpaper 侧写注释绕过，那是把规则当敌人。
/// 宽度反馈环的规避：主体是「零内在尺寸占位」（Color.clear，最小宽=0），永远贴合父容器提议宽，
/// 不会被上次分栏内容“撑住”而无法收缩；`onGeometryChange` 测到的即“可用宽”，分栏用 `overlay`
/// 呈现且不参与尺寸、`clipped` 防溢出。旧写法把分栏放进 `VStack.frame(maxWidth:.infinity)`，
/// 其最小宽=分栏宽，窗口调小时缩不动→width 状态自锁→根布局被撑超窗口→侧栏被裁（回归根因）。
/// 高度按列宽确定性计算（不用 overlay 反推），保证 ScrollView 滚动高度判定稳定。
///
/// 增量分桶：分桶 + 最高列高是 O(n)，滚动时的 hover / 选中等状态变更不该重算。缓存按
/// 「数量 + 可用宽 + 沟槽 + 最小列宽 + 首/中/尾 id 与比例」做 O(1) 签名；`body` 只读缓存，
/// 重建统一放在 `.onChange(of:)`（视图更新之后），绝不在 body 里写 @State。缓存是实例私有的，
/// 不是共享可变状态，Swift 6 严格并发下安全。布局算法与零内在尺寸占位写法保持原样。
struct MasonryView<Item: Identifiable, Content: View>: View {
    let items: [Item]
    let spacing: CGFloat
    let minColumnWidth: CGFloat
    let aspectRatio: (Item) -> CGFloat
    @ViewBuilder let content: (Item) -> Content
    @State private var width: CGFloat = 0
    @State private var cache: Cache?

    private struct CacheKey: Equatable {
        let count: Int
        let width: CGFloat
        let spacing: CGFloat
        let minColumnWidth: CGFloat
        let firstID: AnyHashable?
        let middleID: AnyHashable?
        let lastID: AnyHashable?
        let aspects: [CGFloat]
    }

    private struct Cache {
        let key: CacheKey
        let colWidth: CGFloat
        let buckets: [[Item]]
        let height: CGFloat
    }

    /// O(1)：采样首/中/尾而非全表，足以识别翻页（数量变）、筛选（id 变）、比例口径变化。
    private var cacheKey: CacheKey {
        let n = items.count
        func sample(_ i: Int) -> CGFloat { items.indices.contains(i) ? aspectRatio(items[i]) : 0 }
        func id(_ i: Int) -> AnyHashable? {
            items.indices.contains(i) ? AnyHashable(items[i].id) : nil
        }
        return CacheKey(count: n, width: width, spacing: spacing, minColumnWidth: minColumnWidth,
                        firstID: id(0), middleID: id(n / 2), lastID: id(n - 1),
                        aspects: [sample(0), sample(n / 2), sample(n - 1)])
    }

    /// 列宽 + 分桶 + 最高列高（body 高度与 columnsView 共用同一来源，确保高度与渲染一致）。
    private var layout: (colWidth: CGFloat, buckets: [[Item]], height: CGFloat) {
        let key = cacheKey
        if let cache, cache.key == key { return (cache.colWidth, cache.buckets, cache.height) }
        let made = makeLayout(key)
        return (made.colWidth, made.buckets, made.height)
    }

    private func makeLayout(_ key: CacheKey) -> Cache {
        let cols: Int
        if key.width > 0 {
            let raw = Int((key.width + key.spacing) / (key.minColumnWidth + key.spacing))
            cols = max(1, min(6, raw))
        } else { cols = 1 }
        let colWidth = (key.width - key.spacing * CGFloat(cols - 1)) / CGFloat(cols)
        let buckets = distribute(into: cols, colWidth: colWidth)
        // 最高列高度 = 滚动内容高：Σ(卡高) + (n-1)×沟槽。确定性计算，随 width / items 变化。
        var maxH: CGFloat = 0
        for bucket in buckets {
            let h = bucket.reduce(CGFloat(0)) { $0 + cardHeight($1, colWidth) }
                + key.spacing * CGFloat(max(0, bucket.count - 1))
            if h > maxH { maxH = h }
        }
        return Cache(key: key, colWidth: colWidth, buckets: buckets, height: max(1, maxH))
    }

    var body: some View {
        let l = layout
        // 占位主体：最小宽=0 → 永远贴合父容器提议宽（断反馈环）；高度=内容高（供 ScrollView 判定）。
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: l.height)
            // 测“可用宽”（= 父容器提议宽），非内容宽；>0.5 才更新，避免抖动。
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { newWidth in
                if abs(newWidth - width) > 0.5 { width = newWidth }
            }
            .onChange(of: cacheKey) { _, newKey in cache = makeLayout(newKey) }
            // 分栏以 overlay 呈现：不参与主体尺寸 → 绝不上抬主体最小宽；越界由 clipped 裁掉。
            .overlay(alignment: .topLeading) {
                if width > 0 { columnsView(colWidth: l.colWidth, buckets: l.buckets) }
            }
            .clipped()
    }

    @ViewBuilder
    private func columnsView(colWidth: CGFloat, buckets: [[Item]]) -> some View {
        HStack(alignment: .top, spacing: spacing) {
            ForEach(0..<buckets.count, id: \.self) { c in
                VStack(spacing: spacing) {
                    ForEach(buckets[c]) { item in
                        content(item)
                            .frame(width: colWidth, height: cardHeight(item, colWidth), alignment: .top)
                            .clipped()
                    }
                }
                .frame(width: colWidth, alignment: .top)
            }
        }
    }

    private func distribute(into cols: Int, colWidth: CGFloat) -> [[Item]] {
        var buckets: [[Item]] = Array(repeating: [], count: cols)
        var heights = Array(repeating: CGFloat(0), count: cols)
        for item in items {
            let idx = heights.enumerated().min(by: { $0.element < $1.element })!.offset
            buckets[idx].append(item)
            heights[idx] += cardHeight(item, colWidth) + spacing
        }
        return buckets
    }

    /// 卡片高度 = 列宽 / 真实宽高比；异常比例（0 / NaN / 负）回退 1.4，避免 0 高卡片。
    private func cardHeight(_ item: Item, _ colWidth: CGFloat) -> CGFloat {
        let ar = aspectRatio(item)
        return ar.isFinite && ar > 0 ? colWidth / ar : colWidth * 1.4
    }
}
