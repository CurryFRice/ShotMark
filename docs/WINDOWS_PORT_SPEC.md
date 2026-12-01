# ShotMark for Windows — 完整移植方案书

> 文档版本：1.0  
> 日期：2026-12-01  
> 目标：基于 ShotMark macOS 0.9.3 的完整功能集，开发一个 Windows 10/11 x64 原生客户端。  
> 参考实现：<https://github.com/CurryFRice/ShotMark>  
> 说明：本文是 Windows 开发方案，不是 macOS 包转 Windows 的说明。现有 macOS 代码无法直接编译为 Windows 可执行文件。

---

## 1. 项目目标

开发一个 Windows 上可直接运行的单文件/安装包应用，完成与 macOS 版一致的核心体验：

1. 全局快捷键呼出截图，冻结当前屏幕。
2. 悬停自动识别窗口，单击选中窗口，拖动自由框选。
3. 完整标注工具：矩形、椭圆、箭头、画笔、荧光笔、文字、序号、标尺、马赛克笔刷、模糊笔刷、橡皮擦。
4. 标注可选择、移动、缩放、改色、改线宽、改文字字号/底色、撤销/重做。
5. 工具栏鼠标悬停即显示工具名称、用途、快捷键的小弹窗；点击后也短暂确认。
6. 复制、保存、分享美化、贴图、延迟截图、上次选区截图。
7. 滚动截图：向下/向右，手动滚动和自动滚动，长图预览、复制/保存。
8. 本地 OCR：PP-OCRv6 完整检测 + 识别，不依赖网络。
9. 二维码/条码识别。
10. 本地翻译：Hy-MT3-1.8B-Q4_K_M，本地 llama.cpp，模型按需下载。
11. 设置页：快捷键、截图行为、OCR、翻译、保存、权限/启动项。
12. 托盘常驻、单实例、登录启动、更新检查（可选）。

### 非目标（本期不做）

- 截图历史。
- 屏幕录制、GIF 录制。
- 拖拽发送到其他应用。
- 云 OCR、云翻译或遥测。
- macOS 版代码的实时共享 UI；两端共享算法/模型，不共享 UI 框架。
- Windows 商店上架（可后续做 MSIX）。

---

## 2. 目标平台

| 项目 | 要求 |
|---|---|
| 操作系统 | Windows 10 21H2+ / Windows 11 |
| 架构 | x64；后续可增加 arm64 |
| 运行时 | .NET 8 LTS，自包含发布，用户无需安装 .NET |
| UI 框架 | WPF（`net8.0-windows10.0.19041.0`） |
| DPI | Per-Monitor V2，100%–200% 必须验证 |
| 多显示器 | 每台显示器一个覆盖层窗口；默认只对一个显示器完成一次截图 |
| 权限 | 普通用户可运行；不默认要求管理员 |
| 网络 | 仅模型下载与首次语言/翻译模型下载；OCR/翻译推理本地 |

---

## 3. 技术栈

### 3.1 客户端

- **.NET 8 + WPF**：成熟、适合透明覆盖层、托盘、热键和本地文件操作。
- **WinForms NotifyIcon**：托盘使用 `System.Windows.Forms.NotifyIcon`，WPF 项目开启 `<UseWindowsForms>true</UseWindowsForms>`。
- **Win32 P/Invoke**：
  - `RegisterHotKey` / `UnregisterHotKey`
  - `EnumWindows` / `GetWindowRect` / `DwmGetWindowAttribute`
  - `GetDpiForMonitor` / `MonitorFromPoint`
  - `SendInput`（自动滚动）
  - `SetWindowPos` / `GetWindowLong`（覆盖层和置顶）
- **Windows.Graphics.Capture**（首选）或 GDI `BitBlt`（回退）截屏。
- **WPF DrawingVisual / Canvas**：标注渲染、选中框、手柄、文字编辑。
- **WPF Popup / 自绘提示控件**：工具栏悬停提示。

### 3.2 OCR

- **Microsoft.ML.OnnxRuntime**（CPU，固定版本）。
- **OpenCvSharp4 + OpenCvSharp4.runtime.win**：DB 后处理、轮廓、最小外接矩形、透视裁剪、马赛克/模糊。
- **ZXing.Net**：二维码/条码。
- **PP-OCRv6 small det + rec ONNX**：完整检测 + 识别。
- 不建议首版用 Python 运行时；发布物必须是自包含原生进程。

### 3.3 翻译

- **Hy-MT3-1.8B-Q4_K_M GGUF**。
- Windows 版 **llama.cpp**，优先使用 CPU 构建的 `llama-server.exe`，可选 NVIDIA CUDA 构建。
- 进程内不链接 llama.cpp；通过 loopback HTTP 调用，降低崩溃影响并便于模型卸载。
- 模型下载、SHA-256 校验、解压/保存、进程管理。

### 3.4 打包

- `dotnet publish` x64 自包含，单文件优先。
- 安装器：Inno Setup（推荐，EXE 安装器）；可选 WiX/MSI。
- 便携版：ZIP。
- 代码签名证书可选，但没有签名会触发 SmartScreen；发布说明必须注明。

---

## 4. 建议目录结构

