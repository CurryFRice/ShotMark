import Foundation
import Combine
import Carbon
import CoreGraphics

enum OCREngine: String, CaseIterable, Identifiable {
    case vision
    case ppocr

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .vision: return "Apple Vision"
        case .ppocr: return "PP-OCRv6"
        }
    }

    var detail: String {
        switch self {
        case .vision:
            return "使用 macOS 内置 Vision，速度快、无额外模型。"
        case .ppocr:
            return "使用 PP-OCRv6 小模型识别文字，Vision 负责文字行定位；对中文小字、数字和密集文本更稳，速度略慢。"
        }
    }
}

enum TranslationEngine: String, CaseIterable, Identifiable {
    case system
    case hyMT3

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return "macOS 系统翻译"
        case .hyMT3: return "Hy-MT3 本地"
        }
    }

    var shortName: String {
        switch self {
        case .system: return "系统翻译"
        case .hyMT3: return "Hy-MT3 本地"
        }
    }
}

enum ScrollDirectionPreference: String, CaseIterable, Identifiable {
    case auto
    case vertical
    case horizontal

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return "自动检测"
        case .vertical: return "向下"
        case .horizontal: return "向右"
        }
    }

    var fixedAxis: ScrollAxis? {
        switch self {
        case .auto: return nil
        case .vertical: return .vertical
        case .horizontal: return .horizontal
        }
    }
}

enum SaveImageFormat: String, CaseIterable, Identifiable {
    case png
    case jpeg

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .png: return "PNG"
        case .jpeg: return "JPEG"
        }
    }

    var fileExtension: String {
        switch self {
        case .png: return "png"
        case .jpeg: return "jpg"
        }
    }
}

struct SavedCaptureSelection: Codable {
    let displayID: UInt32
    let x: Double
    let y: Double
    let width: Double
    let height: Double

    init(displayID: CGDirectDisplayID, rect: CGRect) {
        self.displayID = UInt32(displayID)
        self.x = Double(rect.origin.x)
        self.y = Double(rect.origin.y)
        self.width = Double(rect.width)
        self.height = Double(rect.height)
    }

    var rect: CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }
}

