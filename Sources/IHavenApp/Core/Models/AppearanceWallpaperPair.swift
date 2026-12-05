import Foundation

/// 浅色 / 深色模式自适应壁纸对（Core 层纯值类型）。
///
/// 两种落地形态共用此模型：
/// 1. 静态双图监听：系统外观切换时由 `AppearanceWallpaperMonitor` 自动应用对应壁纸；
/// 2. 原生动态 `.heic`：由 `DynamicHEICBuilder` 打包成系统原生 Appearance Dynamic Desktop，
///    零后台进程耗电、锁屏无缝生效。
public struct AppearanceWallpaperPair: Codable, Sendable, Equatable {
    public var lightPath: String
    public var darkPath: String
    public var isEnabled: Bool

    public init(lightPath: String = "", darkPath: String = "", isEnabled: Bool = false) {
        self.lightPath = lightPath
        self.darkPath = darkPath
        self.isEnabled = isEnabled
    }

    public var isComplete: Bool {
        !lightPath.isEmpty && !darkPath.isEmpty
    }
}

public enum DynamicHEICError: LocalizedError, Sendable {
    case missingSourceImage
    case unsupportedDestination
    case metadataEncodeFailed
    case finalizeFailed

    public var errorDescription: String? {
        switch self {
        case .missingSourceImage:
            return String(localized: "浅色或深色源图片无法读取，请重新选择")
        case .unsupportedDestination:
            return String(localized: "当前系统不支持写入 HEIC 动态桌面文件")
        case .metadataEncodeFailed:
            return String(localized: "写入动态桌面外观元数据失败")
        case .finalizeFailed:
            return String(localized: "生成动态桌面 HEIC 文件失败，请检查磁盘空间")
        }
    }
}
