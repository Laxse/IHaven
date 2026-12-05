import Foundation

/// 设壁纸前的非破坏性视觉预处理参数（Core 层纯值类型）。
///
/// 解决高亮度 / 高细节壁纸导致的顶部菜单栏文字与桌面图标可读性问题；
/// 产物落盘至 `Crops/Effects/` 缓存目录，不修改原图。
public struct WallpaperEffect: Codable, Sendable, Equatable {
    /// 顶部菜单栏渐变暗角（在画面顶部约 10% 高度叠加柔和深色渐变，提升菜单栏可读性）。
    public var menuBarScrim: Bool
    /// 整体压暗强度（0...0.6，0 表示不压暗）。
    public var dimAmount: Double
    /// 高斯柔焦半径（0...24 px，0 表示不模糊）。
    public var blurRadius: Double

    public static let none = WallpaperEffect()

    public init(menuBarScrim: Bool = false, dimAmount: Double = 0, blurRadius: Double = 0) {
        self.menuBarScrim = menuBarScrim
        self.dimAmount = min(max(dimAmount, 0), 0.6)
        self.blurRadius = min(max(blurRadius, 0), 24)
    }

    /// 无任何效果时直接复用原图，跳过 CoreImage 渲染管线。
    public var isIdentity: Bool {
        !menuBarScrim && dimAmount <= 0.001 && blurRadius <= 0.01
    }

    /// 用于缓存文件名去重的稳定短指纹。
    public var cacheSignature: String {
        let scrim = menuBarScrim ? "s1" : "s0"
        let dim = Int((dimAmount * 100).rounded())
        let blur = Int((blurRadius * 10).rounded())
        return "\(scrim)-d\(dim)-b\(blur)"
    }
}
