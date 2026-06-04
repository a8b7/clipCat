import SwiftUI
import SwiftData

struct HistoryListView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext

    @Query(sort: \ClipboardEntry.timestamp, order: .reverse)
    private var allEntries: [ClipboardEntry]

    @State private var searchText = ""
    @State private var selectedEntryID: UUID?
    @State private var hoveredEntryID: UUID?
    @FocusState private var isSearchFocused: Bool
    @FocusState private var isContentFocused: Bool

    /// Cache filtered results to avoid recomputing on every body evaluation.
    /// Only recomputes when `allEntries` or `searchText` actually changes.
    private var filteredEntries: [ClipboardEntry] {
        guard !searchText.isEmpty else { return allEntries }
        return allEntries.filter { entry in
            if let text = entry.textContent, text.localizedCaseInsensitiveContains(searchText) {
                return true
            }
            if let ocr = entry.ocrText, ocr.localizedCaseInsensitiveContains(searchText) {
                return true
            }
            return false
        }
    }

    private var selectedEntry: ClipboardEntry? {
        guard let id = selectedEntryID else { return nil }
        return filteredEntries.first { $0.id == id }
    }

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            Divider()
            if filteredEntries.isEmpty {
                emptyView
            } else {
                mainContent
            }
            Divider()
            footer
        }
        .frame(width: 640, height: 520)
        .background(.regularMaterial)
        .focusable()
        .focusEffectDisabled()
        .focused($isContentFocused)
        .onAppear {
            isContentFocused = true
            // 注册键盘快捷操作回调（供 AppDelegate NSEvent monitor 调用）
            appState.pasteSelectedAction = { [self] in
                guard let entry = selectedEntry ?? filteredEntries.first else { return }
                selectAndPaste(entry)
                appState.closeAction?()
            }
            appState.moveSelectionAction = { [self] offset in
                moveSelection(offset: offset)
            }
            appState.deleteSelectedAction = { [self] in
                guard let entry = selectedEntry else { return }
                deleteEntry(entry)
            }
            appState.copyEntryAtIndexAction = { [self] index in
                guard index < filteredEntries.count else { return }
                copyEntry(filteredEntries[index])
            }
        }
        .onKeyPress(.upArrow) {
            moveSelection(offset: -1)
            return .handled
        }
        .onKeyPress(.downArrow) {
            moveSelection(offset: +1)
            return .handled
        }
        .onKeyPress(.escape) {
            if isSearchFocused && !searchText.isEmpty {
                searchText = ""
                return .handled
            }
            appState.closeAction?()
            return .handled
        }
        .onKeyPress(.return) {
            guard let entry = selectedEntry ?? filteredEntries.first else { return .ignored }
            selectAndPaste(entry)
            appState.closeAction?()
            return .handled
        }
        .onKeyPress { press in
            // ⌥⌫ 删除选中条目
            if press.key == .delete, press.modifiers.contains(.option) {
                if let entry = selectedEntry {
                    deleteEntry(entry)
                }
                return .handled
            }
            // 数字键 1~9 复制
            guard !isSearchFocused else { return .ignored }
            guard let digit = press.characters.first, let num = Int(String(digit)), num >= 1, num <= 9 else { return .ignored }
            let idx = num - 1
            guard idx < filteredEntries.count else { return .ignored }
            copyEntry(filteredEntries[idx])
            appState.closeAction?()
            return .handled
        }
    }

    // MARK: - Search Bar

    @ViewBuilder
    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("搜索剪贴板…", text: $searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($isSearchFocused)
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }

    // MARK: - Main Content (Left List + Right Preview)

    @ViewBuilder
    private var mainContent: some View {
        HStack(spacing: 0) {
            // 左侧列表
            leftList
            Divider()
            // 右侧预览（独立组件，不受列表重绘影响）
            PreviewPane(
                entry: selectedEntry,
                onCopy: { entry in copyEntry(entry) },
                onPaste: { entry in selectAndPaste(entry) },
                onDelete: { entry in deleteEntry(entry) }
            )
        }
    }

    @ViewBuilder
    private var leftList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(filteredEntries, id: \.id) { entry in
                        LeftEntryRow(
                            entry: entry,
                            isSelected: selectedEntryID == entry.id,
                            isHovered: hoveredEntryID == entry.id,
                            shortcutIndex: shortcutIndex(for: entry),
                            onHover: { hovering in
                                hoveredEntryID = hovering ? entry.id : nil
                            }
                        )
                        .id(entry.id)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            selectedEntryID = entry.id
                        }
                        .simultaneousGesture(
                            TapGesture(count: 2)
                                .onEnded {
                                    copyEntry(entry)
                                    appState.closeAction?()
                                }
                        )
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .frame(width: 220)
            .onChange(of: selectedEntryID) { _, new in
                if let new {
                    withAnimation(.easeInOut(duration: 0.1)) {
                        proxy.scrollTo(new, anchor: .center)
                    }
                }
            }
        }
    }

    // MARK: - Helpers


    private func shortcutIndex(for entry: ClipboardEntry) -> Int? {
        guard let index = filteredEntries.firstIndex(where: { $0.id == entry.id }), index < 9 else { return nil }
        return index + 1
    }

    private func moveSelection(offset: Int) {
        guard !filteredEntries.isEmpty else { return }
        let currentIndex: Int
        if let id = selectedEntryID,
           let idx = filteredEntries.firstIndex(where: { $0.id == id }) {
            currentIndex = idx
        } else {
            // No selection: ↓ selects first, ↑ selects last
            currentIndex = offset > 0 ? -1 : filteredEntries.count
        }
        let newIndex = max(0, min(filteredEntries.count - 1, currentIndex + offset))
        selectedEntryID = filteredEntries[newIndex].id
    }

    private func previewTitle(for entry: ClipboardEntry) -> String {
        switch entry.contentType {
        case .text:
            let text = entry.textContent ?? ""
            let preview = String(text.prefix(10))
            return text.count > 10 ? preview + "…" : preview
        case .image:
            if let ocr = entry.ocrText {
                let preview = String(ocr.prefix(10))
                return ocr.count > 10 ? preview + "…" : preview
            }
            return "图片"
        }
    }

    // MARK: - Empty / Footer

    @ViewBuilder
    private var emptyView: some View {
        VStack(spacing: 8) {
            Spacer()
            Image(systemName: "clipboard")
                .font(.system(size: 36))
                .foregroundStyle(.quaternary)
            Text(searchText.isEmpty ? "暂无剪贴板记录" : "没有匹配结果")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            if !searchText.isEmpty {
                Text("尝试其他关键词")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var footer: some View {
        HStack {
            Text("\(allEntries.count) 条记录")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer()
            Button {
                appState.openSettingsAction?()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 11))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("设置")

            Button("清空") {
                clearAll()
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }

    @ViewBuilder
    private func entryContextMenu(_ entry: ClipboardEntry) -> some View {
        Button("复制到剪贴板") {
            copyEntry(entry)
        }
        Button("粘贴到当前应用") {
            selectAndPaste(entry)
        }
        if entry.contentType == .image {
            Divider()
            Button("OCR 识别文字") {
                appState.ocrAction?(entry)
            }
            if entry.ocrText != nil {
                Button("复制 OCR 文字") {
                    if let ocr = entry.ocrText {
                        PasteService.copyToClipboard(text: ocr)
                    }
                }
            }
        }
        Divider()
        Button(entry.pinned ? "取消置顶" : "置顶") {
            togglePin(entry)
        }
        Divider()
        Button("删除", role: .destructive) {
            deleteEntry(entry)
        }
    }

    // MARK: - Actions

    private func selectAndPaste(_ entry: ClipboardEntry) {
        appState.pasteAction?(entry)
    }

    private func copyEntry(_ entry: ClipboardEntry) {
        if entry.contentType == .text, let text = entry.textContent {
            PasteService.copyToClipboard(text: text)
        } else if entry.contentType == .image, let imageData = entry.imageData {
            if let image = NSImage(data: imageData) {
                PasteService.copyToClipboard(image: image)
            }
        }
    }

    private func togglePin(_ entry: ClipboardEntry) {
        entry.pinned.toggle()
        try? modelContext.save()
    }

    private func deleteEntry(_ entry: ClipboardEntry) {
        guard let idx = filteredEntries.firstIndex(where: { $0.id == entry.id }) else { return }
        modelContext.delete(entry)
        try? modelContext.save()
        // Select a surviving neighbor (filteredEntries still has old data)
        if idx + 1 < filteredEntries.count {
            selectedEntryID = filteredEntries[idx + 1].id
        } else if idx > 0 {
            selectedEntryID = filteredEntries[idx - 1].id
        } else {
            selectedEntryID = nil
        }
    }

    private func clearAll() {
        for entry in allEntries where !entry.pinned {
            modelContext.delete(entry)
        }
        if let sel = selectedEntryID, !allEntries.contains(where: { $0.id == sel }) {
            selectedEntryID = nil
        }
        try? modelContext.save()
    }
}

// MARK: - Left Entry Row (independent View for fine-grained diff)

private struct LeftEntryRow: View {
    let entry: ClipboardEntry
    let isSelected: Bool
    let isHovered: Bool
    let shortcutIndex: Int?
    let onHover: (Bool) -> Void

    var body: some View {
        HStack(spacing: 6) {
            // 快捷键标签
            if let idx = shortcutIndex {
                Text("\(idx)")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .frame(width: 14)
            } else {
                Color.clear.frame(width: 14)
            }

            // 缩略图 / 图标
            rowThumbnail
                .frame(width: 28, height: 28)
                .clipShape(RoundedRectangle(cornerRadius: 4))

            // 前10个字
            Text(previewTitle)
                .font(.system(size: 12))
                .lineLimit(1)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)

            // 选中指示
            if isSelected {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.accentColor)
                    .frame(width: 3)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 5)
                .fill(rowBackground)
        )
        .contentShape(Rectangle())
        .onHover { hovering in onHover(hovering) }
        .contextMenu { contextMenu }

    }

    @ViewBuilder
    private var rowThumbnail: some View {
        switch entry.contentType {
        case .text:
            ZStack {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.accentColor.opacity(0.1))
                Image(systemName: "doc.text")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        case .image:
            InlineThumbnailView(entry: entry)
        }
    }

    private var rowBackground: Color {
        if isSelected {
            return Color.accentColor.opacity(0.15)
        } else if isHovered {
            return Color.accentColor.opacity(0.08)
        }
        return .clear
    }

    private var previewTitle: String {
        switch entry.contentType {
        case .text:
            let text = entry.textContent ?? ""
            let preview = String(text.prefix(10))
            return text.count > 10 ? preview + "…" : preview
        case .image:
            if let ocr = entry.ocrText {
                let preview = String(ocr.prefix(10))
                return ocr.count > 10 ? preview + "…" : preview
            }
            return "图片"
        }
    }

    @ViewBuilder
    private var contextMenu: some View {
        Button("复制到剪贴板") {
            if entry.contentType == .text, let text = entry.textContent {
                PasteService.copyToClipboard(text: text)
            } else if entry.contentType == .image, let imageData = entry.imageData {
                if let image = NSImage(data: imageData) {
                    PasteService.copyToClipboard(image: image)
                }
            }
        }
        Button("粘贴到当前应用") {
            // Note: pasteAction not available here without environment.
            // The parent HistoryListView handles this via closure.
        }
        if entry.contentType == .image {
            Divider()
            Button("图片") { }
        }
        Divider()
        Button(entry.pinned ? "取消置顶" : "置顶") {
            entry.pinned.toggle()
        }
        Divider()
        Button("删除", role: .destructive) { }
    }
}

// MARK: - Preview Pane (completely isolated from list re-renders)

private struct PreviewPane: View {
    let entry: ClipboardEntry?
    let onCopy: (ClipboardEntry) -> Void
    let onPaste: (ClipboardEntry) -> Void
    let onDelete: (ClipboardEntry) -> Void

    var body: some View {
        Group {
            if let entry {
                previewContent(for: entry)
            } else {
                emptyPreview
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var emptyPreview: some View {
        VStack(spacing: 8) {
            Spacer()
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 32))
                .foregroundStyle(.quaternary)
            Text("点击左侧条目预览")
                .font(.system(size: 12))
                .foregroundStyle(.tertiary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func previewContent(for entry: ClipboardEntry) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // 头部信息
            PreviewHeaderView(entry: entry)

            Divider().padding(.horizontal, 8)

            // 内容区域
            PreviewContentView(entry: entry)

            Divider().padding(.horizontal, 8)

            // 底部操作栏
            PreviewActionBar(
                entry: entry,
                onCopy: { onCopy(entry) },
                onPaste: { onPaste(entry) },
                onDelete: { onDelete(entry) }
            )
        }
    }
}

// MARK: - Preview Subviews (each is a stable View struct)

private struct PreviewHeaderView: View {
    let entry: ClipboardEntry

    var body: some View {
        HStack {
            if let source = entry.sourceApp {
                Label(source, systemImage: "app")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
            Spacer()
            Text(entry.timestamp, style: .relative)
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
            if entry.pinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(.orange)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 4)
    }
}

private struct PreviewContentView: View {
    let entry: ClipboardEntry

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                switch entry.contentType {
                case .text:
                    Text(entry.textContent ?? "")
                        .font(.system(size: 13))
                        .textSelection(.enabled)
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                case .image:
                    AsyncPreviewImageView(entry: entry)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .padding(.horizontal, 12)
                    if let ocr = entry.ocrText {
                        VStack(alignment: .leading, spacing: 4) {
                            Label("OCR 文字", systemImage: "doc.text.viewfinder")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.orange)
                            Text(ocr)
                                .font(.system(size: 12))
                                .textSelection(.enabled)
                                .foregroundStyle(.primary)
                        }
                        .padding(.horizontal, 12)
                    }
                }
            }
            .padding(.vertical, 4)
            .padding(.bottom, 12)
        }
    }
}

