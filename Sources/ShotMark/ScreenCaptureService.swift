import AppKit
import ScreenCaptureKit

enum ScreenCaptureError: LocalizedError {
    case permissionDenied
    case noDisplays
    case captureFailed(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "需要屏幕录制权限才能截图。"
        case .noDisplays:
            return "没有找到可截取的显示器。"
        case .captureFailed(let message):
            return "截屏失败：\(message)"
        }
    }
}

enum ScreenCaptureService {
    static func hasPermission() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    @discardableResult
    static func requestPermission() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    static func openScreenRecordingSettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
        NSWorkspace.shared.open(url)
    }

    static func captureAllDisplays() async throws -> CaptureResult {
        guard CGPreflightScreenCaptureAccess() else {
            throw ScreenCaptureError.permissionDenied
        }

        let content: SCShareableContent
        do {
            content = try await SCShareableContent.current
        } catch {
            throw ScreenCaptureError.captureFailed(error.localizedDescription)
        }

        let ownPID = getpid()
        let ownApplication = content.applications.first { $0.processID == ownPID }
        let primaryScreen = NSScreen.screens.first { screen in
            screenID(for: screen) == CGMainDisplayID()
        } ?? NSScreen.screens.first
        let primaryHeight = primaryScreen?.frame.maxY ?? 0

        var snapshots: [DisplaySnapshot] = []
        var lastError: Error?

        for screen in NSScreen.screens {
            guard let screenID = screenID(for: screen),
                  let display = content.displays.first(where: { $0.displayID == screenID })
            else {
                continue
            }

            let filter: SCContentFilter
            if let ownApplication {
                filter = SCContentFilter(
                    display: display,
                    excludingApplications: [ownApplication],
                    exceptingWindows: []
                )
            } else {
                filter = SCContentFilter(display: display, excludingWindows: [])
            }

            let configuration = SCStreamConfiguration()
            configuration.width = display.width
            configuration.height = display.height
            configuration.showsCursor = false
            configuration.captureResolution = .best

            do {
                let image = try await SCScreenshotManager.captureImage(
                    contentFilter: filter,
                    configuration: configuration
                )
                let cgFrame = CGRect(
                    x: screen.frame.minX,
                    y: primaryHeight - screen.frame.maxY,
                    width: screen.frame.width,
                    height: screen.frame.height
                )
                snapshots.append(
                    DisplaySnapshot(
                        displayID: screenID,
                        screenFrame: screen.frame,
                        cgFrame: cgFrame,
                        image: image
                    )
                )
            } catch {
                lastError = error
            }
        }

        guard !snapshots.isEmpty else {
            if let lastError {
                throw ScreenCaptureError.captureFailed(lastError.localizedDescription)
            }
            throw ScreenCaptureError.noDisplays
        }

        return CaptureResult(
            displays: snapshots,
            windows: currentWindows(),
            primaryHeight: primaryHeight
        )
    }

    static func currentWindows() -> [WindowSnapshot] {
        let ownPID = getpid()
        guard let rawInfo = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return []
        }

        return rawInfo.compactMap { entry -> WindowSnapshot? in
            guard let layer = (entry[kCGWindowLayer as String] as? NSNumber)?.intValue,
                  layer == 0,
                  let ownerPID = (entry[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  ownerPID != ownPID,
                  let windowNumber = (entry[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                  let boundsValue = entry[kCGWindowBounds as String]
            else {
                return nil
            }

            let alpha = (entry[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1
            guard alpha > 0.05 else { return nil }

            let boundsDictionary = boundsValue as! CFDictionary
            guard let bounds = CGRect(dictionaryRepresentation: boundsDictionary),
                  bounds.width >= 24,
                  bounds.height >= 16
            else {
                return nil
            }

            let ownerName = entry[kCGWindowOwnerName as String] as? String ?? ""
            return WindowSnapshot(
                windowID: windowNumber,
                ownerPID: pid_t(ownerPID),
                ownerName: ownerName,
                bounds: bounds
            )
        }
    }

    private static func screenID(for screen: NSScreen) -> CGDirectDisplayID? {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }
        return CGDirectDisplayID(number.uint32Value)
    }
}