```text
windows/
  ShotMark.sln
  Directory.Build.props
  src/
    ShotMark.App/               WPF 应用、托盘、热键、覆盖层、设置、OCR/翻译窗口
    ShotMark.Core/              标注模型、几何、撤销、导出、美化、滚动拼接
    ShotMark.Capture/           Windows 屏幕/窗口捕获、DPI、窗口枚举
    ShotMark.OCR/               PP-OCRv6 det/rec、QR、ONNX 资源管理
    ShotMark.Translation/       Hy-MT3 模型下载、llama-server 生命周期、HTTP 客户端
  assets/
    icons/
    fonts/
    licenses/
    ocr/                        模型与字典（打包或下载）
    llama/                      llama-server.exe（构建时放入）
  installer/
    shotmark.iss
  tests/
    ShotMark.Core.Tests/
    ShotMark.OCR.Tests/
  docs/
    WINDOWS_PORT_SPEC.md
```

建议按职责拆分，但不要过度 MVVM 化。截图覆盖层交互复杂，允许覆盖层使用 code-behind；设置页、OCR 结果窗口可以使用 MVVM。

---

## 5. 关键用户流程

### 5.1 全局截图

1. 用户按默认快捷键 `Ctrl+Alt+A`（可配置）。
2. 若已有截图会话，忽略；否则捕获所有显示器画面。
3. 为每个显示器创建一个全屏覆盖窗口，显示冻结画面和暗色遮罩。
4. 鼠标所在显示器为初始活动屏幕。
5. 用户：
   - 拖动 >4 px：自由框选；
   - 不拖动单击窗口：选中悬停窗口；
   - 点击/拖动边角：调整选区；
   - 选区内部拖动：移动选区（选择工具状态）。
6. 选区确定后显示工具栏。
7. 用户标注，然后按 Enter/Ctrl+C 复制、Ctrl+S 保存、Esc 取消。
8. 关闭所有覆盖层；按设置决定是否激活上一个窗口。

### 5.2 工具栏悬停提示（重点）

- 鼠标移入任意工具/操作按钮后**立即**显示小弹窗（可加 50 ms 防抖），不需要点击。
- 弹窗内容：图标、名称、用途、快捷键。
- 弹窗放在工具栏上方或下方，避开光标和选区；使用独立的 WPF `Popup` 或覆盖层内的顶层元素，不能拦截点击。
- 鼠标移出按钮即隐藏；切换到另一个按钮时更新内容。
- 点击绘图/颜色/线宽/字号/文字底色后，弹窗短暂保留 1–1.5 秒，作为操作确认。
- Windows 实现建议：
  - 每个按钮使用 `MouseEnter` / `MouseLeave`，或者 `ToolTip` 自定义控件 + `ToolTipService.InitialShowDelay=0`；
  - 不依赖 `ToolTip` 默认 1.5s 延迟；
  - 按钮的 `IsHitTestVisible` 不受弹窗影响；
  - 弹窗 `IsHitTestVisible=false`。
- 需要覆盖的按钮：
  - 工具：选择/移动、橡皮擦、矩形、椭圆、箭头、画笔、荧光笔、文字、序号、标尺、马赛克、模糊。
  - 样式：颜色、线宽/笔刷、字号、文字底色。
  - 操作：撤销、重做、删除、贴图、滚动截图、OCR、保存、复制、取消。

---

## 6. 视觉与交互规范

参考 macOS 0.9.3 工具栏：

- 覆盖层背景：冻结屏幕 + 黑色约 42% 遮罩，选区透明。
- 选区边框：蓝色，1.5 px；8 个白色方形手柄。
- 工具栏：深色半透明圆角面板，图标白色，选中工具强调色背景。
- 工具提示：深色小卡片、圆角、阴影、短说明和快捷键徽章。
- 标注样式：
  - 默认颜色红色 `#FF3333`；
  - 线宽 2/4/6；
  - 文字字号 14/18/22/28/36/48；
  - 马赛克/模糊笔刷大小 = 线宽 × 6。
- 操作要低摩擦：
  - 悬停即提示；
  - 点击工具后不弹模态窗口；
  - 保存才弹系统文件选择框；
  - Esc 先关闭保存对话框/文本编辑，再退出截图。

### 6.1 快捷键

| 操作 | 快捷键 |
|---|---|
| 全局截图 | 默认 `Ctrl+Alt+A`，可配置 |
| 复制并退出 | Enter |
| 保存 | Ctrl+S |
| 取消 | Esc |
| 撤销/重做 | Ctrl+Z / Ctrl+Y 或 Ctrl+Shift+Z |
| 选择/移动 | V |
| 橡皮擦 | E |
| 矩形 | R |
| 椭圆 | O |
| 箭头 | A |
| 画笔 | P |
| 荧光笔 | H |
| 文字 | T |
| 序号 | N |
| 标尺 | L |
| 马赛克 | M |
| 模糊 | B |
| 复制当前鼠标颜色 HEX | C |

注意：Windows 上 `Alt` 可能被菜单占用，默认使用 `Ctrl+Alt+A`；设置页录制按键时禁止无修饰键。

---

## 7. 截图与覆盖层设计

### 7.1 捕获

推荐两种路径：

1. **Windows.Graphics.Capture**（首选）
   - 使用 `GraphicsCaptureItem` 捕获每个显示器。
   - 关闭光标捕获。
   - 捕获前隐藏/不创建 ShotMark 窗口。
   - 支持 HDR/多显示器时按 SDR 输出处理。
   - 受保护内容可能黑屏，这是系统限制。
