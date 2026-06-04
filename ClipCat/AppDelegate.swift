import SwiftUI
import SwiftData


@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem!
    var popover: NSPopover!
    var hotkeyManager: HotkeyManager!
    var clipboardMonitor: ClipboardMonitor!
    let appState = AppState()

    private(set) var modelContainer: ModelContainer!
    private var settingsWindow: NSWindow?
    private var selectionOverlay: ScreenSelectionOverlay?

    /// 独立浮动面板，用于全局热键时在鼠标位置显示历史列表
    /// 使用 .nonactivatingPanel 保证面板打开时不抢走前台 app 的焦点
    /// （参考 Maccy 的 FloatingPanel 实现）
    private var floatingPanel: NSPanel?

    /// 面板打开时记住的前台 app，用于粘贴后恢复焦点
    private var previousFrontmostApp: NSRunningApplication?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // SwiftData container
        do {
            let schema = Schema([ClipboardEntry.self])
            modelContainer = try ModelContainer(for: schema)
        } catch {
            fatalError("Failed to create ModelContainer: \(error)")
        }

        // Initialize hotkey storage (loads from UserDefaults)
        _ = HotkeyStorage.shared

        // Status bar item
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "clipboard", accessibilityDescription: "ClipCat")
            button.action = #selector(togglePopover)
            button.target = self
        }

        // Popover with SwiftUI content (状态栏点击使用)
        let contentView = HistoryListView()
            .environment(appState)
            .modelContainer(modelContainer)

        popover = NSPopover()
        popover.contentSize = NSSize(width: 640, height: 540)
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: contentView)

        // Wire actions
        appState.pasteAction = { [weak self] entry in
            self?.handlePaste(entry)
        }
        appState.ocrAction = { [weak self] entry in
            self?.handleOCR(entry)
        }
        appState.toggleAction = { [weak self] in
            self?.togglePopoverFromStatusItem()
        }
        appState.reloadHotkeysAction = { [weak self] in
            self?.reloadHotkeys()
        }
        appState.ocrScreenAction = { [weak self] in
            self?.handleOCRScreen()
        }
        appState.openSettingsAction = { [weak self] in
            self?.openSettings()
        }
        appState.closeAction = { [weak self] in
            self?.closeFloatingPanel()
            if self?.popover.isShown == true {
                self?.popover.performClose(nil)
            }
        }

        // Global hotkeys
        hotkeyManager = HotkeyManager(
            toggleCallback: { [weak self] in
                Task { @MainActor in self?.toggleFloatingPanel() }
            },
            ocrCallback: { [weak self] in
                Task { @MainActor in self?.handleOCRScreen() }
            }
        )

        // Start clipboard monitoring
        clipboardMonitor = ClipboardMonitor(modelContainer: modelContainer)
        clipboardMonitor.start()
    }

    // MARK: - Popover

    /// 点击状态栏图标时，从状态栏按钮弹出
    @objc func togglePopoverFromStatusItem() {
        if popover.isShown {
            popover.performClose(nil)
        } else if let button = statusItem.button {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    // MARK: - Floating Panel (全局热键)

    /// 全局热键触发时，在鼠标位置弹出/关闭浮动面板
    private func toggleFloatingPanel() {
        if let panel = floatingPanel, panel.isVisible {
            closeFloatingPanel()
            return
        }

        // 关闭可能打开的 popover
        if popover.isShown {
            popover.performClose(nil)
        }

        // ★ 在面板打开前记住当前前台 app
        previousFrontmostApp = NSWorkspace.shared.frontmostApplication
        print("[PasteDebug] Saved previousFrontmostApp: \(previousFrontmostApp?.localizedName ?? "nil")")

        // 创建浮动面板
        // .nonactivatingPanel 是关键：面板打开时不会激活 ClipCat app
        // 这样前台 app 保持焦点，粘贴时 Cmd+V 直接发给它
        let panel = NonActivatingPanel(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 540),
            styleMask: [.nonactivatingPanel, .titled, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear

        // SwiftUI 内容（独立的 modelContext）
        let historyView = HistoryListView()
            .environment(appState)
            .modelContainer(modelContainer)
        panel.contentView = NSHostingView(rootView: historyView)

        // 定位到鼠标位置
        let mouse = NSEvent.mouseLocation
        let size = panel.frame.size
        // 确保不超出屏幕
        let screenFrame = NSScreen.screens.map { $0.visibleFrame }.reduce(NSRect.zero) { $0.union($1) }
        // 左上角对齐鼠标位置，向右下方展开
        var originX = mouse.x
        var originY = mouse.y - size.height
        // 右边界超出时翻转到左侧
        if originX + size.width > screenFrame.maxX { originX = mouse.x - size.width }
        // 下边界
        if originY < screenFrame.minY { originY = screenFrame.minY }
        // 左边界
        if originX < screenFrame.minX { originX = screenFrame.minX }
        // 下边界
        if originY < screenFrame.minY { originY = screenFrame.minY }

        panel.setFrameOrigin(NSPoint(x: originX, y: originY))

        // 不调用 NSApp.activate()！
        // .nonactivatingPanel + makeKey 让面板显示但不抢焦点
        // SwiftUI 按钮点击正常工作（canBecomeKey=true）
        // 键盘事件通过 NSEvent local monitor 转发给 SwiftUI
        panel.orderFrontRegardless()
        panel.makeKey()

        // 启动键盘事件监听
        installKeyboardMonitor()

        self.floatingPanel = panel

        // 安装全局事件监听：点击面板外部时关闭
        installFloatingPanelMonitor()
    }

    /// 关闭浮动面板
    /// 使用 close() 而非 orderOut()，因为 close() 会触发 macOS 的焦点恢复机制
    private func closeFloatingPanel() {
        if let panel = floatingPanel {
            panel.close()
        }
        floatingPanel = nil
        previousFrontmostApp = nil
        removeFloatingPanelMonitor()
        removeKeyboardMonitor()
    }

    // MARK: - Floating Panel 点击外部关闭

    private var eventMonitor: Any?

    private func installFloatingPanelMonitor() {
        removeFloatingPanelMonitor()
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            Task { @MainActor in
                guard let self, let panel = self.floatingPanel, panel.isVisible else { return }
                let _ = event.locationInWindow
                let globalLocation = NSEvent.mouseLocation
                // 如果点击不在面板内，关闭面板
                if !panel.frame.contains(globalLocation) {
                    self.closeFloatingPanel()
                }
            }
        }
    }

    private func removeFloatingPanelMonitor() {
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
    }

    // MARK: - Keyboard Monitor（拦截键盘事件并转发 action）

    private var keyboardMonitor: Any?
    /// SwiftUI 在 .nonactivatingPanel 下 .onKeyPress 不工作
    /// 用 NSEvent local monitor 拦截键盘操作，直接调用 appState action
    private func installKeyboardMonitor() {
        removeKeyboardMonitor()
        keyboardMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let panel = self.floatingPanel, panel.isVisible, panel.isKeyWindow else { return event }

            let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

            // Escape → 关闭面板
            if event.keyCode == 0x35 { // Escape
                self.closeFloatingPanel()
                return nil
            }

            // Return / Enter → 选中并粘贴
            if event.keyCode == 0x24 || event.keyCode == 0x4C { // Return / Enter
                self.appState.pasteSelectedEntry()
                return nil
            }

            // ↑ 上箭头
            if event.keyCode == 0x7E {
                self.appState.moveSelection(offset: -1)
                return nil
            }

            // ↓ 下箭头
            if event.keyCode == 0x7D {
                self.appState.moveSelection(offset: +1)
                return nil
            }

            // ⌥⌫ 删除
            if event.keyCode == 0x33 && modifiers.contains(.option) {
                self.appState.deleteSelectedEntry()
                return nil
            }

            // 数字键 1-9（无修饰符时快速复制）
            if modifiers.isEmpty || modifiers == .shift {
                if let char = event.characters, let num = Int(char), num >= 1, num <= 9 {
                    self.appState.copyEntryAtIndex(num - 1)
                    self.closeFloatingPanel()
                    return nil
                }
            }

            return event
        }
    }

    private func removeKeyboardMonitor() {
        if let monitor = keyboardMonitor {
            NSEvent.removeMonitor(monitor)
            keyboardMonitor = nil
        }
    }

    /// 保留兼容入口
    @objc func togglePopover() {
        togglePopoverFromStatusItem()
    }

    // MARK: - Settings Window

    private func openSettings() {
        if let window = settingsWindow {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let settingsView = SettingsView()
            .environment(appState)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 260),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "ClipCat 设置"
        window.contentView = NSHostingView(rootView: settingsView)
        window.center()
        window.isReleasedWhenClosed = false
        window.delegate = self
        settingsWindow = window

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: - Reload Hotkeys

    private func reloadHotkeys() {
        hotkeyManager.registerAll()
    }

    // MARK: - Paste

    private func handlePaste(_ entry: ClipboardEntry) {
        // ★ 与 Maccy 对齐：先关闭面板 → 写剪贴板 → 立即模拟 Cmd+V
        // NSPanel.close() 会自动把焦点还给前台 app，无需手动 activate
        // 不做任何延迟，同步执行 paste

        // 0. 先保存原剪贴板（在写入前保存）
        let savedClipboard = PasteService.saveClipboard()

        // 1. 关闭面板（close 会让 macOS 自动恢复前台 app 焦点）
        closeFloatingPanel()
        popover.performClose(nil)

        // 2. 写入剪贴板
        PasteService.writeEntry(entry)

        // 3. 立即模拟 Cmd+V（无需延迟，面板已关闭，焦点已回前台 app）
        PasteService.simulatePaste()

        // 4. 延迟恢复原剪贴板（等前台 app 读取完）
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            PasteService.restoreClipboard(savedClipboard)
        }
    }

    // MARK: - OCR (from history entry)

    private func handleOCR(_ entry: ClipboardEntry) {
        guard entry.contentType == .image, let imageData = entry.imageData else { return }

        guard let text = OCRService.recognize(imageData: imageData) else { return }

        let entryID = entry.id
        let context = ModelContext(modelContainer)
        if let storedEntry = try? context.fetch(
            FetchDescriptor<ClipboardEntry>(
                predicate: #Predicate<ClipboardEntry> { $0.id == entryID }
            )
        ).first {
            storedEntry.ocrText = text
            try? context.save()
        }

        PasteService.copyToClipboard(text: text)
    }

    // MARK: - OCR Screen Selection (global hotkey)

    private func handleOCRScreen() {
        // Close popover and floating panel if open
        closeFloatingPanel()
        if popover.isShown {
            popover.performClose(nil)
        }

        let overlay = ScreenSelectionOverlay(
            onSelected: { [weak self] croppedImage in
                self?.processOCRSelection(croppedImage)
            },
            onCancelled: { [weak self] in
                self?.selectionOverlay = nil
            }
        )
        self.selectionOverlay = overlay

        overlay.show()
    }

    private func processOCRSelection(_ image: CGImage) {
        selectionOverlay = nil

        guard let text = OCRService.recognize(cgImage: image) else {
            print("OCR: no text recognized")
            flashStatusBarIcon(success: false)
            return
        }

        PasteService.copyToClipboard(text: text)
        flashStatusBarIcon(success: true)
    }

    private func flashStatusBarIcon(success: Bool) {
        guard let button = statusItem.button else { return }
        let original = button.image
        let newName = success ? "checkmark.circle" : "xmark.circle"
        let tint = success ? NSColor.green : NSColor.red
        button.image = NSImage(systemSymbolName: newName, accessibilityDescription: nil)
        button.contentTintColor = tint
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            button.image = original
            button.contentTintColor = nil
        }
    }

    // MARK: - Dock reactivation

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        togglePopoverFromStatusItem()
        return true
    }
}

// MARK: - NSWindowDelegate

extension AppDelegate: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        if let window = notification.object as? NSWindow, window == settingsWindow {
            settingsWindow = nil
        }
    }
}