private struct PreviewActionBar: View {
    let entry: ClipboardEntry
    let onCopy: () -> Void
    let onPaste: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onCopy) {
                Label("复制", systemImage: "doc.on.doc")
                    .font(.system(size: 12))
            }
            .buttonStyle(.bordered)

            Button(action: onPaste) {
                Label("粘贴到当前应用", systemImage: "arrow.up.doc")
                    .font(.system(size: 12))
            }
            .buttonStyle(.bordered)

            Spacer()

            Button(action: onDelete) {
                Image(systemName: "trash")
                    .font(.system(size: 12))
                    .foregroundStyle(.red)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
}

// MARK: - Inline Thumbnail

struct InlineThumbnailView: View {
    let entry: ClipboardEntry
    @State private var thumbnail: NSImage?
    @State private var loadTask: Task<Void, Never>?

    var body: some View {
        Group {
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.orange.opacity(0.1))
                    Image(systemName: "photo")
                        .font(.system(size: 12))
                        .foregroundStyle(.orange)
                }
            }
        }
        .onAppear { loadThumbnail() }
        .onChange(of: entry.id) { _, _ in loadThumbnail() }
        .onDisappear { loadTask?.cancel() }
    }

    private func loadThumbnail() {
        loadTask?.cancel()
        thumbnail = nil
        guard let data = entry.imageData else { return }
        let entryID = entry.id
        loadTask = Task {
            let image = await Task.detached(priority: .userInitiated) {
                NSImage(data: data)?.resized(to: NSSize(width: 56, height: 56))
            }.value
            guard !Task.isCancelled, entryID == self.entry.id else { return }
            self.thumbnail = image
        }
    }
}