final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private enum Key {
        static let shortcutKeyCode = "shortcutKeyCode"
        static let shortcutModifiers = "shortcutModifiers"
        static let autoDetectWindows = "autoDetectWindows"
        static let showMagnifier = "showMagnifier"
        static let showColorPicker = "showColorPicker"
        static let restorePreviousApp = "restorePreviousApp"
        static let saveFormat = "saveFormat"
        static let jpegQuality = "jpegQuality"
        static let ocrLanguages = "ocrLanguages"
        static let lastSelection = "lastSelection"
        static let arrowStyle = "arrowStyle"
        static let beautifyExports = "beautifyExports"
        static let beautifyBackground = "beautifyBackground"
        static let scrollDirection = "scrollDirection"
        static let translationEngine = "translationEngine"
        static let ocrEngine = "ocrEngine"
    }

    private let defaults: UserDefaults

    @Published var shortcut: Shortcut {
        didSet {
            defaults.set(Int(shortcut.keyCode), forKey: Key.shortcutKeyCode)
            defaults.set(Int(shortcut.carbonModifiers), forKey: Key.shortcutModifiers)
        }
    }

    @Published var autoDetectWindows: Bool {
        didSet { defaults.set(autoDetectWindows, forKey: Key.autoDetectWindows) }
    }

    @Published var showMagnifier: Bool {
        didSet { defaults.set(showMagnifier, forKey: Key.showMagnifier) }
    }

    @Published var showColorPicker: Bool {
        didSet { defaults.set(showColorPicker, forKey: Key.showColorPicker) }
    }

    @Published var restorePreviousApp: Bool {
        didSet { defaults.set(restorePreviousApp, forKey: Key.restorePreviousApp) }
    }

    @Published var saveFormat: SaveImageFormat {
        didSet { defaults.set(saveFormat.rawValue, forKey: Key.saveFormat) }
    }

    @Published var jpegQuality: Double {
        didSet { defaults.set(jpegQuality, forKey: Key.jpegQuality) }
    }

    @Published var ocrLanguages: [String] {
        didSet { defaults.set(ocrLanguages, forKey: Key.ocrLanguages) }
    }

    @Published var ocrEngine: OCREngine {
        didSet { defaults.set(ocrEngine.rawValue, forKey: Key.ocrEngine) }
    }

    @Published var arrowStyle: ArrowStyle {
        didSet { defaults.set(arrowStyle.rawValue, forKey: Key.arrowStyle) }
    }

    @Published var beautifyExports: Bool {
        didSet { defaults.set(beautifyExports, forKey: Key.beautifyExports) }
    }

    @Published var beautifyBackground: BeautifyBackground {
        didSet { defaults.set(beautifyBackground.rawValue, forKey: Key.beautifyBackground) }
    }

    @Published var scrollDirection: ScrollDirectionPreference {
        didSet { defaults.set(scrollDirection.rawValue, forKey: Key.scrollDirection) }
    }

    @Published var translationEngine: TranslationEngine {
        didSet { defaults.set(translationEngine.rawValue, forKey: Key.translationEngine) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        if defaults.object(forKey: Key.shortcutKeyCode) != nil,
           defaults.object(forKey: Key.shortcutModifiers) != nil {
            let code = UInt32(defaults.integer(forKey: Key.shortcutKeyCode))
            let mods = UInt32(defaults.integer(forKey: Key.shortcutModifiers))
            let stored = Shortcut(keyCode: code, carbonModifiers: mods)
            self.shortcut = stored.isValid ? stored : .defaultShortcut
        } else {
            self.shortcut = .defaultShortcut
        }

        if defaults.object(forKey: Key.autoDetectWindows) == nil {
            self.autoDetectWindows = true
        } else {
            self.autoDetectWindows = defaults.bool(forKey: Key.autoDetectWindows)
        }

        if defaults.object(forKey: Key.showMagnifier) == nil {
            self.showMagnifier = true
        } else {
            self.showMagnifier = defaults.bool(forKey: Key.showMagnifier)
        }

        if defaults.object(forKey: Key.restorePreviousApp) == nil {
            self.restorePreviousApp = true
        } else {
            self.restorePreviousApp = defaults.bool(forKey: Key.restorePreviousApp)
        }

        if defaults.object(forKey: Key.showColorPicker) == nil {
            self.showColorPicker = true
        } else {
            self.showColorPicker = defaults.bool(forKey: Key.showColorPicker)
        }

        self.saveFormat = SaveImageFormat(rawValue: defaults.string(forKey: Key.saveFormat) ?? "") ?? .png

        if defaults.object(forKey: Key.jpegQuality) == nil {
            self.jpegQuality = 0.9
        } else {
            self.jpegQuality = min(max(defaults.double(forKey: Key.jpegQuality), 0.3), 1.0)
        }

        let storedLanguages = defaults.stringArray(forKey: Key.ocrLanguages)
        let defaultLanguages = ["zh-Hans", "en-US"]
        let languages = (storedLanguages?.isEmpty == false) ? storedLanguages! : defaultLanguages
        self.ocrLanguages = languages
        self.ocrEngine = OCREngine(rawValue: defaults.string(forKey: Key.ocrEngine) ?? "") ?? .vision

        self.arrowStyle = ArrowStyle(rawValue: defaults.string(forKey: Key.arrowStyle) ?? "") ?? .open
        self.beautifyExports = defaults.bool(forKey: Key.beautifyExports)
        self.beautifyBackground = BeautifyBackground(
            rawValue: defaults.string(forKey: Key.beautifyBackground) ?? ""
        ) ?? .light
        self.scrollDirection = ScrollDirectionPreference(
            rawValue: defaults.string(forKey: Key.scrollDirection) ?? ""
        ) ?? .auto
        self.translationEngine = TranslationEngine(
            rawValue: defaults.string(forKey: Key.translationEngine) ?? ""
        ) ?? .system
    }

    func resetShortcut() {
        shortcut = .defaultShortcut
    }

    var lastSelection: SavedCaptureSelection? {
        guard let data = defaults.data(forKey: Key.lastSelection) else { return nil }
        return try? JSONDecoder().decode(SavedCaptureSelection.self, from: data)
    }

    func saveLastSelection(displayID: CGDirectDisplayID, rect: CGRect) {
        let saved = SavedCaptureSelection(displayID: displayID, rect: rect)
        guard let data = try? JSONEncoder().encode(saved) else { return }
        defaults.set(data, forKey: Key.lastSelection)
    }

    func clearLastSelection() {
        defaults.removeObject(forKey: Key.lastSelection)
    }
}
