import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum WallpaperEffectError: LocalizedError, Sendable {
    case unreadableSource
    case renderFailed
    case writeFailed

    var errorDescription: String? {
        switch self {
        case .unreadableSource:
            return String(localized: "无法读取源图片进行预处理")
        case .renderFailed:
            return String(localized: "应用壁纸护眼滤镜失败")
        case .writeFailed:
            return String(localized: "保存预处理壁纸失败，请检查磁盘空间")
        }
    }
}

/// 非破坏性壁纸视觉预处理管线（CoreImage）：
/// 支持顶部菜单栏渐变暗角、整体轻度压暗与高斯柔焦，全部在后台线程渲染并缓存至 `Crops/Effects/`。
enum WallpaperEffectProcessor {
    private static let sharedContext = CIContext(options: [.useSoftwareRenderer: false])

    static func process(source: URL, effect: WallpaperEffect, outputDir: URL? = nil) async throws -> URL {
        if effect.isIdentity { return source }
        let dir = outputDir ?? AppPaths.crops.appendingPathComponent("Effects", isDirectory: true)
        return try await Task.detached(priority: .userInitiated) {
            try processOffMain(source: source, effect: effect, outputDir: dir)
        }.value
    }

    nonisolated static func processOffMain(
        source: URL, effect: WallpaperEffect, outputDir: URL
    ) throws -> URL {
        if effect.isIdentity { return source }
        try? FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

        let base = source.deletingPathExtension().lastPathComponent
        let outputURL = outputDir.appendingPathComponent("\(base)-\(effect.cacheSignature).jpg")
        if FileManager.default.fileExists(atPath: outputURL.path) {
            return outputURL
        }

        guard let input = CIImage(contentsOf: source, options: [.applyOrientationProperty: true]) else {
            throw WallpaperEffectError.unreadableSource
        }
        let extent = input.extent
        var current = input

        // 1. 高斯柔焦（先 clampedToExtent 再裁回原尺寸，避免四周边缘透黑）。
        if effect.blurRadius > 0.01 {
            current = current
                .clampedToExtent()
                .applyingGaussianBlur(sigma: effect.blurRadius)
                .cropped(to: extent)
        }

        // 2. 整体压暗：叠加半透明纯黑层，比调曝光更自然且不偏色。
        if effect.dimAmount > 0.001 {
            let veil = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: effect.dimAmount))
                .cropped(to: extent)
            current = veil.composited(over: current)
        }

        // 3. 顶部菜单栏渐变暗角：CoreImage 原点在左下角，故顶部区间为 [maxY - scrimH, maxY]。
        if effect.menuBarScrim, let gradient = CIFilter(name: "CILinearGradient") {
            let scrimHeight = max(extent.height * 0.10, 48)
            gradient.setValue(CIVector(x: extent.midX, y: extent.maxY), forKey: "inputPoint0")
            gradient.setValue(CIColor(red: 0, green: 0, blue: 0, alpha: 0.48), forKey: "inputColor0")
            gradient.setValue(CIVector(x: extent.midX, y: extent.maxY - scrimHeight), forKey: "inputPoint1")
            gradient.setValue(CIColor(red: 0, green: 0, blue: 0, alpha: 0), forKey: "inputColor1")
            if let scrim = gradient.outputImage?.cropped(to: extent) {
                current = scrim.composited(over: current)
            }
        }

        guard let cgImage = sharedContext.createCGImage(current, from: extent) else {
            throw WallpaperEffectError.renderFailed
        }
        try writeJPEG(cgImage, to: outputURL)
        return outputURL
    }

    nonisolated private static func writeJPEG(_ image: CGImage, to url: URL, quality: Double = 0.92) throws {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            data, UTType.jpeg.identifier as CFString, 1, nil
        ) else {
            throw WallpaperEffectError.writeFailed
        }
        CGImageDestinationAddImage(
            dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary
        )
        guard CGImageDestinationFinalize(dest) else {
            throw WallpaperEffectError.writeFailed
        }
        try data.write(to: url, options: .atomic)
    }
}
