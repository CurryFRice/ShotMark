# ShotMark

**简体中文** | [English](README_EN.md)

ShotMark 是一个 macOS 原生截图工具，交互参考微信截图：

- 全局快捷键呼出，冻结屏幕后框选
- 悬停自动识别窗口，单击选中整个窗口
- 调整选区大小和位置
- 矩形、椭圆、箭头、画笔、荧光笔、文字、序号、标尺、马赛克笔刷、模糊笔刷、橡皮擦
- 标注对象可选择、拖动、调整大小、修改颜色和线宽
- 工具栏悬停或选中工具时显示小弹窗，说明工具用途和快捷键
- 双击编辑文字标注，Delete 删除选中标注
- 文字字号可调，支持文字底色；箭头可切换实心/线框样式
- 马赛克和模糊使用自由笔刷，沿笔迹遮挡敏感信息
- 橡皮擦按点击或拖动删除已有标注，可撤销
- 实时显示鼠标位置的色块、HEX、RGB 和像素坐标，按 C 复制 HEX
- 贴图到屏幕：截图可固定在桌面最上层作为参考图
- 延迟截图：3/5/10 秒后自动开始截图
- 按上次选区截图，复用上一张截图的区域
- 撤销 / 重做
- 滚动截图：自动检测向下或向右滚动，也可在提示条中自动滚动
- 本地 OCR 提取文字和数字，支持 Apple Vision / PP-OCRv6 两种识别引擎，逐行框选、编辑识别结果
- 本地识别二维码和条码，可直接复制内容
- OCR 结果可使用 macOS 系统翻译或 Hy-MT3-1.8B 本地模型翻译，支持复制译文
- 标尺工具测量像素宽度、高度和距离
- 复制到剪贴板，或每次通过系统保存面板选择保存位置
- 分享美化：复制/保存时可添加背景、留白、圆角和阴影
- 独立设置页配置快捷键、保存格式、OCR 语言和登录时自动启动等

截图、标注、OCR 和可选本地翻译均在本机处理，不调用云服务。翻译可以选择 macOS 系统 Translation 或 Hy-MT3-1.8B 本地模型：系统翻译首次使用某个语言时可能需要下载语言包；Hy-MT3 需要一次性下载约 1.35 GB 模型，之后完全在本机推理。

