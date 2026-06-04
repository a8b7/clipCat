import SwiftUI
import SwiftData

// MARK: - Clipboard Content Type

enum ClipboardContentType: String, Codable {
    case text
    case image
}

// MARK: - ClipboardEntry

@Model
final class ClipboardEntry {
    var id: UUID
    var contentType: ClipboardContentType
    var textContent: String?
    var imageData: Data?
    var ocrText: String?
    var timestamp: Date
    var sourceApp: String?
    var pinned: Bool

    init(textContent: String, sourceApp: String? = nil) {
        self.id = UUID()
        self.contentType = .text
        self.textContent = textContent
        self.timestamp = Date()
        self.sourceApp = sourceApp
        self.pinned = false
    }

    init(imageData: Data, sourceApp: String? = nil) {
        self.id = UUID()
        self.contentType = .image
        self.imageData = imageData
        self.timestamp = Date()
        self.sourceApp = sourceApp
        self.pinned = false
    }
}
