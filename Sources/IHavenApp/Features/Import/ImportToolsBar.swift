import AppKit
import SwiftUI

/// 导入页的工具栏与内联结果面板：
/// 1. 离线 Vision 相似图去重（内联展开结果，不挂子 sheet 以防被主窗口模态抑制）；
/// 2. 本地文件夹监听（Watch Folder，适合绑定 iCloud Drive / Syncthing 同步目录）。
struct ImportToolsBar: View {
    private static let watchKey = WatchFolderService.storageKey
    private static let watcher = WatchFolderService.shared

    @Bindable var library: LocalLibraryViewModel
    var onMessage: (String) -> Void
    var onDeleteRequest: (ImportedWallpaper) -> Void

    @State private var isScanningDuplicates = false
    @State private var duplicateGroups: [[ImportedWallpaper]] = []
    @State private var hasScannedDuplicates = false
    @State private var watchConfig: WatchFolderConfig

    init(library: LocalLibraryViewModel,
         onMessage: @escaping (String) -> Void,
         onDeleteRequest: @escaping (ImportedWallpaper) -> Void) {
        self.library = library
        self.onMessage = onMessage
        self.onDeleteRequest = onDeleteRequest
        if let data = UserDefaults.standard.data(forKey: Self.watchKey),
           let decoded = try? JSONDecoder().decode(WatchFolderConfig.self, from: data) {
            _watchConfig = State(initialValue: decoded)
        } else {
            _watchConfig = State(initialValue: WatchFolderConfig())
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: IHaven.Space.s3.rawValue) {
            HStack(spacing: IHaven.Space.s3.rawValue) {
                Button {
                    scanDuplicates()
                } label: {
                    Label(isScanningDuplicates ? LocalizedStringKey("正在分析相似图…") : LocalizedStringKey("查找相似图"),
                          systemImage: "square.on.square.dashed")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(library.images.count < 2 || isScanningDuplicates)

                Button {
                    chooseWatchFolder()
                } label: {
                    Label(watchConfig.folderPath.isEmpty
                          ? LocalizedStringKey("监听同步文件夹…")
                          : LocalizedStringKey("更换监听目录…"),
                          systemImage: "folder.badge.gearshape")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                if !watchConfig.folderPath.isEmpty {
                    Toggle(isOn: Binding(
                        get: { watchConfig.isEnabled },
                        set: { enabled in
                            watchConfig.isEnabled = enabled
                            persistAndSyncWatcher()
                        }
                    )) {
                        Text(URL(fileURLWithPath: watchConfig.folderPath).lastPathComponent)
                            .font(IHaven.Font.system(.xs))
                            .foregroundStyle(IHaven.Color.fg2)
                            .lineLimit(1)
                    }
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }
                Spacer(minLength: 0)
            }

            if hasScannedDuplicates {
                duplicatePanel
            }
        }
        .onChange(of: library.images.map(\.id)) { _, ids in
            guard hasScannedDuplicates else { return }
            let valid = Set(ids)
            duplicateGroups = duplicateGroups
                .map { $0.filter { valid.contains($0.id) } }
                .filter { $0.count >= 2 }
        }
    }

    @ViewBuilder
    private var duplicatePanel: some View {
        VStack(alignment: .leading, spacing: IHaven.Space.s3.rawValue) {
            HStack {
                Text(duplicateGroups.isEmpty
                     ? LocalizedStringKey("未发现明显重复或高度相似的图片")
                     : LocalizedStringKey("发现 \(duplicateGroups.count) 组相似图片"))
                    .font(IHaven.Font.system(.sm, IHaven.Font.weightEmphasize))
                    .foregroundStyle(IHaven.Color.fg)
                Spacer()
                Button("收起") {
                    hasScannedDuplicates = false
                    duplicateGroups = []
                }
                .buttonStyle(.plain)
                .font(IHaven.Font.system(.xs))
                .foregroundStyle(IHaven.Color.meta)
            }

            ForEach(Array(duplicateGroups.enumerated()), id: \.offset) { idx, group in
                VStack(alignment: .leading, spacing: IHaven.Space.s2.rawValue) {
                    Text("相似组 \(idx + 1)（\(group.count) 张）")
                        .font(IHaven.Font.system(.xs))
                        .foregroundStyle(IHaven.Color.meta)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: IHaven.Space.s3.rawValue) {
                            ForEach(group) { item in
                                HStack(spacing: IHaven.Space.s2.rawValue) {
                                    Text(item.fileName)
                                        .font(IHaven.Font.system(.xs))
                                        .foregroundStyle(IHaven.Color.fg)
                                        .lineLimit(1)
                                        .frame(maxWidth: 140, alignment: .leading)
                                    Button("删除") { onDeleteRequest(item) }
                                        .buttonStyle(.bordered)
                                        .controlSize(.mini)
                                }
                                .padding(.horizontal, IHaven.Space.s3.rawValue)
                                .padding(.vertical, IHaven.Space.s2.rawValue)
                                .background(IHaven.Color.surface,
                                            in: RoundedRectangle(cornerRadius: IHaven.Radius.sm.rawValue))
                            }
                        }
                    }
                }
            }
        }
        .padding(IHaven.Space.s4.rawValue)
        .background(IHaven.Color.bgChrome, in: RoundedRectangle(cornerRadius: IHaven.Radius.md.rawValue))
        .overlay(RoundedRectangle(cornerRadius: IHaven.Radius.md.rawValue).stroke(IHaven.Color.border))
    }

    private func scanDuplicates() {
        let items = library.images
        guard items.count >= 2, !isScanningDuplicates else { return }
        isScanningDuplicates = true
        let byURL = Dictionary(
            items.map { (URL(fileURLWithPath: $0.filePath), $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let urls = items.map { URL(fileURLWithPath: $0.filePath) }
        Task {
            let urlGroups = await VisionWallpaperAnalyzer.findDuplicateGroups(in: urls)
            duplicateGroups = urlGroups.map { $0.compactMap { byURL[$0] } }.filter { $0.count >= 2 }
            hasScannedDuplicates = true
            isScanningDuplicates = false
        }
    }

    private func chooseWatchFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        watchConfig = WatchFolderConfig(folderPath: url.path, isEnabled: true)
        persistAndSyncWatcher()
    }

    private func persistAndSyncWatcher() {
        if let data = try? JSONEncoder().encode(watchConfig) {
            UserDefaults.standard.set(data, forKey: Self.watchKey)
        }
        syncWatcherIfNeeded()
    }

    private func syncWatcherIfNeeded() {
        guard watchConfig.isEnabled, !watchConfig.folderPath.isEmpty else {
            Self.watcher.stopWatching()
            return
        }
        let folder = URL(fileURLWithPath: watchConfig.folderPath)
        let lib = library
        do {
            try Self.watcher.startWatching(folder: folder) { snapshot in
                Task { @MainActor in
                    let existingNames = Set(lib.images.map(\.fileName))
                    let newFiles = snapshot.imageFiles.filter { !existingNames.contains($0.lastPathComponent) }
                    if !newFiles.isEmpty {
                        lib.importURLs(newFiles)
                    }
                }
            }
        } catch {
            onMessage(error.localizedDescription)
        }
    }
}
