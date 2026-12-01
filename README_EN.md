# ShotMark

**English** | [简体中文](README.md)

ShotMark is a native macOS screenshot, annotation, OCR, and local-translation
tool. It is designed for quick capture and comfortable editing:

- Global hotkey, frozen-screen selection, and adjustable capture region
- Hover-to-detect windows; click to capture a whole window
- Rectangle, ellipse, arrow, pen, highlighter, text, number, ruler, mosaic
  brush, blur brush, and annotation eraser
- Select, move, resize, recolor, and restyle existing annotations
- Hover or select a toolbar control to see a small popup with its purpose and shortcut
- Adjustable text size and text background; filled or outline arrow style
- Live cursor color readout with HEX, RGB, and pixel coordinates
- Pin screenshots above the desktop for reference
- Delayed capture (3/5/10 seconds)
- Capture the previous selection again
- Undo and redo
- Vertical and horizontal scrolling capture, with optional automatic scrolling
- Local OCR using Apple Vision or PP-OCRv6, with line selection and editable text
- Local QR/barcode detection
- OCR translation using Apple system translation or a local Hy-MT3 model
- Pixel ruler
- Copy to clipboard, or save through the macOS save panel every time
- Share beautification: padding, background, rounded corners, and shadow
- Separate settings window for shortcuts, save options, OCR, translation, and
  permissions

All screenshots, annotations, and OCR run locally. Optional translation can use
Apple's system Translation framework or a local Hy-MT3 model. The optional
Hy-MT3 model is about 1.35 GB and is downloaded only when requested.

