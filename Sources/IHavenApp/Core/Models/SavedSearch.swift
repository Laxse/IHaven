import Foundation

/// 保存的搜索 / 智能相册：把当前 `BrowseQuery` 起个名字存下来，之后一键回到同一组筛选。
///
/// - Core 层模型：**只 import Foundation**。`summary` 在这里自己生成，不调用 Browse 层的
///   `browseActiveFilterChips`（反向依赖会破 ADR-009）。
/// - `Hashable` 只按 `id` 哈希：`BrowseQuery` 当前是 `Equatable` 而非 `Hashable`；
///   自定义 `hash(into:)` 不阻断编译器按全部字段合成 `==`。
/// - 智能相册字段是数据模型预留：标记后按 query 动态过滤收藏，不改 Album / 数据库。
struct SavedSearch: Identifiable, Codable, Sendable, Hashable {
    let id: UUID
    var name: String
    var query: BrowseQuery
    let createdAt: Date

    /// true 表示这是一条「按 query 动态过滤收藏」的虚拟相册。
    var isSmartAlbum: Bool = false
    /// 智能相册显示名；nil 时回退到 `name`。
    var smartAlbumName: String? = nil

    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    init(id: UUID = UUID(), name: String, query: BrowseQuery, createdAt: Date = Date(),
         isSmartAlbum: Bool = false, smartAlbumName: String? = nil) {
        self.id = id
        self.name = name
        self.query = query
        self.createdAt = createdAt
        self.isSmartAlbum = isSmartAlbum
        self.smartAlbumName = smartAlbumName
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, query, createdAt, isSmartAlbum, smartAlbumName
    }

    /// 兼容缺少智能相册字段的旧 JSON：合成解码遇到缺键会直接抛错。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        query = try c.decode(BrowseQuery.self, forKey: .query)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        isSmartAlbum = try c.decodeIfPresent(Bool.self, forKey: .isSmartAlbum) ?? false
        smartAlbumName = try c.decodeIfPresent(String.self, forKey: .smartAlbumName)
    }

    /// 人类可读摘要（中文直接写源码，不动 lproj）。
    var summary: String {
        var parts: [String] = []
        let keyword = query.q.trimmingCharacters(in: .whitespacesAndNewlines)
        if !keyword.isEmpty { parts.append("关键词 \(keyword)") }
        switch query.categories {
        case .general: parts.append("综合")
        case .anime: parts.append("动漫")
        case .people: parts.append("人物")
        case .all: break
        }
        if query.sorting != .dateAdded { parts.append(Self.sortingLabel(query.sorting)) }
        if query.order == .asc { parts.append("升序") }
        if query.sorting == .toplist || query.sorting == .toplistRandom {
            parts.append(Self.topRangeLabel(query.topRange))
        }
        if !query.atleast.isEmpty { parts.append(Self.resolutionLabel(query.atleast)) }
        if query.resolution != .unspecified { parts.append("分辨率 \(query.resolution.rawValue)") }
        if query.ratio != .unspecified {
            parts.append("比例 \(query.ratio.rawValue.replacingOccurrences(of: "x", with: ":"))")
        }
        if !query.color.isEmpty { parts.append("色 #\(query.color)") }
        if query.purity != PurityFilter.browseDefault {
            parts.append(query.purity.nsfw ? "含 NSFW" : "自定义纯度")
        }
        return parts.isEmpty ? "全部壁纸" : parts.joined(separator: " · ")
    }

    private static func sortingLabel(_ value: Sorting) -> String {
        switch value {
        case .dateAdded: "最新上传"
        case .relevance: "相关度"
        case .random: "随机"
        case .views: "最多浏览"
        case .favorites: "最多收藏"
        case .toplist: "热门榜"
        case .toplistRandom: "热门随机"
        }
    }

    private static func topRangeLabel(_ value: TopRange) -> String {
        switch value {
        case .day: "近一天"
        case .threeDays: "近三天"
        case .week: "近一周"
        case .month: "近一月"
        case .threeMonths: "近三月"
        case .sixMonths: "近半年"
        case .year: "近一年"
        }
    }

    private static func resolutionLabel(_ value: String) -> String {
        switch value {
        case "1920x1080": "≥1080p"
        case "2560x1440": "≥1440p"
        case "3840x2160": "≥4K"
        case "5120x2880": "≥5K"
        default: "≥\(value)"
        }
    }
}