2. **GDI BitBlt 回退**
   - `Graphics.CopyFromScreen` 或 `BitBlt` 捕获虚拟屏幕。
   - 兼容性高，但某些硬件覆盖层、受保护窗口可能失败。
   - 捕获后立即显示覆盖层，避免画面变化。

建议：首版先完成 GDI 捕获以降低风险，再增加 Windows.Graphics.Capture；两者使用统一 `IScreenCaptureService` 接口。

### 7.2 覆盖层窗口

- 每台显示器一个 WPF `Window`：
  - `WindowStyle=None`
  - `AllowsTransparency=True`
  - `Background=Transparent`
  - `Topmost=True`
  - `ShowInTaskbar=False`
  - `ResizeMode=NoResize`
  - 覆盖该显示器工作区/全屏区域（含任务栏，如果用户框选到）。
- 窗口宽高使用 WPF DIP；通过 `GetDpiForMonitor`/`VisualTreeHelper.GetDpi` 将物理像素与 DIP 互转。
- 清单文件声明：
  ```xml
  <dpiAwareness>PerMonitorV2</dpiAwareness>
  ```
- 所有截图/标注在活动显示器上；其他显示器显示暗色冻结画面，不接收标注。
- 覆盖层窗口显示后调用 `Activate()` + `Focus()`；
- 捕获完成前不得显示覆盖层，避免截到自己。

### 7.3 选区

- 选择工具状态：单击/拖动选区移动；方向键微调 1 px，Shift+方向键 10 px。
- 非选择工具状态：拖动画标注；边角手柄优先响应缩放。
- 选区必须限制在活动显示器内。
- 鼠标离开窗口时清除窗口悬停高亮。

### 7.4 窗口悬停

- 使用 `EnumWindows` 获取顶层窗口。
- 过滤：
  - 不可见、最小化、零尺寸；
  - 本进程窗口；
  - 桌面/任务栏/系统 shell 窗口（按类名过滤）；
  - DWM cloaked 窗口；
  - 工具窗口可保留。
- 坐标：
  - `DwmGetWindowAttribute(DWMWA_EXTENDED_FRAME_BOUNDS)` 优先，避免窗口阴影；
  - 回退 `GetWindowRect`。
- 将窗口 bounds 映射到各显示器本地坐标；光标所在窗口高亮，单击选中整个窗口。
- 需要显示应用名/窗口标题和选区像素尺寸。

### 7.5 放大镜与颜色取样

- 放大镜：在光标旁绘制 108 px 圆形，放大 6 倍；从冻结位图取样。
- 颜色读数：显示色块、`#RRGGBB`、`RGB R,G,B`、像素 X/Y。
- `C` 复制当前 HEX。
- 颜色必须从原始冻结画面读取，不含遮罩/标注。

---

## 8. 标注系统

### 8.1 数据模型

```csharp
enum AnnotationTool { Select, Eraser, Rectangle, Ellipse, Arrow, Pen, Highlighter, Text, Number, Ruler, Mosaic, Blur }

sealed class Annotation {
    Guid Id;
    AnnotationTool Tool;
    Point Start, End;
    List<Point> Points;
    string Text;
    Color Color;
    double LineWidth;
    double FontSize;
    int Number;
    bool TextBackground;
    ArrowStyle ArrowStyle; // 全局设置，也可存储每标注
}
```

- 几何坐标使用 DIP（显示点），导出时乘以当前显示器的 `DpiScale`。
- `BoundingRect` 对笔刷类标注需包含笔刷半径。
- 文字/序号不显示缩放手柄；文字/序号要可移动、可删除。

### 8.2 工具

| 工具 | 行为 |
|---|---|
| 选择 | 选中、移动、缩放、改样式 |
| 橡皮擦 | 点击或拖过标注删除，整次操作可撤销 |
| 矩形/椭圆 | 拖拽绘制 |
| 箭头 | 拖拽绘制；全局实心/线框样式 |
| 画笔 | 自由线条 |
| 荧光笔 | 半透明加粗线条 |
| 文字 | 点击打开内联单行输入框；双击已有文字重编辑 |
| 序号 | 点击放置自动递增编号 |
| 标尺 | 拖拽测量线，显示像素宽高和长度 |
| 马赛克 | 自由笔刷，像素化裁剪 |
| 模糊 | 自由笔刷，模糊裁剪 |

### 8.3 渲染

- 使用覆盖层内的自定义 `FrameworkElement`/`DrawingVisual`，在 `OnRender` 绘制。
- 标注按添加顺序绘制；马赛克/模糊在矢量标注之前绘制。
- 导出时不使用屏幕截图二次截屏；使用同一组数据在 `RenderTargetBitmap` 上以物理像素尺寸重绘，保证 Retina/DPI 清晰。
- 选中标注：橙色边框 + 8 个手柄；文字/序号只显示橙色边框。
- 马赛克/模糊：
  - 使用 OpenCvSharp 对整屏冻结图做 pixelate/GaussianBlur，缓存；
  - 根据笔刷路径生成 widened geometry；
  - `DrawingContext.PushClip(geometry)` 后绘制效果图；
  - 笔刷宽度 `LineWidth * 6`，圆角线帽/连接。
- 文字底色：圆角深色背景 + 高对比文字颜色。
- 箭头风格：实心/线框全局设置。
- 抗锯齿开启；导出时 `RenderOptions.SetBitmapScalingMode`。

