import SwiftUI
import AppKit

private struct OCRLanguageOption: Identifiable {
    let code: String
    let name: String
    var id: String { code }
}

private let ocrLanguageOptions = [
    OCRLanguageOption(code: "zh-Hans", name: "简体中文"),
    OCRLanguageOption(code: "zh-Hant", name: "繁体中文"),
    OCRLanguageOption(code: "en-US", name: "English")
]

private enum SettingsPage: String, CaseIterable, Identifiable {
    case general
    case shortcut
    case save
    case ocr
    case about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "通用"
        case .shortcut: return "快捷键"
        case .save: return "保存"
        case .ocr: return "OCR"
        case .about: return "关于"
        }
    }

    var symbol: String {
        switch self {
        case .general: return "slider.horizontal.3"
        case .shortcut: return "keyboard"
        case .save: return "square.and.arrow.down"
        case .ocr: return "text.viewfinder"
        case .about: return "info.circle"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject private var localTranslation = LocalTranslationService.shared
    @State private var hasScreenPermission = ScreenCaptureService.hasPermission()
    @State private var hasAccessibilityPermission = AccessibilityPermission.isTrusted
    @State private var launchAtLoginEnabled = LaunchAtLoginManager.isRegistered
    @State private var launchAtLoginError: String?
    @State private var selectedPage: SettingsPage = .general

    var body: some View {
        HStack(spacing: 0) {
            sidebar

            Divider()

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 600, minHeight: 430)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear(perform: refreshSystemState)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshSystemState()
        }
        .onChange(of: settings.translationEngine) { _, engine in
            if engine == .system {
                localTranslation.unloadServer()
            }
        }
        .alert(
            "无法更改开机自启",
            isPresented: Binding(
                get: { launchAtLoginError != nil },
                set: { if !$0 { launchAtLoginError = nil } }
            )
        ) {
            Button("好", role: .cancel) {
                launchAtLoginError = nil
            }
        } message: {
            Text(launchAtLoginError ?? "")
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: "camera.viewfinder")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.tint)
                Text("ShotMark")
                    .font(.headline)
            }
            .padding(.horizontal, 12)
            .padding(.top, 16)
            .padding(.bottom, 12)

            ForEach(SettingsPage.allCases) { page in
                Button {
                    selectedPage = page
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: page.symbol)
                            .frame(width: 18)
                        Text(page.title)
                        Spacer(minLength: 0)
                    }
                    .font(.system(size: 13, weight: selectedPage == page ? .semibold : .regular))
                    .foregroundStyle(selectedPage == page ? Color.accentColor : Color.primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        selectedPage == page
                            ? Color.accentColor.opacity(0.14)
                            : Color.clear,
                        in: RoundedRectangle(cornerRadius: 7)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 8)
            }

            Spacer()
        }
        .frame(width: 168)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.5))
    }

    @ViewBuilder
    private var content: some View {
        switch selectedPage {
        case .general:
            generalTab
        case .shortcut:
            shortcutTab
        case .save:
            saveTab
        case .ocr:
            ocrTab
        case .about:
            aboutTab
        }
    }

    private var generalTab: some View {
        Form {
            Section("截图") {
                Toggle("悬停时自动识别窗口", isOn: $settings.autoDetectWindows)
                Toggle("显示放大镜", isOn: $settings.showMagnifier)
                Toggle("显示鼠标颜色和坐标", isOn: $settings.showColorPicker)
                Toggle("截图完成后恢复上一个 App", isOn: $settings.restorePreviousApp)

                Picker("滚动截图方向", selection: $settings.scrollDirection) {
                    ForEach(ScrollDirectionPreference.allCases) { direction in
                        Text(direction.displayName).tag(direction)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 260)

                Text("鼠标移动时会显示色块、HEX 和 RGB；按 C 复制当前 HEX。关闭“自动识别窗口”后，只能手动拖拽框选。滚动截图默认自动检测方向，也可以强制向下或向右。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("标注") {
                Picker("箭头样式", selection: $settings.arrowStyle) {
                    ForEach(ArrowStyle.allCases) { style in
                        Text(style.displayName).tag(style)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 220)

                Text("在截图工具栏中可调整文字字号和文字底色；马赛克与模糊使用笔刷绘制，画笔大小跟随线宽。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("启动") {
                Toggle(
                    "登录时自动启动 ShotMark",
                    isOn: Binding(
                        get: { launchAtLoginEnabled },
                        set: { setLaunchAtLogin($0) }
                    )
                )

                if LaunchAtLoginManager.requiresApproval {
                    Text("已注册登录项，但需要到“系统设置 → 通用 → 登录项”中允许 ShotMark。")
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else {
                    Text("开启后会在 Mac 登录时自动启动，菜单栏图标常驻。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("屏幕录制权限") {
                HStack(spacing: 10) {
                    Image(systemName: hasScreenPermission ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(hasScreenPermission ? Color.green : Color.orange)

                    Text(hasScreenPermission ? "已获得屏幕录制权限" : "尚未获得屏幕录制权限")
                    Spacer()
                    Button("检查") {
                        refreshSystemState()
                    }
                    Button("打开系统设置") {
                        ScreenCaptureService.openScreenRecordingSettings()
                    }
                }

                if !hasScreenPermission {
                    Text("授权后如果仍无法截图，请退出并重新打开 ShotMark。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("辅助功能权限") {
                HStack(spacing: 10) {
                    Image(systemName: hasAccessibilityPermission ? "checkmark.circle.fill" : "circle.dashed")
                        .foregroundStyle(hasAccessibilityPermission ? Color.green : Color.secondary)

                    Text(hasAccessibilityPermission ? "已允许自动滚动" : "未授予自动滚动权限")
                    Spacer()
                    Button("检查") {
                        refreshSystemState()
                    }
                    Button("打开系统设置") {
                        AccessibilityPermission.openSettings()
                    }
                }

                Text("仅滚动截图中的自动滚动需要此权限；手动滚动截图不需要。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var shortcutTab: some View {
        Form {
            Section("全局截图快捷键") {
                HStack {
                    Text("截图")
                    Spacer(minLength: 20)
                    ShortcutRecorder(shortcut: settings.shortcut) { newShortcut in
                        settings.shortcut = newShortcut
                    }
                    .frame(width: 190, height: 30)
                    Button("恢复默认") {
                        settings.resetShortcut()
                    }
                }

                Text("点击快捷键框，然后按下新的组合键。至少包含 ⌘、⌥ 或 ⌃ 之一。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var saveTab: some View {
        Form {
            Section("图片") {
                Picker("默认格式", selection: $settings.saveFormat) {
                    ForEach(SaveImageFormat.allCases) { format in
                        Text(format.displayName).tag(format)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 220)

                if settings.saveFormat == .jpeg {
                    HStack {
                        Text("JPEG 质量")
                        Slider(value: $settings.jpegQuality, in: 0.3...1.0)
                        Text("\(Int(settings.jpegQuality * 100))%")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 44, alignment: .trailing)
                    }
                }
            }

            Section("分享美化") {
                Toggle("复制和保存时添加留白、圆角与阴影", isOn: $settings.beautifyExports)

                if settings.beautifyExports {
                    Picker("背景", selection: $settings.beautifyBackground) {
                        ForEach(BeautifyBackground.allCases) { background in
                            Text(background.displayName).tag(background)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 360)
                }

                Text("开启后，导出图片会像分享卡片一样带背景和留白；截图预览本身不变。透明背景导出为 JPEG 时会自动改用浅色背景。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("保存位置") {
                LabeledContent("保存对话框", value: "每次保存时显示")
                Text("点击保存后会打开系统保存面板，可自行选择文件名和目录。取消保存会回到当前截图，不会丢失标注。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var ocrTab: some View {
        Form {
            Section("OCR 引擎") {
                Picker("OCR 引擎", selection: $settings.ocrEngine) {
                    ForEach(OCREngine.allCases) { engine in
                        Text(engine.displayName).tag(engine)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 300)

                Text(settings.ocrEngine.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if settings.ocrEngine == .ppocr {
                    Text("PP-OCRv6 小模型约 20 MB，随应用内置，不需要联网下载。文字行位置仍由 Vision 提供；若 macOS 27 的 Vision 服务暂时不可用，会自动切换 CPU/快速模式重试，识别失败时再回退到 Vision。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Section("识别语言") {
                ForEach(ocrLanguageOptions) { option in
                    Toggle(option.name, isOn: languageBinding(option.code))
                }

                Text("OCR 始终在本机执行，不调用云服务。识别语言会影响 Vision 定位和回退结果。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("翻译引擎") {
                Picker("翻译引擎", selection: $settings.translationEngine) {
                    ForEach(TranslationEngine.allCases) { engine in
                        Text(engine.displayName).tag(engine)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 340)

                if settings.translationEngine == .system {
                    Text("使用 macOS 系统 Translation。首次使用某个语言时，系统可能需要下载语言包；需要 macOS 15 或更高版本。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("使用 Hy-MT3-1.8B 专用翻译模型在本机推理，不依赖系统语言包。模型在第一次翻译时加载，闲置 5 分钟后自动卸载。")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    localModelStatus
                }
            }

            Section("说明") {
                Text("OCR 会识别当前选区中的所有文字，并忽略已经绘制的标注。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private var localModelStatus: some View {
        switch localTranslation.modelState {
        case .notInstalled:
            HStack(spacing: 10) {
                Image(systemName: "arrow.down.circle")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Hy-MT3-1.8B-Q4_K_M")
                        .font(.caption.weight(.semibold))
                    Text("约 1.35 GB · Apache 2.0")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("下载模型") {
                    localTranslation.downloadModel()
                }
            }

            Text("模型会下载到 Application Support/ShotMark/Models，并校验 SHA-256。下载完成后可完全离线运行。")
                .font(.caption2)
                .foregroundStyle(.secondary)

        case .downloading(let progress):
            VStack(alignment: .leading, spacing: 5) {
                ProgressView(value: progress)
                HStack {
                    Text("正在下载模型 \(Int(progress * 100))%")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("取消") {
                        localTranslation.cancelDownload()
                    }
                    .controlSize(.small)
                }
            }

        case .verifying:
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("正在校验模型文件…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

        case .installed:
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text("本地模型已安装")
                        .font(.caption.weight(.semibold))
                    Text(localTranslation.isServerReady ? "模型已加载，可开始翻译" : "首次翻译时加载")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if localTranslation.isServerReady {
                    Button("立即卸载") {
                        localTranslation.unloadServer()
                    }
                    .controlSize(.small)
                }
                Button("删除模型") {
                    localTranslation.deleteModel()
                }
                .controlSize(.small)
            }

            Text("删除模型不会影响系统翻译；需要时会重新下载。")
                .font(.caption2)
                .foregroundStyle(.secondary)

        case .failed(let message):
            VStack(alignment: .leading, spacing: 5) {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.orange)
                HStack {
                    Button("重试下载") {
                        localTranslation.downloadModel()
                    }
                    .controlSize(.small)
                    Spacer()
                }
            }
        }
    }

    private var aboutTab: some View {
        VStack(spacing: 14) {
            Image(systemName: "camera.viewfinder")
                .font(.system(size: 52, weight: .light))
                .foregroundStyle(.tint)

            Text("ShotMark")
                .font(.title2.weight(.semibold))

            Text("版本 \(appVersion)")
                .font(.caption)
                .foregroundStyle(.secondary)

            Text("macOS 原生截图、标注与本地 OCR 工具")
                .font(.callout)

            Text("所有截图和识别结果只在本机处理，不会上传网络。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Spacer()
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
    }

    private func refreshSystemState() {
        hasScreenPermission = ScreenCaptureService.hasPermission()
        hasAccessibilityPermission = AccessibilityPermission.isTrusted
        launchAtLoginEnabled = LaunchAtLoginManager.isRegistered
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LaunchAtLoginManager.setEnabled(enabled)
            launchAtLoginEnabled = LaunchAtLoginManager.isRegistered
            if enabled && LaunchAtLoginManager.requiresApproval {
                launchAtLoginEnabled = true
            }
        } catch {
            launchAtLoginEnabled = LaunchAtLoginManager.isRegistered
            launchAtLoginError = error.localizedDescription
        }
    }

    private func languageBinding(_ code: String) -> Binding<Bool> {
        Binding(
            get: {
                settings.ocrLanguages.contains(code)
            },
            set: { enabled in
                var languages = settings.ocrLanguages
                if enabled {
                    if !languages.contains(code) {
                        languages.append(code)
                    }
                } else {
                    guard languages.count > 1 else { return }
                    languages.removeAll { $0 == code }
                }
                settings.ocrLanguages = languages
            }
        )
    }
}

final class SettingsWindowController: NSWindowController {
    init(settings: AppSettings) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "ShotMark 设置"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 600, height: 430)
        window.center()
        window.setFrameAutosaveName("ShotMarkSettingsWindow")

        super.init(window: window)

        window.contentViewController = NSHostingController(
            rootView: SettingsView(settings: settings)
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show() {
        guard let window else { return }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}
