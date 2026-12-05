import CoreGraphics
import Foundation

/// 跨屏拼接（F15，实验性）的纯几何模型：把多块屏按 origin 排成整体画布，
/// 再把源图等比映射到画布，算出每屏该切哪一块源像素。
///
/// 三条必须先说清的事实（PRD §5.4）：
/// 1. macOS 没有原生跨屏拼接，系统 API 只接受「某块屏 + 一张图」，所以只能自己切图再逐屏写。
/// 2. 混合 DPI 时「数学正确」的切图在视觉上仍可能错位 —— `seamError` 就是给 UI 的诚实提示，
///    不是装饰。**做出来错位比没有更糟**，所以误差 > 0 时必须显式警告并要求真机验证。
/// 3. 屏幕高度不同 / origin 偏移时接缝不是一条直线 —— 这里按每屏自己的矩形算，不假设水平缝。
///
/// 本文件只依赖 Foundation / CoreGraphics；坐标全部是 source 坐标系的像素（左上原点）。
struct SpanLayout: Sendable {
    /// 源图像素尺寸（已应用 EXIF 方向后的实际像素，不是 point）。
    let sourceSize: CGSize
    /// 参与拼接的屏幕（屏幕 point 几何 + 各自的 backingScaleFactor）。
    let screens: [SpanScreen]
    /// 每屏对应的源矩形，顺序与 `screens` 一致。
    let slices: [SpanSlice]

    init(sourceSize: CGSize, screens: [SpanScreen]) {
        self.sourceSize = sourceSize
        self.screens = screens
        self.slices = Self.compute(sourceSize: sourceSize, screens: screens)
    }

    /// 接缝最大错位（物理像素）。0 = 当前配置未检测到错位；> 0 = UI 必须警告。
    var seamErrorPixels: CGFloat { Self.seamError(sourceSize: sourceSize, screens: screens) }

    /// 按屏幕的 point 几何求整体画布，等比覆盖源图，逐屏切出源矩形。
    ///
    /// 关键取舍：**画布映射只用 point，输出分辨率才用各自的 scale**。
    /// - 画布是各屏 frame 的并集（含偏移 gap），所以异高度 / 非 (0,0) origin 都自然成立。
    /// - 覆盖（cover）而非 contain：源图铺满画布，不产生需要填色的空洞。
    /// - 每屏源矩形的宽高比 == 该屏 point 宽高比，渲染成该屏物理像素时不会二次裁切。
    /// - 相邻两屏的公共边界用同一个浮点值取整，不会各自差 1px。
    static func compute(sourceSize: CGSize, screens: [SpanScreen]) -> [SpanSlice] {
        guard !screens.isEmpty, sourceSize.width > 1, sourceSize.height > 1 else { return [] }
        var minX = CGFloat.greatestFiniteMagnitude
        var minY = CGFloat.greatestFiniteMagnitude
        var maxX = -CGFloat.greatestFiniteMagnitude
        var maxY = -CGFloat.greatestFiniteMagnitude
        for screen in screens {
            minX = min(minX, screen.origin.x)
            minY = min(minY, screen.origin.y)
            maxX = max(maxX, screen.origin.x + screen.size.width)
            maxY = max(maxY, screen.origin.y + screen.size.height)
        }
        let canvasWidth = maxX - minX
        let canvasHeight = maxY - minY
        guard canvasWidth > 0, canvasHeight > 0 else { return [] }
        let mapping = max(canvasWidth / sourceSize.width, canvasHeight / sourceSize.height)
        guard mapping > 0 else { return [] }
        let cropX = max(0, (sourceSize.width - canvasWidth / mapping) / 2)
        let cropY = max(0, (sourceSize.height - canvasHeight / mapping) / 2)
        let sourceBounds = CGRect(origin: .zero, size: sourceSize)

        return screens.map { screen in
            let left = cropX + (screen.origin.x - minX) / mapping
            let right = cropX + (screen.origin.x + screen.size.width - minX) / mapping
            // AppKit 的 y 向上、图片像素 y 向下：用画布顶边减去屏顶边做翻转。
            let top = cropY + (maxY - (screen.origin.y + screen.size.height)) / mapping
            let bottom = cropY + (maxY - screen.origin.y) / mapping
            let rect = CGRect(x: floor(left), y: floor(top),
                              width: max(1, floor(right) - floor(left)),
                              height: max(1, floor(bottom) - floor(top)))
                .intersection(sourceBounds)
            return SpanSlice(screenID: screen.id, sourceRect: rect)
        }
    }

    /// 接缝误差：比较每屏「一个源像素对应多少物理像素」。
    ///
    /// 完美拼接要求所有屏密度一致。在 `compute` 的同一套等比映射下，每屏密度恰为
    /// `scale × mapping` —— 所以 **scale 全相同则误差为 0**（包括异高度、origin 偏移、
    /// 源图比例不符的完美配置），Retina + 非 Retina 混用时则必然不为 0。
    /// `compute` 的整像素取整最多带来 1px 误差，属于可接受范围，不计入这里。
    /// 返回值是把密度差换算到该屏物理宽度上的像素数；单屏没有接缝，返回 0。
    static func seamError(sourceSize: CGSize, screens: [SpanScreen]) -> CGFloat {
        guard screens.count >= 2, sourceSize.width > 1, sourceSize.height > 1 else { return 0 }
        var minX = CGFloat.greatestFiniteMagnitude
        var minY = CGFloat.greatestFiniteMagnitude
        var maxX = -CGFloat.greatestFiniteMagnitude
        var maxY = -CGFloat.greatestFiniteMagnitude
        for screen in screens {
            minX = min(minX, screen.origin.x)
            minY = min(minY, screen.origin.y)
            maxX = max(maxX, screen.origin.x + screen.size.width)
            maxY = max(maxY, screen.origin.y + screen.size.height)
        }
        let mapping = max((maxX - minX) / sourceSize.width, (maxY - minY) / sourceSize.height)
        guard mapping > 0 else { return 0 }
        let densities = screens.map { $0.scale * mapping }
        let reference = densities.reduce(0, +) / CGFloat(densities.count)
        guard reference > 0 else { return 0 }
        var worst: CGFloat = 0
        for (screen, density) in zip(screens, densities) {
            let physicalWidth = screen.size.width * screen.scale
            worst = max(worst, abs(density - reference) / reference * physicalWidth)
        }
        return worst
    }
}

/// 一块参与拼接的屏幕。`origin` / `size` 是 point，`scale` 是 backingScaleFactor；
/// 物理像素 = size × scale。**不能拿 point 直接当像素切图。**
struct SpanScreen: Sendable, Identifiable {
    let id: CGDirectDisplayID
    let origin: CGPoint
    let size: CGSize
    let scale: CGFloat

    var pixelSize: CGSize {
        CGSize(width: size.width * scale, height: size.height * scale)
    }
}

/// 一块屏对应的源图区域（source 像素坐标，左上原点）。
struct SpanSlice: Sendable, Identifiable {
    let screenID: CGDirectDisplayID
    let sourceRect: CGRect

    var id: CGDirectDisplayID { screenID }
}
