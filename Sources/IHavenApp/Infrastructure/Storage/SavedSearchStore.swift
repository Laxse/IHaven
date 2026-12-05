import Foundation

/// 保存的搜索持久化：JSON 文件落在 `AppPaths.root/saved-searches.json`，不碰数据库协议。
///
/// - 用 `@Observable` + `@MainActor`，和其它 ViewModel 一致（ADR-004 禁用旧状态管理 API）。
/// - 写失败不静默吞：落到 `lastError` 供界面展示。`persist()` 保留内存变更，便于用户重试。
/// - 注入 `fileURL` 只为测试；默认路径的唯一来源仍是 `AppPaths.root`。
@MainActor
@Observable
final class SavedSearchStore {
    var searches: [SavedSearch] = []
    /// 最近一次读 / 写失败的中文说明；成功时清空。
    var lastError: String?

    private let fileURL: URL
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? AppPaths.root.appendingPathComponent("saved-searches.json")
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        decoder.dateDecodingStrategy = .iso8601
        load()
    }

    /// 从磁盘重新载入；文件不存在视为正常空列表。
    func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            lastError = nil
            return
        }
        do {
            let data = try Data(contentsOf: fileURL)
            searches = try decoder.decode([SavedSearch].self, from: data)
            lastError = nil
        } catch {
            lastError = "读取保存的搜索失败：\(error.localizedDescription)"
        }
    }

    /// 用当前 query 新增一条；空名字直接忽略。
    func add(name: String, query: BrowseQuery) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        searches.append(SavedSearch(name: trimmed, query: query))
        persist()
    }

    func remove(id: UUID) {
        searches.removeAll { $0.id == id }
        persist()
    }

    func rename(id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = searches.firstIndex(where: { $0.id == id }) else { return }
        searches[index].name = trimmed
        persist()
    }

    private func persist() {
        do {
            let data = try encoder.encode(searches)
            try data.write(to: fileURL, options: .atomic)
            lastError = nil
        } catch {
            lastError = "保存搜索失败：\(error.localizedDescription)"
        }
    }
}
