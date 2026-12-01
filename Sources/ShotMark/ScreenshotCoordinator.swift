import AppKit

final class ScreenshotCoordinator {
    private let settings: AppSettings
    private var currentSession: ScreenshotSession?
    private var isCapturing = false
    private var lastExternalApp: NSRunningApplication?
    private var workspaceObserver: NSObjectProtocol?

    init(settings: AppSettings) {
        self.settings = settings

        let ownBundleID = Bundle.main.bundleIdentifier
        let frontmost = NSWorkspace.shared.frontmostApplication
        if frontmost?.bundleIdentifier != ownBundleID {
            lastExternalApp = frontmost
        }

        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier != Bundle.main.bundleIdentifier
            else { return }
            self?.lastExternalApp = app
        }
    }

    deinit {
        if let workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver)
        }
    }

    func trigger(after delay: TimeInterval = 0, reuseLastSelection: Bool = false) {
        guard currentSession == nil, !isCapturing,
              !ScrollingScreenshotController.isCapturing
        else { return }

        guard ScreenCaptureService.hasPermission() else {
            requestPermission()
            return
        }

        let savedSelection = reuseLastSelection ? settings.lastSelection : nil
        startCapture(after: delay, savedSelection: savedSelection)
    }

    private func startCapture(after delay: TimeInterval, savedSelection: SavedCaptureSelection?) {
        guard !isCapturing else { return }
        isCapturing = true

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                if delay > 0 {
                    let nanoseconds = UInt64(min(delay, 30) * 1_000_000_000)
                    try await Task.sleep(nanoseconds: nanoseconds)
                }

                let ownBundleID = Bundle.main.bundleIdentifier
                let frontmost = NSWorkspace.shared.frontmostApplication
                let previousApp = (frontmost?.bundleIdentifier == ownBundleID)
                    ? self.lastExternalApp
                    : frontmost

                try await Task.sleep(nanoseconds: 80_000_000)
                let capture = try await ScreenCaptureService.captureAllDisplays()
                self.isCapturing = false

                let session = ScreenshotSession(
                    capture: capture,
                    settings: self.settings,
                    previousApp: previousApp
                )
                session.onClose = { [weak self] in
                    self?.currentSession = nil
                }
                self.currentSession = session
                session.present()

                if let savedSelection {
                    DispatchQueue.main.async {
                        _ = session.applySavedSelection(
                            displayID: savedSelection.displayID,
                            rect: savedSelection.rect
                        )
                    }
                }
            } catch {
                self.isCapturing = false
                self.showCaptureError(error)
            }
        }
    }

    private func requestPermission() {
        NSApp.activate(ignoringOtherApps: true)
        let granted = ScreenCaptureService.requestPermission()
        if granted {
            startCapture(after: 0, savedSelection: nil)
            return
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self else { return }
            if ScreenCaptureService.hasPermission() {
                self.startCapture(after: 0, savedSelection: nil)
            } else {
                self.showPermissionAlert()
            }
        }
    }

    private func showPermissionAlert() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "需要屏幕录制权限"
        alert.informativeText = "ShotMark 需要“屏幕录制”权限才能读取屏幕画面。请在系统设置中允许 ShotMark，然后重新启动应用或再次截图。"
        alert.addButton(withTitle: "打开系统设置")
        alert.addButton(withTitle: "取消")

        if alert.runModal() == .alertFirstButtonReturn {
            ScreenCaptureService.openScreenRecordingSettings()
        }
    }

    private func showCaptureError(_ error: Error) {
        if let captureError = error as? ScreenCaptureError,
           case .permissionDenied = captureError {
            showPermissionAlert()
            return
        }

        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "截屏失败"
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: "好")
        alert.runModal()
    }
}
