import AppKit
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = AppSettings.shared
    private var statusItem: NSStatusItem!
    private var hotKeyManager: GlobalHotKeyManager!
    private var coordinator: ScreenshotCoordinator!
    private var settingsWindowController: SettingsWindowController?
    private var cancellables = Set<AnyCancellable>()
    private var isRecordingShortcut = false
    private let launchAtLoginConfiguredKey = "ShotMark.hasConfiguredLaunchAtLogin"

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        NSLog("ShotMark: application did finish launching")

        coordinator = ScreenshotCoordinator(settings: settings)
        setupMainMenu()
        setupStatusItem()

        hotKeyManager = GlobalHotKeyManager { [weak self] in
            self?.takeScreenshot()
        }
        registerShortcut(settings.shortcut, announceError: false)

        configureLaunchAtLoginOnFirstRun()

        settings.$shortcut
            .dropFirst()
            .sink { [weak self] shortcut in
                guard let self, !self.isRecordingShortcut else { return }
                self.registerShortcut(shortcut, announceError: true)
            }
            .store(in: &cancellables)

        NotificationCenter.default.addObserver(
            forName: .shortcutRecordingDidBegin,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.isRecordingShortcut = true
            self?.hotKeyManager.unregister()
        }

        NotificationCenter.default.addObserver(
            forName: .shortcutRecordingDidEnd,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.isRecordingShortcut = false
            self.registerShortcut(self.settings.shortcut, announceError: true)
        }

        // Initialize Vision's text-recognition model off the UI thread so the
        // first OCR does not pay the model-compile cost (and does not fail
        // during the macOS 27 Vision service's first-use initialization).
        OCRService.prewarm()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        LocalTranslationService.shared.shutdown()
    }

    private func configureLaunchAtLoginOnFirstRun() {
        let appPath = Bundle.main.bundleURL.standardizedFileURL.path
        guard appPath.hasPrefix("/Applications/") else {
            NSLog("ShotMark: skip launch-at-login auto setup outside /Applications (\(appPath))")
            return
        }

        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: launchAtLoginConfiguredKey) else {
            NSLog("ShotMark: launch-at-login already configured, status=\(LaunchAtLoginManager.statusDescription)")
            return
        }

        do {
            try LaunchAtLoginManager.setEnabled(true)
            NSLog("ShotMark: launch-at-login enabled, status=\(LaunchAtLoginManager.statusDescription)")
        } catch {
            NSLog("ShotMark: launch-at-login setup failed: \(error.localizedDescription)")
        }
        defaults.set(true, forKey: launchAtLoginConfiguredKey)
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "ShotMark")
            image?.isTemplate = true
            button.image = image
            button.toolTip = "ShotMark 截图"
        }

        let menu = NSMenu()

        let captureItem = NSMenuItem(title: "截图", action: #selector(takeScreenshotFromMenu), keyEquivalent: "")
        captureItem.target = self
        menu.addItem(captureItem)

        let lastSelectionItem = NSMenuItem(
            title: "按上次选区截图",
            action: #selector(takeScreenshotUsingLastSelection),
            keyEquivalent: ""
        )
        lastSelectionItem.target = self
        menu.addItem(lastSelectionItem)

        let delayMenu = NSMenu()
        for seconds in [3, 5, 10] {
            let item = NSMenuItem(
                title: "\(seconds) 秒",
                action: #selector(takeDelayedScreenshot(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = NSNumber(value: seconds)
            delayMenu.addItem(item)
        }
        let delayItem = NSMenuItem(title: "延迟截图", action: nil, keyEquivalent: "")
        delayItem.submenu = delayMenu
        menu.addItem(delayItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "设置…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let closePinsItem = NSMenuItem(
            title: "关闭所有贴图",
            action: #selector(closeAllPinnedScreenshots),
            keyEquivalent: ""
        )
        closePinsItem.target = self
        menu.addItem(closePinsItem)

        let permissionItem = NSMenuItem(title: "屏幕录制权限…", action: #selector(openScreenRecordingSettings), keyEquivalent: "")
        permissionItem.target = self
        menu.addItem(permissionItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 ShotMark", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quitItem.target = NSApp
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)

        let appMenu = NSMenu()
        let aboutItem = NSMenuItem(
            title: "关于 ShotMark",
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: ""
        )
        aboutItem.target = NSApp
        appMenu.addItem(aboutItem)
        appMenu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "设置…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 ShotMark", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quitItem.target = NSApp
        appMenu.addItem(quitItem)

        appMenuItem.submenu = appMenu
        NSApp.mainMenu = mainMenu
    }

    private func registerShortcut(_ shortcut: Shortcut, announceError: Bool) {
        let status = hotKeyManager.register(shortcut)
        NSLog("ShotMark: registered global shortcut \(shortcut.displayString), status=\(status)")
        guard status != noErr, announceError else { return }

        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "快捷键设置失败"
        alert.informativeText = "这个组合键可能已经被系统或其他应用占用，请换一个组合键。\n错误码：\(status)"
        alert.addButton(withTitle: "好")
        alert.runModal()
    }

    @objc private func takeScreenshot() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            self?.coordinator.trigger()
        }
    }

    @objc private func takeScreenshotFromMenu() {
        takeScreenshot()
    }

    @objc private func takeScreenshotUsingLastSelection() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            self?.coordinator.trigger(reuseLastSelection: true)
        }
    }

    @objc private func takeDelayedScreenshot(_ sender: NSMenuItem) {
        let seconds = (sender.representedObject as? NSNumber)?.doubleValue ?? 3
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            self?.coordinator.trigger(after: seconds)
        }
    }

    @objc private func closeAllPinnedScreenshots() {
        PinnedScreenshotManager.shared.closeAll()
    }

    @objc private func openSettings() {
        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController(settings: settings)
        }
        settingsWindowController?.show()
    }

    @objc private func openScreenRecordingSettings() {
        ScreenCaptureService.openScreenRecordingSettings()
    }
}
