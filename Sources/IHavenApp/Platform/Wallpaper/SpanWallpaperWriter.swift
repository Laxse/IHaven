import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// 跨屏拼接写入器的本地错误。全部带中文描述，Feature 直接显示 localizedDescription。
enum SpanWriterError: LocalizedError {
    case unreadableImage
    case cropFailed
    case writeFailed
    case noScreens
    case screenMissing(CGDirectDisplayID)
    case countMismatch

    var errorDescription: String? {
        switch self {
        case .unreadableImage: return String(localized: "无法读取该图片，请确认它是本机上的有效图片文件")
        case .cropFailed: return String(localized: "按屏幕区域切图失败，请换一张更大的源图")
        case .writeFailed: return String(localized: "切图结果写入失败，请检查磁盘空间")
        case .noScreens: return String(localized: "未检测到可设置的显示器")
        case .screenMissing(let id): return String(localized: "找不到显示器（ID \(id)），可能已断开连接")
        case .countMismatch: return String(localized: "切图数量与屏幕数量不一致，已中止设置")
        }
    }
}

/// 跨屏拼接写入器：`SpanLayout` 算出的每屏源矩形 → 本地切片文件 → 逐屏设置静态壁纸。
///
/// 为什么必须先把切片写成文件：`NSWorkspace.setDesktopImageURL(_:for:options:)` 只接受
/// 一个本地 URL + 一块屏，**没有源矩形参数**。不预渲染就没有精确切图，只能是系统居中裁切。
/// 写入 options 用 `.scaleAxesIndependently`：切片宽高比已等于该屏 point 宽高比，
/// 拉伸到物理像素不会变形，也不会被系统二次裁切。
///
/// 切图写法沿用 ADR-018 客户端预裁切的实现（EXIF 转正 + ImageIO 全分辨率 + JPEG 原子写），
/// 但产物落在 `AppPaths.crops/Span/`，与单屏裁剪缓存分开，避免互相覆盖。
@MainActor
@Observable
final class SpanWallpaperWriter: SpanWallpaperWriting {
    func render(source: URL, layout: SpanLayout) async throws -> [URL] {
        guard source.isFileURL else { throw SpanWriterError.unreadableImage }
        guard !layout.slices.isEmpty else { throw SpanWriterError.cropFailed }
        let dir = AppPaths.crops.appendingPathComponent("Span", isDirectory: true)
        return try await Task.detached(priority: .userInitiated) {
            try Self.renderOffMain(source: source, layout: layout, outputDir: dir)
        }.value
    }

    nonisolated private static func renderOffMain(
        source: URL, layout: SpanLayout, outputDir dir: URL
    ) throws -> [URL] {
        let image = try loadOriented(source)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let base = source.deletingPathExtension().lastPathComponent
        var output: [URL] = []
        output.reserveCapacity(layout.slices.count)
        for (index, slice) in layout.slices.enumerated() {
            let rect = slice.sourceRect
            guard !rect.isNull, rect.width >= 1, rect.height >= 1,
                  let cropped = image.cropping(to: rect) else { throw SpanWriterError.cropFailed }
            // 序号 + 像素尺寸命名：同一源图 + 同一布局可确定性复用，多屏产物不会互相覆盖。
            let name = String(format: "%@-span-%d-%dx%d.jpg", base, index + 1,
                              Int(rect.width), Int(rect.height))
            let url = dir.appendingPathComponent(name)
            try writeJPEG(cropped, to: url)
            output.append(url)
        }
        return output
    }

    func apply(images: [URL], screens: [SpanScreen]) throws {
        guard !screens.isEmpty else { throw SpanWriterError.noScreens }
        guard images.count == screens.count else { throw SpanWriterError.countMismatch }
        let options: [NSWorkspace.DesktopImageOptionKey: Any] = [
            .imageScaling: NSNumber(value: NSImageScaling.scaleAxesIndependently.rawValue),
        ]
        for (url, screen) in zip(images, screens) {
            guard url.isFileURL else { throw SpanWriterError.unreadableImage }
            guard let target = NSScreen.screens.first(where: { $0.cgDirectDisplayID == screen.id }) else {
                throw SpanWriterError.screenMissing(screen.id)
            }
            try NSWorkspace.shared.setDesktopImageURL(url, for: target, options: options)
        }
    }

    /// 全分辨率 + 已应用 EXIF 方向的 CGImage。带 EXIF orientation 的图不先转正会让
    /// 「按像素坐标切出来的那块」和源图差一个 90°，属于肉眼可见但极难归因的错裁。
    nonisolated private static func loadOriented(_ url: URL) throws -> CGImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetCount(source) > 0 else { throw SpanWriterError.unreadableImage }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 16384,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw SpanWriterError.unreadableImage
        }
        return image
    }

    nonisolated private static func writeJPEG(_ image: CGImage, to url: URL, quality: Double = 0.92) throws {
        try? FileManager.default.removeItem(at: url)
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            data, UTType.jpeg.identifier as CFString, 1, nil) else { throw SpanWriterError.writeFailed }
        CGImageDestinationAddImage(dest, image,
                                   [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw SpanWriterError.writeFailed }
        try data.write(to: url, options: .atomic)
    }
}
