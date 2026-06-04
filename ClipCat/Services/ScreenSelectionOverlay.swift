import AppKit

/// 截屏选区工具：调用系统 `/usr/sbin/screencapture -i` 让用户框选屏幕区域，
/// 返回选区的 CGImage。比自定义 ScreenCaptureKit overlay 更稳定可靠。
@MainActor
final class ScreenSelectionOverlay {

    let onSelected: (CGImage) -> Void
    let onCancelled: () -> Void

    init(onSelected: @escaping (CGImage) -> Void, onCancelled: @escaping () -> Void) {
        self.onSelected = onSelected
        self.onCancelled = onCancelled
    }

    /// 显示系统截屏选区 UI，用户框选后回调 onSelected，按 Esc 取消回调 onCancelled。
    func show() {
        let tempPath = randomPngPath()

        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        task.arguments = ["-i", "-x", tempPath]

        do {
            try task.run()
            task.waitUntilExit()
        } catch {
            print("screencapture launch failed: \(error)")
            onCancelled()
            return
        }

        // 用户按 Esc 取消时 exit code 为 1 或文件不存在
        guard task.terminationStatus == 0 else {
            onCancelled()
            return
        }

        guard let imgData = try? Data(contentsOf: URL(fileURLWithPath: tempPath)),
              let image = NSImage(data: imgData),
              var proposedRect = Optional<NSRect>(NSRect.zero),
              let cgImage = image.cgImage(forProposedRect: &proposedRect, context: nil, hints: nil)
        else {
            // 清理临时文件
            try? FileManager.default.removeItem(atPath: tempPath)
            onCancelled()
            return
        }

        // 清理临时文件
        try? FileManager.default.removeItem(atPath: tempPath)

        // 检查选区是否太小（几乎没有选区）
        guard cgImage.width > 10 && cgImage.height > 10 else {
            onCancelled()
            return
        }

        onSelected(cgImage)
    }

    private func randomPngPath() -> String {
        let tempDir = NSTemporaryDirectory()
        let uuid = UUID().uuidString
        return "\(tempDir)/clipcat_ocr_\(uuid).png"
    }
}
