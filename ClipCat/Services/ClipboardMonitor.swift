import AppKit
import SwiftData
import Foundation

@MainActor
final class ClipboardMonitor {
    private var timer: Timer?
    private var lastChangeCount: Int
    private let modelContainer: ModelContainer

    static let maxEntries = 500
    static let maxImageSize = 5 * 1024 * 1024 // 5 MB

    init(modelContainer: ModelContainer) {
        self.modelContainer = modelContainer
        self.lastChangeCount = NSPasteboard.general.changeCount
    }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.checkClipboard()
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func checkClipboard() {
        let pasteboard = NSPasteboard.general
        guard pasteboard.changeCount != lastChangeCount else { return }
        lastChangeCount = pasteboard.changeCount

        // Skip concealed types (passwords etc.)
        if let types = pasteboard.types,
           types.contains(NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")) {
            return
        }

        let sourceApp = NSWorkspace.shared.frontmostApplication?.localizedName

        // --- Image detection (must precede text) ---
        // 1. Raw image data on pasteboard (screenshot, browser copy)
        let imageTypes: [NSPasteboard.PasteboardType] = [.tiff, NSPasteboard.PasteboardType("public.png"), NSPasteboard.PasteboardType("public.jpeg")]
        for type in imageTypes {
            if let data = pasteboard.data(forType: type),
               !data.isEmpty,
               data.count <= Self.maxImageSize,
               let image = NSImage(data: data),
               let jpegData = image.jpegData {
                insertImage(jpegData, sourceApp: sourceApp)
                return
            }
        }

        // 2. File URL pointing to an image file (Finder copy)
        if let urlData = pasteboard.data(forType: .fileURL),
           let url = URL(dataRepresentation: urlData, relativeTo: nil) {
            let path = url.path
            if isImageFile(path),
               let data = try? Data(contentsOf: url),
               data.count <= Self.maxImageSize,
               let image = NSImage(data: data),
               let jpegData = image.jpegData {
                insertImage(jpegData, sourceApp: sourceApp)
                return
            }
            // Non-image file → store path as text
            insertOrUpdateText(path, sourceApp: sourceApp)
            return
        }

        // --- Text detection ---
        if let text = pasteboard.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            insertOrUpdateText(text, sourceApp: sourceApp)
            return
        }
    }

    private func insertOrUpdateText(_ text: String, sourceApp: String?) {
        let context = ModelContext(modelContainer)

        // Deduplicate: if same text exists, remove old and re-insert at top
        let descriptor = FetchDescriptor<ClipboardEntry>(
            predicate: #Predicate { $0.textContent == text && $0.pinned == false }
        )
        if let existing = try? context.fetch(descriptor).first {
            context.delete(existing)
        }

        let entry = ClipboardEntry(textContent: text, sourceApp: sourceApp)
        context.insert(entry)
        try? context.save()

        trimHistory(context: context)
    }

    private func insertImage(_ jpegData: Data, sourceApp: String?) {
        let context = ModelContext(modelContainer)
        let entry = ClipboardEntry(imageData: jpegData, sourceApp: sourceApp)
        context.insert(entry)
        try? context.save()

        trimHistory(context: context)
    }

    private func isImageFile(_ path: String) -> Bool {
        let exts: Set<String> = ["png", "jpg", "jpeg", "tiff", "tif", "gif", "bmp", "heic", "webp", "svg"]
        let ext = (path as NSString).pathExtension.lowercased()
        return exts.contains(ext)
    }

    private func trimHistory(context: ModelContext) {
        let count = (try? context.fetchCount(FetchDescriptor<ClipboardEntry>())) ?? 0
        guard count > Self.maxEntries else { return }

        // Delete oldest non-pinned entries
        var descriptor = FetchDescriptor<ClipboardEntry>(
            predicate: #Predicate { $0.pinned == false },
            sortBy: [SortDescriptor(\.timestamp, order: .forward)]
        )
        descriptor.fetchLimit = count - Self.maxEntries

        if let old = try? context.fetch(descriptor) {
            old.forEach { context.delete($0) }
            try? context.save()
        }
    }
}