### 8.4 编辑

- 选择工具下点击标注：选中，显示手柄。
- 拖动内部：移动；夹紧到选区内。
- 拖动 8 个手柄：缩放（文字/序号除外）。
- 颜色/线宽/字号/底色改变选中标注，并推入撤销栈。
- 文字双击编辑；空文字取消时保留原文字。
- Delete/Backspace 删除；方向键微调。
- 撤销/重做使用快照栈，最多 100 步。

### 8.5 工具栏

- 布局参考 macOS 版：工具 → 颜色 → 线宽/字号/文字底色 → 撤销/重做/删除 → 贴图/滚动/OCR/保存/复制/取消。
- 高 DPI 下按 DIP 布局；空间不足时允许两行或横向滚动。
- 工具按钮至少 28×28 DIP，建议 30×30；小屏幕提供溢出菜单。
- 自定义悬停弹窗（见第 5.2 节）。

---

## 9. 导出、复制、美化、贴图

### 9.1 导出

- 选区裁剪原始冻结位图：
  - 物理像素裁剪；
  - 与 DIP 选区做 DPI 映射；
  - 输出原分辨率。
- 复制：`Clipboard.SetImage(BitmapSource)`。
- 保存：`Microsoft.Win32.SaveFileDialog`，每次弹出；支持 PNG/JPEG；JPEG 质量设置。
- 默认文件名：`截图_yyyy-MM-dd_HH-mm-ss.png`。
- PNG 保留原分辨率，不缩放。
- 导出前提交内联文字/正在编辑的标注。

### 9.2 分享美化

- 输入导出位图，输出带背景/留白/圆角/阴影的卡片。
- 背景：浅色、深色、蓝紫渐变、透明。
- 留白：短边 5.5%，限制 34–72 px；圆角 3.5%，限制 12–24 px。
- 透明背景导出 JPEG 时自动改用浅色背景。
- 应用到普通复制/保存和滚动长图预览的复制/保存。
- 贴图不应用美化。

### 9.3 贴图

- 置顶无边框窗口，可在桌面拖动/缩放。
- 可同时存在多个；支持“关闭所有贴图”。
- 贴图窗口不参与后续截图（ShotMark 捕获时隐藏或不捕获自己）。
- 多显示器/DPI 下保持宽高比。

---

## 10. OCR 方案（PP-OCRv6 完整检测 + 识别）

### 10.1 目标

在 Windows 上使用 **PP-OCRv6 small det + rec ONNX** 完整替代系统 OCR：

- 文本检测：DB 检测模型；
- 文本框后处理：轮廓、最小外接矩形、透视裁剪；
- 文本识别：PP-OCRv6 small rec；
- 二维码/条码：ZXing.Net；
- 结果窗口：行框选择、编辑、复制、翻译。

### 10.2 模型资源

从 RapidAI/RapidOCR v3.10.0 ModelScope 仓库获取：

- 检测：`PP-OCRv6_det_small.onnx`，约 9.9 MB
- 识别：`PP-OCRv6_rec_small.onnx`，约 21.2 MB
- 字典：`ppocrv6_dict.txt`，18,708 字符 + blank + space

来源：

```text
https://modelscope.cn/models/RapidAI/RapidOCR/resolve/v3.10.0/onnx/PP-OCRv6/det/PP-OCRv6_det_small.onnx
https://modelscope.cn/models/RapidAI/RapidOCR/resolve/v3.10.0/onnx/PP-OCRv6/rec/PP-OCRv6_rec_small.onnx
https://modelscope.cn/models/RapidAI/RapidOCR/resolve/v3.10.0/paddle/PP-OCRv6/rec/PP-OCRv6_rec_small/ppocrv6_dict.txt
```

已知 SHA-256：

```text
det_small: 090f04abcd9d9a7498bc4ebf677e4cb9bdce1fe4197ddb7e529f1ef44e1ff94f
rec_small: 6f327246b50388f3c176ae304bd95767ea6dc0c9ae92153ef8cbe210b3c14884
```

模型许可证：Apache-2.0；上游权重版权归百度/PaddleOCR，RapidAI/RapidOCR 负责分发。应用和 Release 必须带 `THIRD_PARTY_NOTICES` 与许可证全文。

### 10.3 检测流水线

1. 输入为选区冻结图（物理像素）。
2. 图像限幅：最长边 960 或 1280 px，尺寸取 32 的倍数。
3. 按 RapidOCR/PP-OCRv6 参考实现做归一化（ImageNet mean/std，BGR、NCHW；以 RapidOCR 3.10.0 源码为准）。
4. 运行 det ONNX，得到概率图（通常 1×1×H×W）。
5. 二值化阈值 0.3；轮廓检测。
6. 对每个轮廓：
   - 计算最小外接矩形；
   - 过滤过小/过于细长框；
   - DB unclip（推荐 unclip ratio 1.5）；
   - 将框坐标映射回原图；
   - 外扩 2–4 px，避免切字。
7. 按从上到下、从左到右排序；需要合并同一行时可以按行中心分桶。
8. 可选：PP-OCRv5/v4 方向分类模型；首版可跳过，遇到竖排/倒置文本再补。

### 10.4 识别流水线

