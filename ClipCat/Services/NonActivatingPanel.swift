import AppKit

/// 不抢焦点的浮动面板。
/// 覆写 canBecomeKey 返回 true，使得面板内可以接收键盘输入（搜索、方向键等），
/// 但不会激活 ClipCat app 本身，前台应用始终保持焦点。
/// 参考 Maccy FloatingPanel 实现。
class NonActivatingPanel: NSPanel {
    override var canBecomeKey: Bool {
        return true
    }

    override var canBecomeMain: Bool {
        return false
    }

    // 当面板失去 key 状态时自动关闭（点击外部、切走等场景）
    // 与 Maccy FloatingPanel.resignKey 行为一致
    override func resignKey() {
        super.resignKey()
        close()
    }
}
