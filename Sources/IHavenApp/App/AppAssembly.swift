import Foundation

/// 依赖装配（从 `IHavenApp.bootstrap()` 整体迁出）。
///
/// **为什么迁出**：`IHavenApp.swift` 有 120 行硬上限（convention-gate），而 AI 图生视频（#70）
/// 又要往里加几条接线，入口放不下。装配逻辑本身属于 App 层（选具体实现、注入协议），
/// 搬到这个专用文件后 `IHavenApp` 只剩「调用装配 + 赋值」，更贴合「入口只装配」。
///
/// 逻辑与迁出前逐行一致，仅在 `LocalLibraryViewModel` 处新增 AI 三依赖（协议 + 共享 Key 单例）。
@MainActor
enum AppAssembly {
    struct Output {
        let browseViewModel: BrowseViewModel
        let library: LocalLibraryViewModel
        let savedSearchStore: SavedSearchStore
        let downloadQueue: DownloadQueue
        let spanWriter: SpanWallpaperWriter
    }

    static func assemble(keyStore: FileKeyProvider,
                         dynamicEngine: DynamicWallpaperEngine,
                         clipboard: ClipboardWriting) async -> Output {
        MockWallhaven.configureIfNeeded()   // 开发期 IHAVEN_MOCK=1 时接管请求，无需 VPN
        // 限流退避的广播点：客户端写、视图模型读。同一份实例注入两端。
        let throttle = ThrottleSignal()
        let client = WallhavenClient(keyProvider: keyStore, throttle: throttle)
        let database: WallpaperDatabase = (try? GRDBWallpaperDatabase()) ?? InMemoryWallpaperDatabase()
        let engine = SystemWallpaperEngine()
        let downloader = ImageFileDownloader()
        // 轮换日程（PRD F13）：规则存 database，铺壁纸走 engine。启动即开；无启用规则时
        // reschedule() 直接返回，不占资源。
        WallpaperScheduler.shared.configure(database: database, engine: engine)
        WallpaperScheduler.shared.start()
        let savePanel = SystemSavePanel()
        // F8：导入管线。`AVMediaProbe` 一个类型同时实现探测与缩略图产出。
        let probe = AVMediaProbe()
        let libraryViewModel = LocalLibraryViewModel(
            importer: LocalImportService(probe: probe, thumbnails: probe, store: database),
            panel: SystemFileImportPanel(),
            database: database,
            engine: engine,
            dynamicEngine: dynamicEngine,
            renderer: AnimationRenderer(),
            // AI 图生视频（#70 多厂商直连）：Feature 只见 Core 协议，具体实现在此装配。
            // `VendorVideoClient` 内部按当前选中厂商挑策略、按选中模型挑模型名；Key 由
            // `AIKeyStore.shared` 单例按厂商解析 —— 与设置面板（写）同一实例，存完即刻生效。
            // 未配 Key 时生成入口自会提示去设置，不影响其它功能。
            aiVideo: VendorVideoClient(keyResolver: AIKeyStore.shared),
            videoFrames: AVFoundationFrameExtractor(),
            aiKeys: AIKeyStore.shared
        )
        let browseViewModel = BrowseViewModel(
            client: client,
            keyProvider: keyStore,
            database: database,
            wallpaperEngine: engine,
            downloader: downloader,
            savePanel: savePanel,
            clipboard: clipboard,
            throttle: throttle
        )
        // 新功能的服务：保存的搜索（JSON 落盘）、下载队列（串行）、跨屏拼接写入器。
        // 都在装配点构造一次，再往下注入，符合「入口只装配」与 ADR-004 单一实例。
        let savedSearchStore = SavedSearchStore()
        let downloadQueue = DownloadQueue(downloader: downloader)
        let spanWriter = SpanWallpaperWriter()
        // 共享同一数据库实例给备份服务，恢复后同步刷新内存态与轮换定时器。
        BackupService.shared.configure(database: database) {
            browseViewModel.syncFavoritesFromDatabase()
            browseViewModel.syncAppliedFromDatabase()
            browseViewModel.loadAlbums()
            libraryViewModel.load()
            WallpaperScheduler.shared.reschedule()
        }
        // 启动即载入本地导入与已设置白名单，避免存储清理 / 全局热键拿到空集。
        libraryViewModel.load()
        browseViewModel.syncAppliedFromDatabase()
        // 启动即恢复自适应外观监听与同步目录监听（不再等到打开对应页面才生效）。
        AppearanceWallpaperMonitor.shared.startFromDefaults()
        startWatchFolderIfEnabled(library: libraryViewModel)
        return Output(browseViewModel: browseViewModel, library: libraryViewModel,
                      savedSearchStore: savedSearchStore, downloadQueue: downloadQueue,
                      spanWriter: spanWriter)
    }

    private static func startWatchFolderIfEnabled(library: LocalLibraryViewModel) {
        guard let data = UserDefaults.standard.data(forKey: WatchFolderService.storageKey),
              let config = try? JSONDecoder().decode(WatchFolderConfig.self, from: data),
              config.isEnabled, !config.folderPath.isEmpty else { return }
        let folder = URL(fileURLWithPath: config.folderPath)
        try? WatchFolderService.shared.startWatching(folder: folder) { snapshot in
            Task { @MainActor in
                let existingNames = Set(library.images.map(\.fileName))
                let newFiles = snapshot.imageFiles.filter { !existingNames.contains($0.lastPathComponent) }
                if !newFiles.isEmpty { library.importURLs(newFiles) }
            }
        }
    }
}