1. 对每个检测框透视裁剪，保持方向。
2. 缩放到高 48 px，宽度按比例；最大宽度建议 1600–2048 px。
3. 输入归一化：`(pixel/255 - 0.5) / 0.5`；BGR 通道顺序。
4. 输入形状：`[1, 3, 48, W]`。
5. 输出形状：`[1, T, 18710]`。
6. CTC 解码：
   - 字符表 = `["blank"] + ppocrv6_dict + [" "]`；
   - 取 argmax；
   - 跳过 blank(0) 和连续重复；
   - 拼接字符并计算平均置信度。
7. 置信度低于阈值/结果为空时，可标记低置信度供 UI 提示，不要直接丢弃。

### 10.5 二维码/条码

- 使用 ZXing.Net 对选区图做 `BarcodeReaderGeneric`。
- 支持 QR、Code128、EAN 等常用格式。
- 与 OCR 结果同一窗口展示，去重后允许复制。

### 10.6 OCR 结果窗口

- 预览图 + 每行识别框；
- 全选/清空；拖动框选多行；单击选择单行；
- 下方可编辑文本；
- “复制选中”“复制二维码”；
- “翻译”按钮（见第 11 节）；
- OCR 在后台线程执行，UI 显示进度；支持取消。
- OCR 识别基于干净选区，不包含已绘制标注。

### 10.7 性能与可靠性

- 首次加载模型可能 1–2 秒；之后复用 session。
- 单图 OCR 目标：130–500 ms（中低端 CPU 可放宽）。
- 大图先限幅；必要时按区域分块。
- 失败时回退到 Windows.Media.Ocr 仅作为兜底，并提示用户；
  默认仍使用 PP-OCRv6。
- 不要在没有模型时静默使用系统 OCR 而不提示。

---

## 11. 翻译方案（Hy-MT3）

### 11.1 目标

在 Windows 上提供完全本地的 Hy-MT3 翻译；不调用云 API。

### 11.2 模型

- 文件：`Hy-MT3-1.8B-Q4_K_M.gguf`
- 大小：1,348,432,160 bytes（约 1.35 GB）
- 下载：
  ```text
  https://modelscope.cn/models/Tencent-Hunyuan/Hy-MT3-1.8B-GGUF/resolve/master/Hy-MT3-1.8B-Q4_K_M.gguf
  ```
- SHA-256：
  ```text
  bae6e591103654ff43ef0de7d1492f6e6df1f955505f6bb2cc52e86fc399a942
  ```
- 许可证：Apache-2.0，腾讯混元。
- 模型不进入源码仓库；下载到本地：
  ```text
  %LOCALAPPDATA%\ShotMark\Models\Hy-MT3-1.8B-Q4_K_M.gguf
  ```

### 11.3 运行方式

- 随应用打包 Windows 版 `llama-server.exe`（CPU 构建；可选 NVIDIA CUDA 构建）。
- 首次翻译启动进程；之后复用。
- 参数建议：
  ```text
  --model <model.gguf>
  --host 127.0.0.1
  --port <随机可用端口>
  --jinja
  --no-webui
  -ngl 0
  --ctx-size 8192
  --parallel 1
  --threads <物理核心数，最多 4–6>
  --api-key <随机密钥>
  ```
- GPU 可选：检测 NVIDIA 后使用 `-ngl 99` 的 CUDA 构建；首版用 CPU 降低分发复杂度。
- 使用 `GET /health` 等待服务就绪（最多 45 秒）。
- 调用 `POST /v1/chat/completions`，`cache_prompt=false`，请求体：
  - messages 仅一个 user；
  - temperature 0.7, top_p 0.6, top_k 20, repeat_penalty 1.05, max_tokens 2048；
  - target language 使用中文全称，例如“英语”“简体中文”。
- Prompt：
  ```text
  将以下文本翻译为{目标语言}，注意只需要输出翻译后的结果，不要额外解释：

  {原文}
  ```
- 每次翻译全新上下文，不携带上一次对话。
- 结果去除首尾空白；空结果视为错误。
- 模型闲置 5 分钟自动终止 `llama-server.exe`，释放约 2 GB 内存。
- 应用退出必须终止子进程；异常崩溃时建议增加服务器进程 watchdog 或启动时清理旧进程。
- 本地服务只绑定 127.0.0.1，随机端口 + 随机 API Key；禁止绑定 0.0.0.0。

### 11.4 模型下载 UI

- 设置页显示模型状态：未安装 / 下载中 / 校验中 / 已安装 / 失败。
- 显示约 1.35 GB 体积、下载进度、取消、删除、重试。
- 下载后校验 SHA-256；失败必须删除临时文件。
- 支持手动放置文件并校验。
- 首次使用翻译时若模型未安装，显示下载入口，不要静默失败。

### 11.5 目标语言

至少提供：

- 简体中文、繁体中文、英语、日语、韩语、法语、德语、西班牙语、俄语、葡萄牙语、意大利语、阿拉伯语。
- 模型支持 102 种语言，后续可扩展语言表。

---

## 12. 滚动截图

### 12.1 捕获循环

- 选区确定后关闭截图 UI，显示 HUD 和选区边框。
- 捕获初始帧；之后每隔约 110 ms 捕获一次选区。
- 支持向下和向右滚动；检测方向自动/固定。
- 使用灰度降采样签名做重叠匹配：
  - 纵向：采样宽度约 56，比较上下重叠；
  - 横向：转置采样，比较左右重叠；
  - 忽略顶部固定头（纵向约 18%，最多 160 px）或左侧固定栏（横向）。