Project: [github.com/CurryFRice/ShotMark](https://github.com/CurryFRice/ShotMark)

Prebuilt macOS 14+ / Apple Silicon packages are published on
[GitHub Releases](https://github.com/CurryFRice/ShotMark/releases).

- `ShotMark-0.9.3-macOS-arm64.dmg` — recommended; drag ShotMark into Applications.
- `ShotMark-0.9.3-macOS-arm64.zip` — unzip and move `ShotMark.app` into Applications.
- `ShotMark-0.9.3-macOS-arm64.pkg` — macOS installer.
- `SHA256SUMS.txt` — checksums.

The release app is ad-hoc signed and **not notarized by Apple**. On first launch
macOS may warn that the developer cannot be verified. In Finder, right-click the
app and choose Open, or use System Settings → Privacy & Security → Open Anyway.
Screen Recording permission is required for screenshots; Accessibility is only
needed for automatic scrolling.

The package includes the PP-OCRv6 and llama.cpp runtimes but not the 1.35 GB
Hy-MT3 model. When you select Hy-MT3 in Settings → OCR, the app offers to
download it.

## Requirements

- macOS 14 or newer. Apple system translation requires macOS 15 or newer.
  Local Hy-MT3 translation works on macOS 14.
- Xcode 16 or newer (verified with Xcode 26.2 / Swift 6.2).
- Screen Recording permission for screenshots.
- Accessibility permission only for automatic scrolling in scrolling capture.
- About 2 GB of available memory while the optional Hy-MT3 translation model is loaded.
- Optional PP-OCRv6 small OCR model (about 20 MB, bundled with the built app).
- Apple Silicon recommended.

## Build and Run

```bash
git clone https://github.com/CurryFRice/ShotMark.git
cd ShotMark
./scripts/setup-third-party.sh
./scripts/build-app.sh release
open build/ShotMark.app
```

`setup-third-party.sh` uses Homebrew to install `llama.cpp`, `onnxruntime`, and
`dylibbundler`, then downloads/packages the optional OCR and translation
runtimes. These third-party binaries and model weights are intentionally not
committed to Git. The build script checks for them and explains what to run if
they are missing.

To install the built app in `/Applications`:

```bash
./scripts/install-app.sh
```

The installed app registers itself as a login item on first launch. You can
disable that in Settings → General → Startup.

First use:

1. Start ShotMark. A camera icon appears in the menu bar.
2. Press the global shortcut (default `⌘⇧A`) or choose Capture from the menu.
3. Grant Screen Recording permission if macOS asks.
4. Some macOS versions require quitting and reopening the app after granting
   permission.

## Keyboard Shortcuts

| Action | Shortcut |
|---|---|
| Global capture | Default `⌘⇧A`, configurable in Settings |
| Copy and exit | Enter |
| Save | `⌘S` |
| Cancel | Esc (cancels the save panel first when it is open) |
| Undo / Redo | `⌘Z` / `⇧⌘Z` |
| Select/move annotation or resize capture region | V |
| Nudge annotation or region | Arrow keys / Shift + arrow keys |
| Delete selected annotation | Delete / Backspace |
| Copy color under cursor | C |
| Rectangle | R |
| Ellipse | O |
| Arrow | A |
| Pen | P |
| Highlighter | H |
| Text | T |
| Number | N |
| Ruler | L |
| Mosaic brush | M |
| Blur brush | B |
| Eraser | E |

## Usage

### Capture

- Pressing Esc exits the current screenshot. If a save panel is open, Esc
  cancels the save panel first.
- Hovering over a normal window highlights it; click to capture the whole
  window.
- Drag more than a few pixels to switch to free selection.
- Drag the corner handles to resize the capture region, or drag inside the
  region to move it.
- In the select tool, arrow keys nudge the selected annotation or the region.

### Annotations

Toolbar buttons show a small popup after about 0.2 seconds of hover with the tool name, purpose, and shortcut. Drawing tools and style controls also show it briefly after a click, making the current action easy to confirm.

- Pick a drawing tool from the toolbar. While the select tool is active, drag
  inside the region to move the region instead of drawing.
- To edit an annotation, activate the leftmost select/move tool:
  - Click an annotation to select it and show the orange handles.
  - Drag inside it to move it.
  - Drag a handle to resize rectangles, ellipses, arrows, pens,
    highlighters, rulers, mosaic brushes, and blur brushes.
  - Click a color or line width to change the selected annotation.
  - For text, use the font-size button and text-background button.
  - Arrow style is global: Settings → General → Annotation → Arrow style.
  - Double-click text to edit it.
  - Delete/Backspace or the trash button deletes the selected annotation.
  - Arrow keys nudge it; Shift + arrow keys move it 10 px.
  - Click empty space to deselect.
- Mosaic and blur are freehand brushes. Hold and drag to cover content. The
  line-width button controls the brush size.
- The eraser deletes annotations by click or drag. The whole eraser stroke can
  be undone with `⌘Z`; it never modifies the screenshot itself.
- Text and number annotations can be moved, recolored, and deleted. Text has
  adjustable size and background; text and numbers do not expose resize handles.

### Ruler

The ruler tool draws a measurement line and displays horizontal pixel width,
vertical pixel height, and the pixel distance between its endpoints. The ruler
can be selected, moved, resized, recolored, and deleted like other annotations.

### Pin to Screen

Click the pin button in the screenshot toolbar. ShotMark closes the capture UI
and creates a floating, resizable, always-on-top window at the same position.
You can keep multiple pinned screenshots and close them from the menu bar with
“Close all pinned screenshots”. Pinned windows are ShotMark windows and are
excluded from subsequent ShotMark captures.

### Delayed Capture

Choose Delay Capture → 3 / 5 / 10 seconds from the menu bar. The capture starts
after the countdown. This is useful for menus, tooltips, and switching windows.

### Capture Previous Region

Choose “Capture previous region” from the menu bar to reuse the last display and
selection without selecting again. If that display is no longer available,
ShotMark falls back to normal selection.

### Color Picker

While the overlay is visible, the cursor readout shows:

- A color swatch
- `#RRGGBB`
- `RGB R, G, B`
- Pixel X/Y coordinates

Press `C` to copy the current HEX color. Color sampling uses the frozen original
screenshot, not the dim overlay or annotations. Disable the readout in Settings
→ General → Screenshot.

### Scrolling Capture

1. Select the content area, preferably excluding fixed browser chrome.
2. Click the scrolling-capture button in the toolbar.
3. ShotMark hides the capture UI, returns focus to the target app, and shows a
   scrolling HUD plus a region border.
4. Scroll downward or to the right. After about 3 seconds without scrolling,
   ShotMark finishes automatically. You can also click Finish in the HUD.
5. A long-image preview opens; copy or save it from there.

The scrolling direction can be set to auto, down, or right in Settings →
General → Screenshot. Horizontal capture supports rightward scrolling.

Automatic scrolling:

- The HUD has an automatic scrolling button. It sends scroll-wheel events to the
  selected content and follows the current direction.
- It requires Accessibility permission. Grant it in System Settings → Privacy &
  Security → Accessibility, or from Settings → General → Accessibility
  Permission. Restart ShotMark if automatic scrolling still does not work after
  granting permission.
- Some apps do not accept synthesized horizontal scroll events; use manual
  horizontal scrolling in those apps.
- Keep the target content under the selection and avoid covering it with other
  windows while automatic scrolling is active.

Scrolling capture matches overlapping regions between frames. Slow, continuous
scrolling works best. Fixed browser headers are kept from the first frame;
fixed sidebars can affect horizontal matching, so crop them out if necessary.

### OCR and QR Codes

Click the OCR button in the toolbar. ShotMark recognizes:

- Text lines in the selected region
- QR codes and barcodes

The result window shows the screenshot with line boxes:

- Drag to select multiple lines.
- Click a line box to select one line.
- All lines are selected by default; use Clear to reset the selection.
- The text field remains editable.
- Copy selected text copies the current selection/edits.
- Detected QR/barcode payloads are shown and can be copied.
- Translate opens the translation panel.

#### OCR Engines

Choose Settings → OCR → OCR Engine:

- **Apple Vision** (default): uses the built-in macOS OCR engine. Fast, with no
  extra model.
- **PP-OCRv6**: uses the PP-OCRv6 small recognition model for each text line.
  Vision still supplies line detection. It is usually better for dense Chinese,
  small text, and numbers. It is slower and falls back to Vision when
  recognition fails. The model is included with the built app and runs locally.

PP-OCRv6 currently replaces recognition only. Text that Vision cannot detect at
all may still be missed; it primarily improves cases where text is detected but
recognized incorrectly.

#### Translation Engines

Choose Settings → OCR → Translation Engine:

- **macOS System Translation**: uses Apple's Translation framework. No extra
  model; macOS may download a language pack on first use. Requires macOS 15 or
  newer.
- **Hy-MT3 local**: uses the Hy-MT3-1.8B-Q4_K_M translation model. It supports
  common target languages including Simplified/Traditional Chinese, English,
  Japanese, Korean, French, German, Spanish, Russian, Portuguese, Italian, and
  Arabic. The model is about 1.35 GB and is downloaded from ModelScope only when
  requested, then verified by SHA-256. It loads on the first translation, stays
  warm for about five minutes, and unloads when idle to release about 2 GB of
  memory.

OCR is performed locally and does not call a cloud service. Hy-MT3 model
download requires network access; recognition and translation remain local
after the download.

### Save and Copy

- Copy writes the image to the system clipboard and closes the screenshot. It
  can then be pasted into another app.
- Save always opens the macOS save panel so you can choose a filename and
  directory. Cancelling the panel returns to the screenshot with annotations
  intact.
- Share Beautification (Settings → Save) adds a background, padding, rounded
  corners, and a shadow to copied/saved images. Background choices include
  light, dark, blue-purple gradient, and transparent. Transparent backgrounds
  become light backgrounds when saving as JPEG.
- The scrolling-capture preview uses the same share-beautification setting.

Beautification affects exported images only, not the live preview.

## Settings

Choose Settings… from the menu bar:

- **General**: launch at login, hover window detection, magnifier, color/coordinate
  readout, restore previous app, scrolling direction, arrow style, Screen
  Recording and Accessibility permission status.
- **Shortcuts**: record a new global capture shortcut.
- **Save**: PNG/JPEG, JPEG quality, share beautification and background.
- **OCR**: OCR engine (Apple Vision / PP-OCRv6), recognition languages,
  translation engine, and local Hy-MT3 model download/delete.
- **About**: version information.

## Current Limitations

- Text annotations are single-line. Font size and background are adjustable,
  but text and number annotations do not have overall resize handles.
- OCR does not reconstruct complex table structures.
- PP-OCRv6 currently replaces recognition only; line detection remains Vision.
  It is not a full PaddleOCR detection/layout pipeline.
- Apple system translation depends on macOS language packs and requires macOS
  15 or newer.
- Hy-MT3 local translation requires an initial ~1.35 GB model download. The
  first load takes a few seconds, and the loaded model uses about 2 GB of memory
  until it is unloaded after five minutes idle.
- Capture is limited to one display at a time; cross-display selections are not
  supported.
- Scrolling capture supports downward and rightward scrolling; leftward/upward
  scrolling is not supported.
- Automatic scrolling requires Accessibility permission and relies on the
  target app accepting synthesized scroll events. It defaults to downward
  before a direction is detected.
- Scrolling capture can produce inaccurate stitches with dynamic content, fixed
  footers/sidebars, or very fast scrolling.
- Scrolling-capture results do not support re-annotation or pinning.
- Resizing handles are available for rectangles, ellipses, arrows, pens,
  highlighters, rulers, mosaic brushes, and blur brushes.
- Screen recording and GIF export are not supported.
- Screenshot history is not supported.
- Drag-and-drop sending to other apps is not supported.
- The app uses ad-hoc local signing and is not notarized. Reinstalling may
  require granting Accessibility permission again.

Some system-protected content may appear black in screenshots; this is a macOS
limitation.

## Development

The project uses Swift Package Manager and a script that assembles the `.app`.

A complete Windows port specification (feature scope, architecture, PP-OCRv6,
Hy-MT3, packaging, testing, and acceptance criteria) is available at
[docs/WINDOWS_PORT_SPEC.md](docs/WINDOWS_PORT_SPEC.md). It is a development
specification for a Windows port; the repository does not currently contain a
Windows executable.

Project layout:

```text
Sources/ShotMark/
  main.swift                 App entry point
  AppDelegate.swift          Menu bar, global shortcut, settings window
  ScreenshotCoordinator.swift Capture flow and permissions
  ScreenCaptureService.swift ScreenCaptureKit capture and window list
  CaptureModels.swift        Screen/window/coordinate models
  OverlayWindow.swift        Full-screen overlay window
  OverlayView.swift          Selection, hover, magnifier, annotation UI
  EditorToolbarView.swift    Screenshot toolbar and hover tooltips
  ToolbarTooltipView.swift   Floating tool descriptions
  ScreenshotSession.swift    One screenshot session and operations
  Annotation.swift           Annotation model
  AnnotationRenderer.swift   Preview/export annotation rendering
  ExportService.swift        Retina composition and PNG/JPEG encoding
  ExportBeautifier.swift     Share-card background, corners, and shadow
  ScrollStitcher.swift       Vertical/horizontal image stitching
  ScrollingScreenshotController.swift Scrolling HUD, auto-scroll, preview
  AccessibilityPermission.swift Accessibility permission for auto-scroll
  OCRService.swift           Apple Vision OCR and OCR-engine dispatch
  PPOCRService.swift         PP-OCRv6 recognition with Vision line detection
  PPOCREngine.swift          Swift wrapper around the ONNX runtime
  OCRPanelController.swift   OCR results and translation windows
  LocalTranslationService.swift Hy-MT3 download, llama.cpp server, translation
  SettingsView.swift         SwiftUI settings
  ShortcutRecorder.swift     Shortcut recorder
  GlobalHotKeyManager.swift  Carbon global shortcuts
Sources/OCRCore/
  OCRCore.cpp                C++/ONNX Runtime PP-OCRv6 recognition bridge
Resources/
  Helpers/                   Generated llama.cpp runtime (not committed)
  OCR/                       Generated PP-OCRv6 model/runtime (not committed)
LICENSES/                    Full third-party license texts
scripts/
  setup-third-party.sh       Install and package local OCR/translation deps
  package-llama-helper.sh    Package llama.cpp
  package-ocr-runtime.sh     Download PP-OCRv6 and package ONNX Runtime
```

Regenerate the app icon:

```bash
swift scripts/generate-icon.swift
```

Icon sources are `Resources/AppIcon-1024.png` and `Resources/AppIcon.icns`.

The optional translation runtime uses a bundled `llama.cpp`; the OCR runtime
uses ONNX Runtime and the PP-OCRv6 small model. They are generated by:

```bash
brew install llama.cpp onnxruntime dylibbundler
./scripts/package-llama-helper.sh
./scripts/package-ocr-runtime.sh
```

Hy-MT3 model weights are not bundled with the app. Users download them to
`~/Library/Application Support/ShotMark/Models/` from Settings.

## Open Source, Privacy, and Compliance

- Original ShotMark source code is licensed under the MIT License; see `LICENSE`.
- Third-party components and model licenses are listed in
  `THIRD_PARTY_NOTICES.md` and `LICENSES/`.
- Hy-MT3 is Apache-2.0, copyright Tencent Hunyuan.
- PP-OCRv6 weights are Apache-2.0, derived from Baidu/PaddleOCR and distributed
  by RapidAI/RapidOCR.
- The repository does not include model weights, prebuilt runtime binaries,
  user preferences, logs, TCC permission data, environment files, or personal
  access tokens.
- Screenshots, OCR, annotations, and local translation are processed locally.
  Network access is used only for a user-requested model download, a macOS
  system translation language pack, or the developer setup script. See
  `PRIVACY.md`.
- Report security issues privately according to `SECURITY.md`.
- Apple, macOS, Vision, Tencent, Hy-MT3, Baidu, PaddleOCR, and other names belong
  to their respective owners. ShotMark is an independent project and is not
  affiliated with, endorsed by, or sponsored by those companies.
- This document is not legal advice; redistributors should review the applicable
  licenses for their distribution and jurisdiction.
