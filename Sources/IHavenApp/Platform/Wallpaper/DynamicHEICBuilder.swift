import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// 原生 macOS 浅色 / 深色动态桌面 `.heic` 打包器（纯公开 `ImageIO` + XMP 元数据，零私有 API）。
///
/// 原理：在多帧 HEIC 容器中写入浅色（index 0）与深色（index 1）两张图，
/// 并在第 0 帧的 XMP 元数据里写入 Apple 公开的 `apple_desktop:apr` 标签
/// （值为 `["l": 0, "d": 1]` 的 binary plist Base64）。系统在浅色/深色模式切换时
/// 会原生切换两帧，无需任何后台常驻进程、零额外功耗、锁屏同步生效。
enum DynamicHEICBuilder {
    static func build(lightURL: URL, darkURL: URL, outputURL: URL? = nil) async throws -> URL {
        let targetURL = outputURL ?? defaultOutputURL(lightURL: lightURL, darkURL: darkURL)
        return try await Task.detached(priority: .userInitiated) {
            try buildOffMain(lightURL: lightURL, darkURL: darkURL, outputURL: targetURL)
        }.value
    }

    nonisolated private static func buildOffMain(
        lightURL: URL, darkURL: URL, outputURL: URL
    ) throws -> URL {
        guard let lightImage = loadOrientedCGImage(from: lightURL),
              let darkImage = loadOrientedCGImage(from: darkURL) else {
            throw DynamicHEICError.missingSourceImage
        }
        try? FileManager.default.createDirectory(
            at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        guard let dest = CGImageDestinationCreateWithURL(
            outputURL as CFURL, UTType.heic.identifier as CFString, 2, nil
        ) else {
            throw DynamicHEICError.unsupportedDestination
        }

        let metadata = try makeAppearanceMetadata()
        let options: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.92]
        CGImageDestinationAddImageAndMetadata(dest, lightImage, metadata, options as CFDictionary)
        CGImageDestinationAddImage(dest, darkImage, options as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw DynamicHEICError.finalizeFailed
        }
        return outputURL
    }

    nonisolated private static func makeAppearanceMetadata() throws -> CGImageMetadata {
        let plistDict: [String: Int] = ["l": 0, "d": 1]
        let plistData = try PropertyListSerialization.data(
            fromPropertyList: plistDict, format: .binary, options: 0
        )
        let metadata = CGImageMetadataCreateMutable()
        let namespace = "http://ns.apple.com/namespace/1.0/" as CFString
        let prefix = "apple_desktop" as CFString
        guard CGImageMetadataRegisterNamespaceForPrefix(metadata, namespace, prefix, nil) else {
            throw DynamicHEICError.metadataEncodeFailed
        }
        guard let tag = CGImageMetadataTagCreate(
            namespace, prefix, "apr" as CFString, .string, plistData.base64EncodedString() as CFString
        ), CGImageMetadataSetTagWithPath(metadata, nil, "apple_desktop:apr" as CFString, tag) else {
            throw DynamicHEICError.metadataEncodeFailed
        }
        return metadata
    }

    nonisolated private static func loadOrientedCGImage(from url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetCount(source) > 0 else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 16384,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary)
    }

    private static func defaultOutputURL(lightURL: URL, darkURL: URL) -> URL {
        let dir = AppPaths.sub("DynamicHEIC")
        let lName = lightURL.deletingPathExtension().lastPathComponent
        let dName = darkURL.deletingPathExtension().lastPathComponent
        return dir.appendingPathComponent("appearance-\(lName)-\(dName).heic")
    }
}

/// 静态浅色 / 深色壁纸对监听器：监听系统外观切换通知并按当前模式自动铺对应壁纸。
@MainActor
final class AppearanceWallpaperMonitor {
    static let storageKey = "ihaven.appearanceWallpaperPair"
    static let shared = AppearanceWallpaperMonitor(engine: SystemWallpaperEngine())

    private let engine: WallpaperEngine
    private var pair = AppearanceWallpaperPair()
    private var observer: NSObjectProtocol?

    init(engine: WallpaperEngine) {
        self.engine = engine
    }

    /// App 启动时从 UserDefaults 恢复监听（不强行覆盖当前桌面，仅在系统切换浅/深色时生效）。
    func startFromDefaults() {
        guard let data = UserDefaults.standard.data(forKey: Self.storageKey),
              let decoded = try? JSONDecoder().decode(AppearanceWallpaperPair.self, from: data) else {
            return
        }
        configure(decoded, applyImmediately: false)
    }

    func configure(_ newPair: AppearanceWallpaperPair, applyImmediately: Bool = true) {
        pair = newPair
        if pair.isEnabled && pair.isComplete {
            start()
            if applyImmediately { applyCurrentAppearance() }
        } else {
            stop()
        }
    }

    func start() {
        guard observer == nil else { return }
        let name = Notification.Name("AppleInterfaceThemeChangedNotification")
        observer = DistributedNotificationCenter.default().addObserver(
            forName: name, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.applyCurrentAppearance() }
        }
    }

    func stop() {
        if let observer {
            DistributedNotificationCenter.default().removeObserver(observer)
            self.observer = nil
        }
    }

    func applyCurrentAppearance() {
        guard pair.isEnabled, pair.isComplete else { return }
        let isDark = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
        let path = isDark ? pair.darkPath : pair.lightPath
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try? engine.setWallpaper(fileURL: url, for: nil, mode: .fill, fillColor: nil)
    }
}
