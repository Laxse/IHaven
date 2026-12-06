import AppKit
import Foundation

/// 动态壁纸引擎的系统事件监听（息屏 / 唤醒 / 切用户 / 屏幕参数变更 / 退出 / 内存压力）
/// 与错误类型定义。从 `DynamicWallpaperEngine.swift` 拆出以守住单文件 ≤ 300 行上限。
extension DynamicWallpaperEngine {
    // MARK: - 系统通知（NSWorkspace 通知走 shared.notificationCenter，NSApplication 走 default）

    func observeSystemNotifications() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        workspaceObservations = [
            wsCenter.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.pauseForSystemEvent() }
            },
            wsCenter.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.resumeFromSystemEvent() }
            },
            wsCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.resumeFromSystemEvent() }
            },
            wsCenter.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.pauseForSystemEvent() }
            },
            wsCenter.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.resumeFromSystemEvent() }
            },
        ]
        let center = NotificationCenter.default
        observations = [
            center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.rebuildForScreenChange() }
            },
            // 退出前必须收掉桌面层窗口，否则 AppKit 终止流程里拆窗口会 over-release（实测闪退）。
            center.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { [weak self] _ in
                MainActor.assumeIsolated { self?.teardown() }
            },
        ]
    }

    private func pauseForSystemEvent() {
        guard isPlaying, !isPaused else { return }
        pausedBySystem = true
        pause()
    }

    private func resumeFromSystemEvent() {
        guard isPlaying, isPaused, pausedBySystem else { return }
        pausedBySystem = false
        resume()
    }

    func rebuildForScreenChange() {
        guard isPlaying else { return }
        let wasPaused = isPaused
        teardown()
        installWindows()
        if !wasPaused {
            startTimer(interval: Self.frameInterval(seconds: playing?.duration ?? 12, count: frames.count))
        }
    }

    // MARK: - 内存压力

    func observeMemoryPressure() {
        memorySource?.cancel()
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in
            let critical = source.data.contains(.critical)
            Task { @MainActor in
                guard let self else { return }
                self.pause()
                self.onMemoryPressure?(critical)
            }
        }
        source.resume()
        memorySource = source
    }

    func stopObservingMemoryPressure() {
        memorySource?.cancel()
        memorySource = nil
    }
}

enum DynamicWallpaperError: LocalizedError {
    case fileMissing
    case noScreen
    case noFrames

    var errorDescription: String? {
        switch self {
        case .fileMissing:
            String(localized: "动态壁纸的帧文件已不存在，可能已被移出导入目录")
        case .noScreen:
            String(localized: "没有可用的屏幕来播放动态壁纸")
        case .noFrames:
            String(localized: "帧目录是空的，无法播放")
        }
    }
}
