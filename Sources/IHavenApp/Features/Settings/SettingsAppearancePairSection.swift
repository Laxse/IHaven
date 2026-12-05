import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 设置 ▸ 外观页签里的「浅色 / 深色自适应壁纸对」区块。
///
/// 独立拆出以守住 `SettingsView.swift` ≤ 300 行上限。
/// 支持两种模式：
/// 1. 静态双图监听（系统浅色/深色切换时自动替换壁纸）；
/// 2. 一键打包并应用系统原生动态桌面 `.heic`（零后台进程耗电）。
struct SettingsAppearancePairSection: View {
    private static let storageKey = "ihaven.appearanceWallpaperPair"
    private static let monitor = AppearanceWallpaperMonitor(engine: SystemWallpaperEngine())

    @State private var pair: AppearanceWallpaperPair
    @State private var isBuildingHEIC = false
    @State private var statusText: String?
    @State private var isError = false

    init() {
        let initial: AppearanceWallpaperPair
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode(AppearanceWallpaperPair.self, from: data) {
            initial = decoded
        } else {
            initial = AppearanceWallpaperPair()
        }
        _pair = State(initialValue: initial)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: IHaven.Space.s4.rawValue) {
            Text("浅色 / 深色自适应壁纸")
                .font(IHaven.Font.system(.md, IHaven.Font.weightEmphasize))
                .foregroundStyle(IHaven.Color.fg)
            Text("分别指定浅色与深色壁纸，可自动跟随系统外观切换，或打包为原生动态桌面 .heic（零后台功耗）。")
                .font(IHaven.Font.system(.sm))
                .foregroundStyle(IHaven.Color.muted)

            fileRow(title: "浅色壁纸", path: pair.lightPath) { pickImage(forLight: true) }
            fileRow(title: "深色壁纸", path: pair.darkPath) { pickImage(forLight: false) }

            Toggle(isOn: Binding(
                get: { pair.isEnabled },
                set: { enabled in
                    pair.isEnabled = enabled
                    persistAndSync()
                }
            )) {
                Text("跟随系统浅色 / 深色自动切换")
                    .font(IHaven.Font.system(.sm))
                    .foregroundStyle(IHaven.Color.fg)
            }
            .toggleStyle(.switch)
            .disabled(!pair.isComplete)

            HStack(spacing: IHaven.Space.s3.rawValue) {
                Button(isBuildingHEIC ? LocalizedStringKey("正在生成 .heic…") : LocalizedStringKey("生成并设为原生动态桌面 (.heic)")) {
                    buildAndApplyHEIC()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!pair.isComplete || isBuildingHEIC)

                if pair.isComplete {
                    Button("清除") {
                        pair = AppearanceWallpaperPair()
                        statusText = nil
                        persistAndSync()
                    }
                    .buttonStyle(.bordered)
                }
            }

            if let statusText {
                Text(verbatim: statusText)
                    .font(IHaven.Font.system(.xs))
                    .foregroundStyle(isError ? IHaven.Color.danger : IHaven.Color.success)
            }
        }
        .onAppear { Self.monitor.configure(pair) }
    }

    private func fileRow(title: LocalizedStringKey, path: String, onPick: @escaping () -> Void) -> some View {
        HStack(spacing: IHaven.Space.s3.rawValue) {
            Text(title)
                .font(IHaven.Font.system(.sm))
                .foregroundStyle(IHaven.Color.fg2)
                .frame(width: 72, alignment: .leading)
            Text(path.isEmpty ? String(localized: "未选择") : URL(fileURLWithPath: path).lastPathComponent)
                .font(IHaven.Font.system(.xs))
                .foregroundStyle(path.isEmpty ? IHaven.Color.meta : IHaven.Color.fg)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("选择…", action: onPick)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
    }

    private func pickImage(forLight: Bool) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.jpeg, .png, .heic, .webP]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if forLight {
            pair.lightPath = url.path
        } else {
            pair.darkPath = url.path
        }
        persistAndSync()
    }

    private func persistAndSync() {
        if let data = try? JSONEncoder().encode(pair) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
        Self.monitor.configure(pair)
    }

    private func buildAndApplyHEIC() {
        guard pair.isComplete, !isBuildingHEIC else { return }
        isBuildingHEIC = true
        statusText = nil
        isError = false
        let lightURL = URL(fileURLWithPath: pair.lightPath)
        let darkURL = URL(fileURLWithPath: pair.darkPath)
        Task {
            do {
                let heicURL = try await DynamicHEICBuilder.build(lightURL: lightURL, darkURL: darkURL)
                try SystemWallpaperEngine().setWallpaper(
                    fileURL: heicURL,
                    for: WallpaperTarget.resolveScreen(),
                    mode: WallpaperTarget.fillMode(),
                    fillColor: WallpaperTarget.neutralFillColor()
                )
                statusText = String(localized: "已生成并应用原生动态桌面 (.heic)")
                isError = false
            } catch {
                statusText = error.localizedDescription
                isError = true
            }
            isBuildingHEIC = false
        }
    }
}