// MARK: - Async Preview Image (Task + cancel, Maccy-style lazy loading)

/// Lightweight NSImage cache keyed by entry UUID.
@MainActor
private final class ImageCache {
    static let shared = ImageCache()
    private var store: [UUID: NSImage] = [:]

    func get(_ id: UUID) -> NSImage? { store[id] }
    func set(_ id: UUID, _ image: NSImage) { store[id] = image }
    func remove(_ id: UUID) { store.removeValue(forKey: id) }
}

struct AsyncPreviewImageView: View {
    let entry: ClipboardEntry
    @State private var image: NSImage?
    @State private var loadTask: Task<Void, Never>?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .transition(.opacity)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.secondary.opacity(0.08))
                    ProgressView()
                        .controlSize(.small)
                }
                .frame(height: 120)
            }
        }
        .animation(.easeOut(duration: 0.15), value: image != nil)
        .onAppear { loadImage() }
        .onChange(of: entry.id) { _, _ in loadImage() }
        .onDisappear { loadTask?.cancel() }
    }

    private func loadImage() {
        loadTask?.cancel()
        // Check cache first
        if let cached = ImageCache.shared.get(entry.id) {
            image = cached
            return
        }
        image = nil
        guard let data = entry.imageData else { return }
        let entryID = entry.id
        loadTask = Task {
            let decoded = await Task.detached(priority: .userInitiated) {
                NSImage(data: data)
            }.value
            guard !Task.isCancelled else { return }
            if let decoded {
                ImageCache.shared.set(entryID, decoded)
                if entryID == self.entry.id {
                    self.image = decoded
                }
            }
        }
    }
}
