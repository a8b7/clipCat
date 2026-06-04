import SwiftUI

@MainActor
@Observable
final class AppState {
    var pasteAction: ((ClipboardEntry) -> Void)?
    var ocrAction: ((ClipboardEntry) -> Void)?
    var toggleAction: (() -> Void)?
    var reloadHotkeysAction: (() -> Void)?
    var ocrScreenAction: (() -> Void)?
    var openSettingsAction: (() -> Void)?
    var closeAction: (() -> Void)?

    // 键盘快捷操作回调（由 HistoryListView 注册）
    var pasteSelectedAction: (() -> Void)?
    var moveSelectionAction: ((Int) -> Void)?
    var deleteSelectedAction: (() -> Void)?
    var copyEntryAtIndexAction: ((Int) -> Void)?

    /// 粘贴当前选中的条目
    func pasteSelectedEntry() {
        pasteSelectedAction?()
    }

    /// 移动选择
    func moveSelection(offset: Int) {
        moveSelectionAction?(offset)
    }

    /// 删除选中的条目
    func deleteSelectedEntry() {
        deleteSelectedAction?()
    }

    /// 复制指定索引的条目
    func copyEntryAtIndex(_ index: Int) {
        copyEntryAtIndexAction?(index)
    }
}