- 停止条件：
  - 用户点击“完成”；
  - 3 秒没有新内容；
  - 达到最大像素预算；
  - 超过 45 秒；
  - 连续 4 帧无法匹配。
- 结果：长图预览，复制/保存；暂不支持二次标注/贴图（与 macOS 版一致）。

### 12.2 自动滚动

- 使用 `SendInput` 发送鼠标滚轮事件，光标定位到选区中心。
- 需要保证目标窗口在前台；命中测试目标窗口后发送。
- 限制：
  - 目标程序若以管理员权限运行，普通权限 ShotMark 可能无法发送输入（UIPI）；
  - 部分应用不响应合成滚轮；
  - 自动横向滚动兼容性更差，需提供手动回退。
- 目标：自动向下/向右滚动，可选择停止。
- 不要求 Windows 辅助功能权限；Windows 使用 SendInput，但需说明 UIPI 限制。

---

## 13. 设置与持久化

设置页建议使用 WPF 页面（左导航 + 右内容），至少包含：

- 通用：
  - 开机启动（HKCU Run 键或启动项）；
  - 悬停识别窗口；
  - 放大镜；
  - 颜色/坐标显示；
  - 截图完成后恢复上一个窗口；
  - 滚动截图方向；
  - 箭头样式；
  - 权限/运行状态说明。
- 快捷键：
  - 录制全局截图快捷键；至少含 Ctrl/Alt/Shift 修饰；
  - 冲突检测/错误提示。
- 保存：
  - PNG/JPEG；
  - JPEG 质量；
  - 分享美化（开/关、背景）；
  - 每次保存弹出对话框（固定行为）。
- OCR：
  - OCR 引擎（PP-OCRv6；可选 Windows OCR 兜底）；
  - 识别语言；
  - 模型状态/路径。
- 翻译：
  - 目标语言；
  - Hy-MT3 模型下载/删除/校验；
  - 线程/GPU 选项（可选）；
  - 闲置卸载时间（默认 5 分钟）。
- 关于：
  - 版本；
  - 开源许可证和第三方组件说明。

存储：

```text
%APPDATA%\ShotMark\settings.json     用户设置（JSON）
%LOCALAPPDATA%\ShotMark\Models\      模型
%LOCALAPPDATA%\ShotMark\Logs\        运行日志（不含截图/OCR文本）
```

- 不要在日志中记录截图内容、OCR 文本、翻译文本、模型 API Key。
- 设置读写失败要有安全回退；配置文件损坏时使用默认值并备份坏文件。
- 单实例：Mutex + 命名管道，第二次启动唤醒已有实例并触发截图。

---

## 14. 启动、托盘与权限

- 无主窗口常驻托盘；托盘菜单：
  - 截图
  - 按上次选区截图
  - 延迟截图（3/5/10 秒）
  - 设置…
  - 关闭所有贴图
  - 退出
- 全局热键注册失败时提示冲突，可进入设置修改。
- 开机启动：`HKCU\Software\Microsoft\Windows\CurrentVersion\Run` 写入当前 exe 路径；设置页可关闭。
- 不要求管理员权限；UAC 安全桌面/受保护内容无法捕获。
- 捕获应用自身窗口时排除本进程窗口。
- 声明 Per-Monitor V2 DPI 感知；处理显示器热插拔/分辨率变化。

---

## 15. 发布与签名

### 15.1 构建

```powershell
dotnet publish src\ShotMark.App\ShotMark.App.csproj `
  -c Release -r win-x64 --self-contained true `
  -p:PublishSingleFile=true `
  -p:IncludeNativeLibrariesForSelfExtract=true `
  -o publish\win-x64
```

- 确认 ONNX Runtime/OpenCvSharp 原生 DLL、PP-OCRv6 模型、llama-server 资源和许可证都进入发布目录。
- 单文件发布必须实机测试：首次启动解压、路径空格/中文、模型路径、进程启动。
- 备选：文件夹发布 + ZIP（更稳定），Inno Setup 安装器。

### 15.2 安装器

- Inno Setup：
  - 安装到 `%LOCALAPPDATA%\Programs\ShotMark` 或 `C:\Program Files\ShotMark`；
  - 创建开始菜单/桌面快捷方式（可选）；
  - 可选开机启动任务；
  - 卸载保留用户设置/模型（提供清理选项）。
- 可选 MSI（WiX）用于企业分发。
- Release assets：
  - `ShotMark-<version>-windows-x64.zip`
  - `ShotMark-<version>-windows-x64-setup.exe`
  - `SHA256SUMS.txt`
  - `ShotMark-<version>-LICENSES.zip`

### 15.3 签名

- 强烈建议购买代码签名证书（OV/EV）。
- 无签名时：
  - SmartScreen 会提示“Windows 已保护你的电脑”；
  - 发布说明必须写清“右键 → 属性 → 解除锁定”或“更多信息 → 仍要运行”的步骤；
  - 不要声称已通过 Windows 认证。

---

## 16. GitHub Actions 构建

在 `.github/workflows/windows-build.yml` 增加：

