import SwiftUI

struct HistoryRowView: View {
    let entry: ClipboardEntry
    let isHovered: Bool
    var shortcutIndex: Int? = nil

    @State private var thumbnail: NSImage?

    var body: some View {
        HStack(spacing: 10) {
            // 快捷键标签（前 9 条）
            if let idx = shortcutIndex {
                Text("\(idx)")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .frame(width: 14)
            }

            // Icon / thumbnail
            iconView
                .frame(width: 32, height: 32)
                .clipShape(RoundedRectangle(cornerRadius: 6))

            // Content
            VStack(alignment: .leading, spacing: 2) {
                contentView
                HStack(spacing: 4) {
                    if let source = entry.sourceApp {
                        Text(source)
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                    }
                    Spacer()
                    Text(entry.timestamp, style: .relative)
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                    if entry.pinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 8))
                            .foregroundStyle(.orange)
                    }
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isHovered ? Color.accentColor.opacity(0.1) : Color.clear)
        )
        .contentShape(Rectangle())
        .onAppear {
            loadImageThumbnail()
        }
    }

    // MARK: - Subviews

    @ViewBuilder
    private var iconView: some View {
        switch entry.contentType {
        case .text:
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.accentColor.opacity(0.1))
                Image(systemName: "doc.text")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
            }
        case .image:
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.orange.opacity(0.1))
                    Image(systemName: "photo")
                        .font(.system(size: 14))
                        .foregroundStyle(.orange)
                }
            }
        }
    }

    @ViewBuilder
    private var contentView: some View {
        switch entry.contentType {
        case .text:
            Text(entry.textContent ?? "")
                .font(.system(size: 12))
                .lineLimit(2)
                .foregroundStyle(.primary)
        case .image:
            if let ocr = entry.ocrText {
                HStack(spacing: 4) {
                    Image(systemName: "doc.text.viewfinder")
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                    Text(ocr)
                        .font(.system(size: 12))
                        .lineLimit(2)
                        .foregroundStyle(.primary)
                }
            } else {
                Text("图片")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Helpers

    private func loadImageThumbnail() {
        guard entry.contentType == .image, let imageData = entry.imageData else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let image = NSImage(data: imageData)
            let size: CGFloat = 64
            let resized = image?.resized(to: NSSize(width: size, height: size))
            DispatchQueue.main.async {
                self.thumbnail = resized
            }
        }
    }
}

// MARK: - NSImage resize

extension NSImage {
    func resized(to size: NSSize) -> NSImage? {
        let newImage = NSImage(size: size)
        newImage.lockFocus()
        self.draw(in: NSRect(origin: .zero, size: size),
                  from: NSRect(origin: .zero, size: self.size),
                  operation: .copy,
                  fraction: 1.0)
        newImage.unlockFocus()
        return newImage
    }
}
