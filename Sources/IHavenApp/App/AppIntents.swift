import AppIntents

/// App Intents 的动作注册表（App 层）。
///
/// 快捷指令 / Siri 触发的 Intent 只做「无 UI」的壁纸动作，真正的 ViewModel 依赖由
/// `GlobalHotkeys.install(viewModel:library:)` 在装配完成后注入。「换一张」因此与全局热键
/// 共用同一份逻辑，不存在第二套优先级实现（见 `BrowseViewModel.randomShuffleCandidate`）。
///
/// [!] 闭包本身非 Sendable（捕获 @Observable ViewModel），所以**不能**从 Intent 的
/// 非隔离上下文直接读取。这里用 `@MainActor` 静态方法包一层：执行全部留在 MainActor 内，
/// 跨 actor 的只是一个返回 String? 的值（Sendable）。
enum AppIntentActionError: LocalizedError {
    case notReady
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .notReady:
            return String(localized: "IHaven 尚未完成启动初始化，请稍后重试")
        case .failed(let message):
            return message
        }
    }
}

@MainActor
enum AppActions {
    enum Outcome: Sendable {
        case succeeded
        case failed(String)
        case notInstalled
    }

    private static var shuffleAction: (() async -> String?)?
    private static var randomFavoriteAction: (() async -> String?)?
    private static var switchAlbumAction: ((String) async -> String?)?

    static func install(shuffle: @escaping () async -> String?,
                        randomFavorite: @escaping () async -> String?,
                        switchAlbum: @escaping (String) async -> String?) {
        shuffleAction = shuffle
        randomFavoriteAction = randomFavorite
        switchAlbumAction = switchAlbum
    }

    /// 冷启动通过快捷指令拉起时，给 `bootstrap()` 最多 2 秒完成装配。
    private static func waitUntilInstalled(timeoutSeconds: Double = 2.0) async -> Bool {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while shuffleAction == nil && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
        return shuffleAction != nil
    }

    static func runShuffle() async -> Outcome {
        guard await waitUntilInstalled(), let action = shuffleAction else { return .notInstalled }
        if let err = await action() { return .failed(err) }
        return .succeeded
    }

    static func runRandomFavorite() async -> Outcome {
        guard await waitUntilInstalled(), let action = randomFavoriteAction else { return .notInstalled }
        if let err = await action() { return .failed(err) }
        return .succeeded
    }

    static func runSwitchAlbum(named albumName: String) async -> Outcome {
        guard await waitUntilInstalled(), let action = switchAlbumAction else { return .notInstalled }
        if let err = await action(albumName) { return .failed(err) }
        return .succeeded
    }
}

/// 「换一张壁纸」：Siri / 快捷指令入口。
struct ShuffleWallpaperIntent: AppIntent {
    static let title: LocalizedStringResource = "换一张壁纸"
    static let description = IntentDescription("按结果集、收藏、本地导入的优先级随机切换一张壁纸")

    func perform() async throws -> some IntentResult {
        switch await AppActions.runShuffle() {
        case .succeeded: return .result()
        case .failed(let message): throw AppIntentActionError.failed(message)
        case .notInstalled: throw AppIntentActionError.notReady
        }
    }
}

/// 「从收藏随机换一张壁纸」：只从已收藏项里挑，不混入结果集 / 本地导入。
struct RandomFavoriteIntent: AppIntent {
    static let title: LocalizedStringResource = "从收藏随机换一张壁纸"
    static let description = IntentDescription("从已收藏的壁纸中随机选一张设为桌面壁纸")

    func perform() async throws -> some IntentResult {
        switch await AppActions.runRandomFavorite() {
        case .succeeded: return .result()
        case .failed(let message): throw AppIntentActionError.failed(message)
        case .notInstalled: throw AppIntentActionError.notReady
        }
    }
}

/// 「按相册切换壁纸」：配合 macOS 专注模式（Focus）自动化，实现不同工作/休息场景自动切壁纸。
struct SwitchAlbumWallpaperIntent: AppIntent {
    static let title: LocalizedStringResource = "按相册切换壁纸"
    static let description = IntentDescription("从指定名称的相册中随机选一张壁纸设为桌面，适合专注模式自动化联动")

    @Parameter(title: "相册名称")
    var albumName: String

    func perform() async throws -> some IntentResult {
        switch await AppActions.runSwitchAlbum(named: albumName) {
        case .succeeded: return .result()
        case .failed(let message): throw AppIntentActionError.failed(message)
        case .notInstalled: throw AppIntentActionError.notReady
        }
    }
}

/// 系统快捷指令短语注册。中文短语直接写在源码中作为本地化 key，主进程统一补三语。
struct IHavenShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ShuffleWallpaperIntent(),
            phrases: ["用 \(.applicationName) 换一张壁纸", "\(.applicationName) 换一张"],
            shortTitle: "换一张壁纸",
            systemImageName: "photo"
        )
        AppShortcut(
            intent: RandomFavoriteIntent(),
            phrases: ["\(.applicationName) 随机收藏", "用 \(.applicationName) 从收藏换一张"],
            shortTitle: "随机收藏",
            systemImageName: "star"
        )
        AppShortcut(
            intent: SwitchAlbumWallpaperIntent(),
            phrases: ["用 \(.applicationName) 切换相册壁纸"],
            shortTitle: "按相册切换壁纸",
            systemImageName: "rectangle.stack"
        )
    }
}
