# ClipCat

macOS 菜单栏剪贴板管理器。全局热键 ⌘⇧V 唤出历史列表，支持文本/图片/文件剪贴板内容，OCR 文字识别，截屏选区取词。

## 技术栈

- Swift 6.2 / SwiftUI / SwiftData
- macOS 15+ (Sequoia)，仅 arm64
- 菜单栏常驻（LSUIElement），无 Dock 图标
- 无沙盒（`com.apple.security.app-sandbox: false`）
- 系统依赖：Accessibility（全局热键 + 模拟粘贴）、ScreenCaptureKit（截屏选区）

## 构建

```bash
swift build -c release          # 编译
./build_app.sh                  # 打包 .app → .build/ClipCat.app
open .build/ClipCat.app         # 运行
```

首次运行需在 **系统设置 → 隐私与安全性 → 辅助功能** 中授权。

## 架构

```
ClipCat/
├── ClipCatApp.swift            # App 入口，SwiftData 容器
├── AppDelegate.swift           # 菜单栏构建、全局状态协调、Popover 控制
├── Models/
│   ├── AppState.swift          # 运行时状态（搜索文本、选中项等）
│   ├── ClipboardEntry.swift    # SwiftData 模型（文本/图片/文件）
│   └── HotkeyStorage.swift     # 快捷键持久化（UserDefaults Codable）
├── Services/
│   ├── ClipboardMonitor.swift  # 剪贴板轮询监听，去重，写入 SwiftData
│   ├── PasteService.swift      # CGEvent 模拟 Cmd+V 粘贴
│   ├── HotkeyManager.swift     # Carbon 热键注册/回调
│   ├── OCRService.swift        # Vision 框架文字识别
│   └── ScreenSelectionOverlay.swift  # ScreenCaptureKit 截屏选区
└── Views/
    ├── HistoryListView.swift   # 主列表（搜索、上下文菜单、固定）
    ├── HistoryRowView.swift    # 单行（缩略图、内容预览、来源 app 图标）
    └── SettingsView.swift      # 设置面板（快捷键、容量上限、开机启动）
```

单 executable target，无外部 SPM 依赖。

## 硬规则

- **纯 Swift**。不引入其他语言或运行时（Python、Node、Shell 脚本仅限 build_app.sh）。
- **无外部依赖**。只用 Apple 系统框架（SwiftUI、SwiftData、Carbon、Vision、ScreenCaptureKit、CoreGraphics）。
- **系统权限变更要同步**。涉及 Accessibility、ScreenCapture、文件访问等权限改动时，更新本文档对应说明。
- **LSUIElement 不可改**。必须保持菜单栏形态，不添加 Dock 图标和主窗口。
- **不生成 Xcode project**。用 `swift build` + `build_app.sh` 构建。
- **UI 文案用中文**。用户可见字符串保持中文。
