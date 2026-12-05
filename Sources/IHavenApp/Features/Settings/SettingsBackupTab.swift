import SwiftUI

/// 设置 · 备份页签：纯本地 JSON 全量导出 / 恢复，绝不联网。
///
/// 恢复是唯一会覆盖现有本地数据的入口：必须经「打开面板 → 选文件 → 确认对话框」三步，
/// 对话框用 destructive 角色并把后果写明，确认后才调用批量替换。
@MainActor
struct SettingsBackupTab: View {
    private let backup = BackupService.shared

    @State private var hint: String?
    @State private var hintIsError = false
    @State private var pendingDocument: BackupDocument?

    var body: some View {
        VStack(alignment: .leading, spacing: IHaven.Space.s6.rawValue) {
            exportSection
            Divider().overlay(IHaven.Color.border)
            importSection
            if let hint {
                Text(hint)
                    .font(IHaven.Font.system(.xs))
                    .foregroundStyle(hintIsError ? IHaven.Color.danger : IHaven.Color.success)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("操作结果")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .confirmationDialog("恢复会覆盖本地数据", isPresented: isConfirming,
                            presenting: pendingDocument) { doc in
            Button("取消", role: .cancel) { pendingDocument = nil }
            Button("覆盖并恢复", role: .destructive) { restore(doc) }
        } message: { _ in
            Text("当前收藏、已设置记录、本地导入、相册与轮换规则会被备份文件完全替换，此操作不可撤销。")
        }
    }

    /// 由待恢复文档派生弹窗开关，省掉一个可能和文档不同步的独立 Bool。
    private var isConfirming: Binding<Bool> {
        Binding(get: { pendingDocument != nil },
                set: { if !$0 { pendingDocument = nil } })
    }

    // MARK: - 导出

    private var exportSection: some View {
        VStack(alignment: .leading, spacing: IHaven.Space.s5.rawValue) {
            sectionTitle("导出备份")
            Text("把收藏、已设置、本地导入、相册与轮换规则打包成一个 JSON 文件，由你选择保存位置。文件只留在本地，不会上传。")
                .font(IHaven.Font.system(.sm)).foregroundStyle(IHaven.Color.muted)
            Button("导出备份…") { export() }
                .buttonStyle(.borderedProminent)
                .accessibilityLabel("导出备份")
        }
    }

    // MARK: - 导入

    private var importSection: some View {
        VStack(alignment: .leading, spacing: IHaven.Space.s5.rawValue) {
            sectionTitle("从备份恢复")
            Text("选择之前导出的 JSON 文件。恢复会覆盖本机现有的收藏、已设置、本地导入、相册与轮换规则，请先导出当前数据留底。")
                .font(IHaven.Font.system(.sm)).foregroundStyle(IHaven.Color.muted)
            Button("从备份恢复…") { chooseAndLoad() }
                .buttonStyle(.bordered)
                .accessibilityLabel("从备份恢复")
        }
    }

    // MARK: - 行为

    private func export() {
        guard let url = backup.chooseExportURL(suggestedName: "IHaven-backup-\(Self.dateStamp()).json") else {
            return   // 用户取消：静默结束，不报错
        }
        do {
            try backup.exportCurrent(to: url)
            flash(String(localized: "备份已导出"), isError: false)
        } catch {
            flash(String(localized: "导出失败：\(error.localizedDescription)"), isError: true)
        }
    }

    private func chooseAndLoad() {
        guard let url = backup.chooseImportURL() else { return }
        do {
            pendingDocument = try backup.importDocument(from: url)
        } catch {
            flash(String(localized: "读取备份失败：\(error.localizedDescription)"), isError: true)
        }
    }

    private func restore(_ doc: BackupDocument) {
        do {
            try backup.restoreCurrent(doc)
            flash(String(localized: "已从备份恢复"), isError: false)
        } catch {
            flash(String(localized: "恢复失败：\(error.localizedDescription)"), isError: true)
        }
    }

    private func flash(_ text: String, isError: Bool) {
        hint = text
        hintIsError = isError
        Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            hint = nil
        }
    }

    private static func dateStamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: Date())
    }

    private func sectionTitle(_ s: LocalizedStringKey) -> some View {
        Text(s).font(IHaven.Font.system(.md, IHaven.Font.weightEmphasize)).foregroundStyle(IHaven.Color.fg)
    }
}