```yaml
name: Windows build

on:
  push:
    branches: [main]
    paths: ["windows/**", ".github/workflows/windows-build.yml"]
  workflow_dispatch:

jobs:
  build:
    runs-on: windows-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-dotnet@v4
        with:
          dotnet-version: "8.0.x"
      - run: dotnet restore windows/ShotMark.sln
      - run: dotnet build windows/ShotMark.sln -c Release --no-restore
      - run: dotnet test windows/tests/ShotMark.Core.Tests/ShotMark.Core.Tests.csproj -c Release --no-build
      - run: dotnet publish windows/src/ShotMark.App/ShotMark.App.csproj -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -o windows/publish
      - uses: actions/upload-artifact@v4
        with:
          name: ShotMark-windows-x64
          path: windows/publish/**
```

Release workflow 可以复用这个构建，再调用 `gh release upload` 或 `softprops/action-gh-release`。构建缓存建议缓存 NuGet 与模型资源，避免每次重新下载 30 MB。

---

## 17. 测试计划

### 17.1 自动化

- 标注几何、边界夹紧、撤销/重做单元测试。
- 滚动拼接：合成纵向/横向源图，验证输出逐像素一致。
- OCR 预处理尺寸/归一化/CTC 解码单元测试。
- 模型 SHA-256 校验测试。
- 设置序列化/默认值/损坏恢复测试。
- 翻译 prompt、目标语言映射、响应解析测试。
- 构建 CI 必须通过。

### 17.2 手工测试矩阵

| 项 | 必须验证 |
|---|---|
| Windows 10 21H2 / Windows 11 | 启动、托盘、截图 |
| 100% / 125% / 150% / 200% DPI | 覆盖层、光标、导出像素 |
| 单屏 / 双屏 / 不同缩放双屏 | 选区、窗口识别、坐标 |
| 全屏应用 / 最大化 / 普通窗口 | 覆盖层、窗口悬停 |
| 浏览器/微信/Office/终端/PDF | 截图、OCR、滚动 |
| 管理员权限目标窗口 | 自动滚动限制提示 |
| 截图时剪贴板已有图片 | 复制覆盖正确 |
| 中文路径/空格/OneDrive 路径 | 保存/模型下载 |
| 无网络 | OCR 可用；翻译模型未下载时提示 |
| 模型损坏/删除 | 校验失败提示、回退/重下 |
| 长时间运行 | 模型闲置卸载、llama-server 残留检查 |

### 17.3 OCR/翻译质量验收

- 准备 30–50 张真实截图：中文小字、数字、表格、URL、二维码、混合中英文。
- 对比 PP-OCRv6 与 Windows.Media.Ocr 的字符错误率、漏行率、数字/URL 保真。
- 翻译准备 30–50 条短文本，检查漏译、数字保真、术语一致性。
- 目标延迟：OCR 单图 130–500 ms；Hy-MT3 首次加载 1–3 s，短文本 0.7–2 s（取决于 CPU）。
- 记录 CPU/内存：翻译活跃约 2 GB；卸载后回落。

---

## 18. 里程碑

### M0：工程与 CI
- 建 `windows/`、WPF 项目、测试项目、GitHub Actions。
- 实现托盘、单实例、全局热键、空覆盖层。
- 产出可启动的 exe。

### M1：截图与基础标注
- 多屏捕获/覆盖层/选区/窗口悬停/DPI。
- 矩形、椭圆、箭头、画笔、文字、序号。
- 工具栏、悬停提示、复制/保存、撤销/重做。

### M2：完整标注与导出
- 荧光笔、标尺、马赛克、模糊、橡皮擦。
- 选中/移动/缩放/改样式、文字底色/字号、箭头风格。
- 分享美化、贴图、延迟截图、上次选区、颜色取样/放大镜。

### M3：OCR
- PP-OCRv6 det+rec 完整流水线、QR/条码、结果窗口、行选择/编辑/复制。
- 模型资源打包/校验、性能优化。

### M4：翻译
- Hy-MT3 下载/校验/llama-server 生命周期/loopback API/闲置卸载/翻译 UI。

### M5：滚动与完整发布
- 滚动截图/自动滚动/长图预览。
- 设置页全部项、开机启动、许可证/第三方声明。
- 单文件 exe、Inno Setup、GitHub Release、测试报告。

---

## 19. 验收标准

Windows 版达到以下条件才可发布：

- [ ] Windows 10 21H2/11 x64 可启动，无 .NET 运行时依赖（自包含）。
- [ ] 全局热键可注册、修改、冲突提示。
- [ ] 单屏/多屏、100–200% DPI 截图坐标正确，导出原分辨率。
- [ ] 选区、窗口悬停、调整大小、移动流畅。
- [ ] 全部标注工具可用；选中/移动/缩放/样式修改/撤销/重做/删除正常。
- [ ] 鼠标经过工具栏按钮立即显示提示，移出隐藏，点击不依赖。
- [ ] OCR 可识别中文/英文/数字/URL/二维码，结果可选择/编辑/复制。
- [ ] 翻译模型可下载、校验、加载、空闲卸载；翻译不联网（下载除外）。
- [ ] 滚动截图纵向/横向拼接正确，停止条件有效。
- [ ] 保存/复制/美化/贴图正常；PNG 像素清晰。
- [ ] 设置持久化、开机启动、托盘菜单、退出清理子进程。
- [ ] 许可证/第三方声明随安装包分发。
- [ ] 安全扫描无敏感信息/凭据；模型不进入源码仓库。

---

## 20. 风险与对策