项目开源地址：[github.com/CurryFRice/ShotMark](https://github.com/CurryFRice/ShotMark)。

预构建的 **macOS 14+ / Apple Silicon** 安装包发布在 [GitHub Releases](https://github.com/CurryFRice/ShotMark/releases)。

- `ShotMark-0.9.3-macOS-arm64.dmg`：推荐，拖入 Applications 即可。
- `ShotMark-0.9.3-macOS-arm64.zip`：解压后把 `ShotMark.app` 放入 Applications。
- `ShotMark-0.9.3-macOS-arm64.pkg`：macOS 安装器。
- `SHA256SUMS.txt`：下载完整性校验。

当前发布包使用本地 ad-hoc 签名，**未经过 Apple 公证**。第一次打开时 macOS 可能提示“无法验证开发者”，请在 Finder 中右键 App → 打开，或到系统设置 → 隐私与安全性 → “仍要打开”。首次截图需要授予屏幕录制权限；自动滚动需要辅助功能权限。

预构建包内置 PP-OCRv6 和 llama.cpp 运行组件，但不包含 1.35 GB 的 Hy-MT3 模型；在设置 → OCR 中选择 Hy-MT3 时按提示下载即可。

## 环境要求

- macOS 14 或更高版本（系统翻译需要 macOS 15 或更高版本；Hy-MT3 本地翻译支持 macOS 14）
- Xcode 16 或更高版本（当前项目用 Xcode 26.2 / Swift 6.2 验证）
- 屏幕录制权限
- 辅助功能权限（仅滚动截图中的自动滚动需要；手动滚动截图不需要）
- 可选：约 2 GB 可用内存，用于 Hy-MT3 本地翻译；Apple Silicon 推荐
- 本地 OCR 可选 PP-OCRv6 小模型（随应用内置，约 20 MB）

## 构建和运行

```bash
git clone https://github.com/CurryFRice/ShotMark.git
cd ShotMark
./scripts/setup-third-party.sh
./scripts/build-app.sh release
open build/ShotMark.app
```

`setup-third-party.sh` 会通过 Homebrew 安装 llama.cpp、ONNX Runtime 和打包工具，下载可选 OCR/翻译运行组件；这些第三方二进制和模型不进入 Git 仓库。国内网络如果访问 Homebrew 较慢，可先配置 Homebrew 镜像。当前构建脚本会检查这些资源是否齐全，缺少时会提示先运行该脚本。

如果你只想使用已经安装的版本，不需要执行这一步。

安装到“应用程序”：

```bash
./scripts/install-app.sh
```

这个脚本会重新构建、安装到 `/Applications/ShotMark.app`，并启动应用。应用移动位置后，macOS 可能再次要求屏幕录制权限。

安装版首次启动会自动把 ShotMark 注册为登录项，之后登录 Mac 会自动启动。可以在设置页的“通用 → 启动”中随时关闭，或到“系统设置 → 通用 → 登录项”中管理。

首次使用：

1. 启动后菜单栏会出现相机图标。
2. 按 `⌘⇧A` 或从菜单栏点击“截图”。
3. 如果提示屏幕录制权限，前往“系统设置 → 隐私与安全性 → 屏幕录制”允许 ShotMark。
4. 某些 macOS 版本授权后需要退出并重新打开 ShotMark。

如果直接修改源码后重新构建，建议先退出正在运行的 ShotMark，再重新打包运行。

## 快捷键

| 操作 | 快捷键 |
|---|---|
| 全局截图 | 默认 `⌘⇧A`，可在设置中修改 |
| 复制并退出 | Enter |
| 保存到本地 | `⌘S` |
| 取消截图 | Esc（系统保存面板打开时先取消保存） |
| 撤销 / 重做 | `⌘Z` / `⇧⌘Z` |
| 选择/移动标注或调整选区 | V |
| 微调选中标注或选区 | 方向键 / Shift + 方向键 |
| 删除选中标注 | Delete / 退格 |
| 复制当前鼠标位置颜色 | C |
| 矩形 | R |
| 椭圆 | O |
| 箭头 | A |
| 画笔 | P |
| 荧光笔 | H |
| 文字 | T |
| 序号 | N |
| 标尺 | L |
| 马赛克笔刷 | M |
| 模糊笔刷 | B |
| 橡皮擦 | E |

## 使用说明

### 框选

- 按 Esc 会直接退出当前截图。如果系统保存面板正开着，Esc 会先取消保存、回到截图状态。
- 鼠标悬停在普通窗口上会高亮窗口，单击选中整个窗口。
- 按住鼠标拖动超过几个像素会切换为自由框选。
- 选中后拖动边角手柄调整大小，或按住选区内部移动。
- 选择工具状态下可用方向键微调选区。

### 标注

选中区域后工具栏会出现。选择工具栏中的绘图工具可以创建标注；选择“选择/移动标注”工具后，拖动选区内部会移动选区而不是绘图。

编辑已有标注：

工具栏按钮在鼠标悬停约 0.2 秒后会显示一个小弹窗，包含工具名称、用途和快捷键；点击绘图工具、颜色、线宽、字号或文字底色后也会短暂显示，方便确认当前操作。

- 切换到工具栏最左侧的“选择/移动标注”工具。
- 单击已有标注：选中并显示橙色边框/控制点。
- 拖动标注内部：移动标注。
- 拖动橙色控制点：缩放矩形、椭圆、箭头、画笔、荧光笔、标尺、马赛克和模糊笔刷。
- 点击颜色或线宽：修改选中标注的样式。
- 选中文字标注后，工具栏中的字号按钮可切换字号，文字底色按钮可开关底色。
- 箭头样式是全局设置：设置页“通用 → 标注 → 箭头样式”可切换实心或线框。
- 双击文字标注：重新编辑文字内容。
- Delete / 退格键或工具栏垃圾桶：删除选中标注。
- 方向键微调标注位置，Shift + 方向键移动 10 px。
- 点击选区空白处取消选中，选区控制点会重新显示。

马赛克和模糊是自由笔刷：选中工具后按住拖动，笔迹会沿路径遮挡内容。笔刷大小跟随线宽按钮（线宽 2/4/6 对应不同笔刷粗细）。

橡皮擦工具用于删除已有标注：点击标注或按住拖过多个标注即可删除，整次擦除可用 ⌘Z 撤销。橡皮擦不会修改截图原图。

文字和序号标注可以移动、修改颜色和删除；文字支持字号和底色，暂无整体缩放手柄。

### 标尺

工具栏中的标尺工具用于像素测量。拖动画出测量线后，会显示：

- 水平像素宽度
- 垂直像素高度
- 两点之间的像素距离

标尺同样可以选中、移动、缩放、改色和删除，测量数值会随缩放自动更新。

### 贴图到屏幕

截图工具栏中有贴图按钮（图钉图标）。

点击后当前截图会关闭，并在原位置生成一个悬浮置顶窗口：

- 拖动窗口背景可以移动贴图
- 拖动窗口边缘可以缩放，保持图片比例
- 右上角关闭按钮可移除贴图
- 可以同时保留多张贴图
- 菜单栏选择“关闭所有贴图”可批量关闭

贴图窗口属于 ShotMark 自己的窗口，因此不会被后续的 ShotMark 截图重复截入。

### 延迟截图

从菜单栏图标选择“延迟截图 → 3 秒 / 5 秒 / 10 秒”，倒计时结束后自动进入截图模式。适合截取菜单、悬停提示和需要先切换窗口的场景。

### 按上次选区截图

菜单栏选择“按上次选区截图”，会直接沿用上一次截图的屏幕和区域，省去重复框选。如果上次区域所在的显示器已经不在了，会自动回到正常框选模式。

### 鼠标取色

在截图覆盖层中移动鼠标时，光标旁会显示：

- 当前像素的色块
- `#RRGGBB`
- `RGB R, G, B`
- 截图像素坐标 X/Y

按 `C` 复制当前 HEX 颜色。可以在设置页“通用 → 截图”中关闭颜色/坐标显示。

颜色值来自冻结截图中的原始画面，不是遮罩或标注后的颜色。

### 滚动截图

1. 框选需要截取的区域，最好选择窗口中的内容区域。
2. 点击工具栏中的滚动截图按钮（滚动图标）。
3. ShotMark 会隐藏截图界面并把焦点交还给目标应用，顶部会出现滚动截图提示和选区边框。
4. 回到目标窗口，向下或向右滚动内容。停止滚动约 3 秒后会自动完成，也可以点提示条上的“完成”。
5. 完成后会打开长图预览，可复制或保存到本地。

滚动方向默认自动检测，也可以在设置页“通用 → 截图 → 滚动截图方向”中强制为向下或向右。横向滚动适合表格、时间线和横向长页面。

自动滚动：

- 提示条中的自动滚动按钮会让 ShotMark 向选区发送滚轮事件，适合不需要手动操作的网页或文档。按钮会跟随当前滚动方向显示“自动向下滚动”或“自动向右滚动”。
- 需要先在“系统设置 → 隐私与安全性 → 辅助功能”中允许 ShotMark。授权入口也可以在设置页“通用 → 辅助功能权限”中找到。如果授权后仍无法自动滚动，请退出并重新打开 ShotMark。
- 自动滚动方向跟随当前滚动截图方向；自动检测模式默认先自动向下滚动，检测到横向内容后会显示自动向右滚动。部分 App 可能不接受合成横向滚轮事件，此时请手动滚动。
- 自动滚动期间应让目标内容保持在选区下方，不要在选区上叠加其他窗口。

滚动截图通过比对连续画面的重叠部分拼接，建议缓慢、连续地滚动。浏览器的固定顶栏会在第一屏保留，后续画面从中部重叠区域开始拼接；横向滚动时固定侧栏可能影响匹配，必要时请缩小选区避开侧栏。

### OCR 和二维码

点击工具栏中的取字按钮后，ShotMark 会同时识别：

- 当前选区的文字行
- 二维码 / 条码内容

OCR 引擎在设置页“OCR → OCR 引擎”中选择：

- **Apple Vision**：默认引擎，完全使用 macOS 内置识别，速度快、无额外模型。
- **PP-OCRv6**：使用 PP-OCRv6 小模型识别每一行文字；文字行位置仍由 Vision 提供。它通常更适合密集中文、小字和数字，速度略慢，识别失败时会回退到 Vision。模型随应用内置，不联网。

两种引擎都在本机执行。PP-OCRv6 的识别框仍来自 Vision，因此极小的、Vision 完全检测不到的文字仍可能漏掉；它主要解决“框到了但认错字”的问题。

识别结果窗口上方显示截图和每行文字的识别框：

- 拖动可以框选多行文字
- 单击识别框可选择单行
- 默认全选；可以点“清空”重新选择
- 下方文本区域仍可直接编辑
- “复制选中”复制当前选择/编辑后的文字
- 识别到二维码或条码时，会显示内容并支持一键复制
- 点击“翻译”可打开翻译面板，选择目标语言并复制译文

翻译引擎在设置页“OCR → 翻译引擎”中选择：

- **macOS 系统翻译**：使用系统 Translation，零额外模型体积；首次使用某个语言时系统可能下载语言包，需要 macOS 15 或更高版本。
- **Hy-MT3 本地**：使用 Hy-MT3-1.8B-Q4_K_M 专用翻译模型，支持中英日韩法德西俄葡意阿等常用目标语言。首次启用时需下载约 1.35 GB 模型（ModelScope），下载后会校验 SHA-256。模型在第一次翻译时加载，翻译完成后保持约 5 分钟，闲置后自动卸载以释放约 2 GB 内存。

OCR 在本机执行，不联网。Hy-MT3 模型下载需要网络，下载完成后的识别和翻译都在本机完成。

### 保存和复制

- 复制：图片写入系统剪贴板后关闭截图，可直接粘贴到其他 App。
- 保存：每次都会弹出系统保存面板，可自行选择文件名和目录。取消保存会回到当前截图，不会丢失标注。
- 分享美化：在设置页“保存 → 分享美化”中开启后，复制和保存的图片会自动加背景、留白、圆角和阴影，适合发到聊天或文档。可选浅色、深色、蓝紫渐变或透明背景；透明背景保存为 JPEG 时会自动改用浅色背景。
- 滚动截图预览窗口中的复制和保存也会应用同一套分享美化设置。

分享美化只影响导出图片，不影响截图界面中的实时预览。

## 设置页

从菜单栏选择“设置…”：

- 通用：登录时自动启动、悬停识别窗口、放大镜、颜色/坐标显示、完成后恢复上一个 App、滚动截图方向、箭头样式、屏幕录制和辅助功能权限状态
- 快捷键：录制新的全局截图快捷键
- 保存：PNG / JPEG 格式和 JPEG 质量、分享美化及背景
- OCR：识别引擎（Apple Vision / PP-OCRv6）、识别语言、翻译引擎、Hy-MT3 本地模型下载/删除
- 关于：版本信息

## 当前版本限制

当前限制：

- 文字标注为单行，字号和底色可调，但没有整体缩放手柄；序号标注也没有缩放手柄
- OCR 不还原复杂表格结构
- PP-OCRv6 引擎目前只替换文字识别，文字行定位仍使用 Vision；不包含完整的 PaddleOCR 检测/版面分析
- 系统翻译依赖 macOS 语言包，需要 macOS 15 或更高版本
- Hy-MT3 本地翻译需要先下载约 1.35 GB 模型；首次加载需要数秒，模型活跃时约占用 2 GB 内存，闲置 5 分钟后自动卸载
- 一次只能维护一个选区，选区限定在一个屏幕内；不支持跨屏选区
- 滚动截图支持向下和向右；向左/向上滚动不支持
- 自动滚动需要辅助功能权限，并依赖目标 App 接受合成滚轮事件；自动检测模式在方向未确定前默认向下
- 滚动截图依赖画面重叠匹配，动态内容、固定底栏/侧栏或滚动过快时可能出现拼接不准确
- 滚动截图结果仍不支持再次标注，也没有贴图功能
- 标注缩放适用于矩形、椭圆、箭头、画笔、荧光笔、标尺、马赛克和模糊笔刷
- 不支持录屏、GIF
- 不支持最近截图历史
- 不支持拖拽发送到其他 App
- 使用本地临时签名，未做公证和自动更新；重新安装后辅助功能权限可能需要重新授权

部分受系统保护的内容可能截取为黑屏，这是 macOS 的限制。

## 开发说明

项目使用 Swift Package Manager 组织源码，最终由脚本组装成 `.app`。

Windows 版完整移植方案（功能范围、架构、PP-OCRv6、Hy-MT3、打包、测试与验收标准）见 [docs/WINDOWS_PORT_SPEC.md](docs/WINDOWS_PORT_SPEC.md)。这是一份交给 Windows 开发者的方案书；仓库目前不包含 Windows 可执行文件。

```text
Sources/ShotMark/
  main.swift                 App 启动入口
  AppDelegate.swift          菜单栏、全局快捷键、设置窗口
  ScreenshotCoordinator.swift 截图流程协调和权限处理
  ScreenCaptureService.swift ScreenCaptureKit 截屏和窗口列表
  CaptureModels.swift        屏幕、窗口、坐标数据
  OverlayWindow.swift        全屏覆盖窗口
  OverlayView.swift          选区、悬停、放大镜、标注交互
  EditorToolbarView.swift    截图工具栏和悬停提示
  ToolbarTooltipView.swift   工具说明小弹窗
  ScreenshotSession.swift    一次截图会话和操作流程
  Annotation.swift           标注模型
  AnnotationRenderer.swift   标注预览/导出渲染、马赛克/模糊笔刷、文字底色
  ExportService.swift        高分屏合成、PNG/JPEG 编码
  ExportBeautifier.swift     分享美化的背景、圆角和阴影
  ScrollStitcher.swift       纵向/横向滚动画面匹配和长图拼接
  ScrollingScreenshotController.swift  滚动截图 HUD、自动滚动、捕获和长图预览
  AccessibilityPermission.swift 自动滚动的辅助功能权限
  OCRService.swift           Vision 本地 OCR 和引擎选择
  PPOCRService.swift         PP-OCRv6 + Vision 行定位的混合 OCR
  PPOCREngine.swift          PP-OCRv6 ONNX Runtime 封装
  OCRPanelController.swift   OCR 结果窗口、系统翻译和本地翻译面板
  LocalTranslationService.swift  Hy-MT3 模型下载、llama.cpp 服务和本地翻译
  SettingsView.swift         SwiftUI 设置页
  ShortcutRecorder.swift     快捷键录制控件
  GlobalHotKeyManager.swift  Carbon 全局快捷键
Sources/OCRCore/
  OCRCore.cpp                PP-OCRv6 的 C++/ONNX Runtime 识别桥
Resources/
  Helpers/                   由脚本生成的 llama.cpp 运行时（不提交）
  OCR/                       由脚本生成的 PP-OCRv6 模型/ONNX Runtime（不提交）
LICENSES/                    第三方许可证全文
scripts/
  setup-third-party.sh       安装并打包本地 OCR/翻译依赖
  package-llama-helper.sh    打包 llama.cpp
  package-ocr-runtime.sh     下载 PP-OCRv6 并打包 ONNX Runtime
```

重新生成应用图标：

```bash
swift scripts/generate-icon.swift
```

图标源文件是 `Resources/AppIcon-1024.png` 和 `Resources/AppIcon.icns`。如果修改图标，需要同时更新 icns。

Hy-MT3 本地翻译使用随应用打包的 `llama.cpp` 运行组件，位于 `Resources/Helpers/`。PP-OCRv6 使用 ONNX Runtime 和 PP-OCRv6 小模型，位于 `Resources/OCR/`。这些目录由 `scripts/setup-third-party.sh` 生成，默认不提交到 Git。

```bash
brew install llama.cpp onnxruntime dylibbundler
./scripts/package-llama-helper.sh
./scripts/package-ocr-runtime.sh
```

Hy-MT3 模型本身不随应用打包；用户可在设置页下载到 `~/Library/Application Support/ShotMark/Models/`。PP-OCRv6 小模型由构建脚本下载并随应用打包。

第三方许可证和归属说明见 `THIRD_PARTY_NOTICES.md` 和 `LICENSES/`。应用安装包内还保留一份运行时许可证，位于 `Contents/Helpers/licenses/` 和 `Contents/Resources/OCR/licenses/`。

## 开源、隐私和合规

- 项目代码使用 MIT License，见 `LICENSE`。
- 第三方运行时、模型以及各自的许可证见 `THIRD_PARTY_NOTICES.md` 和 `LICENSES/`。
- Hy-MT3 模型使用 Apache-2.0，版权归腾讯混元；PP-OCRv6 模型权重为 Apache-2.0，源自百度/PaddleOCR，经 RapidAI/RapidOCR 分发。
- 仓库不包含模型权重、预编译运行时、用户设置、日志、TCC 权限数据或任何个人访问令牌。
- 截图、OCR、标注和本地翻译均在本机处理；网络只用于用户主动下载模型或系统翻译语言包。详见 `PRIVACY.md`。
- 安全问题请按 `SECURITY.md` 私下报告。
- Apple、macOS、Vision、Tencent、Hy-MT3、Baidu、PaddleOCR 等名称属于各自权利人；ShotMark 是独立项目，与这些公司无隶属、赞助或背书关系。
- 本项目不包含任何用户数据、TCC 权限数据库、个人访问令牌或本地环境变量。
