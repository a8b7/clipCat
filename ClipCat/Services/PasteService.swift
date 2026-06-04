import AppKit
import CoreGraphics

enum PasteService {

    // MARK: - Clipboard I/O

    /// Write text to the system clipboard.
    static func copyToClipboard(text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    /// Write image to the system clipboard.
    static func copyToClipboard(image: NSImage) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([image])
    }

    // MARK: - Clipboard Save / Restore

    /// 保存当前剪贴板全部内容（用于粘贴后恢复）
    static func saveClipboard() -> [(NSPasteboard.PasteboardType, Data)] {
        let pb = NSPasteboard.general
        var items: [(NSPasteboard.PasteboardType, Data)] = []
        for type in pb.types ?? [] {
            if let data = pb.data(forType: type) {
                items.append((type, data))
            }
        }
        return items
    }

    /// 恢复之前保存的剪贴板内容
    static func restoreClipboard(_ saved: [(NSPasteboard.PasteboardType, Data)]) {
        let pb = NSPasteboard.general
        pb.clearContents()
        for (type, data) in saved {
            pb.setData(data, forType: type)
        }
    }

    // MARK: - Write Entry to Clipboard (without paste)

    /// 将条目内容写入剪贴板（不模拟粘贴）
    static func writeEntry(_ entry: ClipboardEntry) {
        if entry.contentType == .text, let text = entry.textContent {
            copyToClipboard(text: text)
        } else if entry.contentType == .image, let imageData = entry.imageData {
            if let image = NSImage(data: imageData) {
                copyToClipboard(image: image)
            }
        }
    }

    // MARK: - Simulate Paste

    /// Simulate Cmd+V keystroke to paste into the frontmost app.
    /// 与 Maccy Clipboard.paste() 实现一致：
    /// - .combinedSessionState + .cgSessionEventTap
    /// - 0x000008 标记区分左右 Cmd 键
    /// - 无延迟，同步执行
    static func simulatePaste() {
        guard let source = CGEventSource(stateID: .combinedSessionState) else {
            print("[PasteService] ERROR: failed to create CGEventSource")
            return
        }

        // 抑制本地键盘事件，避免干扰
        source.setLocalEventsFilterDuringSuppressionState(
            [.permitLocalMouseEvents, .permitSystemDefinedEvents],
            state: .eventSuppressionStateSuppressionInterval
        )

        let vKey: CGKeyCode = 0x09  // V key

        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: true) else {
            print("[PasteService] ERROR: failed to create keyDown event")
            return
        }
        guard let keyUp = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: false) else {
            print("[PasteService] ERROR: failed to create keyUp event")
            return
        }

        // 0x000008 标记区分左右 Cmd 键（与 Maccy / Flycut 一致）
        let cmdFlag = CGEventFlags(rawValue: UInt64(CGEventFlags.maskCommand.rawValue) | 0x000008)
        keyDown.flags = cmdFlag
        keyUp.flags = cmdFlag

        keyDown.post(tap: .cgSessionEventTap)
        keyUp.post(tap: .cgSessionEventTap)
    }

    // MARK: - Paste Entry (save clipboard → write → paste → restore)

    /// Copy entry to clipboard and simulate paste, restoring original clipboard afterwards.
    /// 用于非面板场景（如 popover 点击）
    static func pasteEntry(_ entry: ClipboardEntry) {
        // 1. 保存用户原有剪贴板内容
        let savedClipboard = saveClipboard()

        // 2. 写入选中条目
        writeEntry(entry)

        // 3. 模拟 Cmd+V
        simulatePaste()

        // 4. 延迟恢复原剪贴板内容（等 Cmd+V 完成读取）
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            restoreClipboard(savedClipboard)
        }
    }
}
