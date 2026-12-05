import CoreGraphics
import Foundation
import ImageIO
import Vision

/// 离线 AI 智能视觉辅助（纯 macOS 原生 `Vision` 框架，零费用、不联网、全后台执行）：
/// 1. 智能主体居中裁剪（`VNGenerateAttentionBasedSaliencyImageRequest`）；
/// 2. 本地库相似图 / 重复图聚类去重（`VNGenerateImageFeaturePrintRequest`）。
enum VisionWallpaperAnalyzer {
    /// 根据画面显著性焦点自动计算锁定屏幕比例的最佳裁剪选框；
    /// 若检测不到显著主体或图片不可读，则平滑回退到常规几何居中选框。
    static func suggestCropRect(for source: URL, aspect: CGFloat) async -> WallpaperCropRect {
        await Task.detached(priority: .userInitiated) {
            suggestCropRectSync(for: source, aspect: aspect)
        }.value
    }

    nonisolated static func suggestCropRectSync(for source: URL, aspect: CGFloat) -> WallpaperCropRect {
        guard let cgImage = loadCGImage(from: source) else { return .full }
        let size = CGSize(width: cgImage.width, height: cgImage.height)
        let base = WallpaperCropRect.centered(in: size, aspect: aspect)

        let request = VNGenerateAttentionBasedSaliencyImageRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return base
        }

        guard let obs = request.results?.first as? VNSaliencyImageObservation,
              let objects = obs.salientObjects, !objects.isEmpty else {
            return base
        }

        // 取面积最大的显著主体框（Vision 坐标系原点在左下，翻转 y 到左上坐标系）。
        let primary = objects.max { ($0.boundingBox.width * $0.boundingBox.height) < ($1.boundingBox.width * $1.boundingBox.height) }!
        let focusX = primary.boundingBox.midX
        let focusY = 1.0 - primary.boundingBox.midY

        return align(base, aroundX: focusX, focusY: focusY)
    }

    /// 纯几何对齐辅助（便于单测直接验证坐标系与边界钳制）：
    /// 将 `base` 选框中心移动到 `(focusX, focusY)` 并钳回 `[0, 1]`。
    nonisolated static func align(
        _ base: WallpaperCropRect, aroundX focusX: CGFloat, focusY: CGFloat
    ) -> WallpaperCropRect {
        let nx = focusX - base.width / 2
        let ny = focusY - base.height / 2
        return WallpaperCropRect(x: nx, y: ny, width: base.width, height: base.height).clamped()
    }

    /// 对一组本地壁纸文件计算特征指纹并聚类相似/重复组（返回每组至少 2 张的数组）。
    /// - parameter threshold: Vision FeaturePrint 欧氏距离阈值（经验值 0.30~0.40 适合近重复检测）。
    static func findDuplicateGroups(in files: [URL], threshold: Float = 0.35) async -> [[URL]] {
        await Task.detached(priority: .utility) {
            findDuplicateGroupsSync(in: files, threshold: threshold)
        }.value
    }

    nonisolated static func findDuplicateGroupsSync(in files: [URL], threshold: Float = 0.35) -> [[URL]] {
        guard files.count >= 2 else { return [] }
        var prints: [(url: URL, observation: VNFeaturePrintObservation)] = []
        prints.reserveCapacity(files.count)

        for url in files {
            if Task.isCancelled { return [] }
            guard let cgImage = loadCGImage(from: url) else { continue }
            let request = VNGenerateImageFeaturePrintRequest()
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            if (try? handler.perform([request])) != nil,
               let obs = request.results?.first as? VNFeaturePrintObservation {
                prints.append((url, obs))
            }
        }

        let n = prints.count
        guard n >= 2 else { return [] }
        var parent = Array(0..<n)

        func find(_ x: Int) -> Int {
            var cur = x
            while parent[cur] != cur {
                parent[cur] = parent[parent[cur]]
                cur = parent[cur]
            }
            return cur
        }
        func union(_ a: Int, _ b: Int) {
            let ra = find(a), rb = find(b)
            if ra != rb { parent[ra] = rb }
        }

        for i in 0..<n {
            for j in (i + 1)..<n {
                var distance: Float = .greatestFiniteMagnitude
                if (try? prints[i].observation.computeDistance(&distance, to: prints[j].observation)) != nil,
                   distance <= threshold {
                    union(i, j)
                }
            }
        }

        var buckets: [Int: [URL]] = [:]
        for i in 0..<n {
            buckets[find(i), default: []].append(prints[i].url)
        }
        return buckets.values
            .filter { $0.count >= 2 }
            .sorted { $0.count > $1.count }
    }

    nonisolated private static func loadCGImage(from url: URL) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetCount(src) > 0 else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1024,
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }
}