| 风险 | 影响 | 对策 |
|---|---|---|
| WPF 全屏透明覆盖层在部分显卡/远程桌面失效 | 截图 UI 不可用 | 提供 DWM/GDI 回退；实机多环境测试 |
| 多屏不同 DPI 坐标错位 | 选区/导出错误 | 统一使用物理像素 + PerMonitorV2；逐屏映射；DPI 测试 |
| PP-OCRv6 检测后处理复杂 | OCR 漏框/错位 | 直接对照 RapidOCR 3.10.0 源码；先固定测试集评估 |
| 模型/运行时体积大 | 安装包大、启动慢 | 模型外置；按需下载；单文件发布验证 |
| CPU 翻译慢 | 体验差 | Q4 模型；线程调优；可选 GPU/NVIDIA 构建；显示进度 |
| 子进程残留 | 内存占用/端口占用 | 退出终止；启动时清理旧进程；watchdog |
| 无代码签名证书 | SmartScreen 拦截 | 购买证书；发布说明写清临时打开方式 |
| 受保护/UAC 窗口无法捕获或自动滚动 | 功能限制 | UI 明确提示；不绕过系统保护 |
| 模型许可证/再分发 | 合规风险 | 随包附带许可证、第三方声明；模型仓库外置 |
| 日志泄露敏感内容 | 隐私风险 | 默认不记录截图/OCR/翻译内容；日志仅错误与状态 |

---

## 21. 许可证与合规

- ShotMark 原代码：MIT License。
- 第三方运行时：
  - ONNX Runtime：MIT
  - OpenCvSharp / OpenCV：Apache-2.0 / OpenCV 许可证（以实际 NuGet 为准）
  - ZXing.Net：Apache-2.0
  - llama.cpp / ggml：MIT
  - PP-OCRv6 权重：Apache-2.0（百度/PaddleOCR，RapidAI 分发）
  - Hy-MT3 模型：Apache-2.0（腾讯混元）
- 发布物必须包含：
  - `THIRD_PARTY_NOTICES.md`
  - `LICENSES/`
  - 模型来源、版本、SHA-256
- 仓库不提交模型权重、预编译运行时、用户设置、日志、`.env`、证书私钥或访问令牌。
- 不要把 API Key、TCC/权限数据或用户截图上传到任何服务。
- 若使用 NVIDIA CUDA 构建 llama.cpp，请确认 CUDA 运行时再分发条款。
- 文档不构成法律意见；正式分发前请按实际依赖版本复核许可证。

---

## 22. 交付物清单

Windows 开发者最终应交付：

1. `windows/` 完整源码和 `.sln`。
2. 可复现的 `dotnet build` / `dotnet publish`。
3. 自动化测试和 GitHub Actions Windows 构建。
4. `ShotMark-<version>-windows-x64.zip`。
5. `ShotMark-<version>-windows-x64-setup.exe`（Inno Setup）。
6. `SHA256SUMS.txt`。
7. `ShotMark-<version>-LICENSES.zip`。
8. 本方案书对应的 `WINDOWS_TEST_REPORT.md`（Windows 实机结果）。
9. 用户使用说明（中文 + 英文）。

---

## 23. 参考实现映射（macOS → Windows）

| macOS 文件/能力 | Windows 对应建议 |
|---|---|
| `OverlayView.swift` | `OverlayWindow` + `SelectionCanvas` + `AnnotationLayer` |
| `EditorToolbarView.swift` | WPF `ToolbarView` + 自定义 ToolTip |
| `ScreenshotSession.swift` | `ScreenshotSessionService` |
| `CaptureModels.swift` | `DisplayInfo` / `CaptureFrame` / DPI 映射 |
| `ScreenCaptureService.swift` | `WindowsScreenCaptureService` + GDI/WGC |
| `Annotation.swift` / `AnnotationRenderer.swift` | `Core.Annotations` + WPF DrawingVisual 渲染 |
| `ScrollStitcher.swift` | `ScrollStitcher` + OpenCvSharp 图像匹配 |
| `ScrollingScreenshotController.swift` | `ScrollCaptureService` + SendInput |
| `OCRService.swift` / `PPOCRService.swift` | `PpOcrService`（det+rec） |
| `PPOCREngine.swift` / `OCRCore` | C# ONNX Runtime + OpenCvSharp |
| `LocalTranslationService.swift` | `HyMtTranslationService` + llama-server.exe |
| `SettingsView.swift` | WPF `SettingsWindow` |
| `ExportBeautifier.swift` | WPF `BeautifyRenderer` |
| `PinnedScreenshotManager.swift` | `PinnedWindowManager` |

---

## 24. 交付前检查清单

- [ ] 模型和二进制目录不包含在源码 Git 历史中。
- [ ] 所有第三方许可证/版权声明齐全。
- [ ] Release assets 有 SHA-256。
- [ ] 单文件 exe 在干净 Windows 虚拟机上测试通过。
- [ ] 首次启动引导权限/模型下载说明完整。
- [ ] 卸载不删除用户主动保存的截图；模型/设置删除可选。
- [ ] README 中英文同步更新。
- [ ] 不宣称“已公证/已微软签名”，除非实际完成代码签名。
- [ ] 记录 Windows 测试报告和已知限制。

---

本文作为 Windows 移植的完整开发基线；具体实现中如与当前 macOS 0.9.3 行为冲突，以本方案和 Windows 平台最佳实践为准。
