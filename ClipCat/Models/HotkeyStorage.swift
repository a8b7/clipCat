import Foundation
import Carbon

@MainActor
@Observable
final class HotkeyStorage {
    static let shared = HotkeyStorage()

    // MARK: - Hotkey Definition

    struct Hotkey: Codable, Equatable {
        var keyCode: UInt32        // Carbon virtual key code
        var modifiers: UInt32      // Carbon modifier flags (cmdKey, shiftKey, etc.)
        var displayString: String  // Human-readable label like "⌘⇧V"

        static let defaultToggle = Hotkey(
            keyCode: 9, // V
            modifiers: UInt32(cmdKey | shiftKey),
            displayString: "⌘⇧V"
        )

        static let defaultOCR = Hotkey(
            keyCode: 15, // R
            modifiers: UInt32(cmdKey | shiftKey),
            displayString: "⌘⇧R"
        )
    }

    // MARK: - Stored Keys

    var toggleHotkey: Hotkey {
        didSet { save() }
    }

    var ocrHotkey: Hotkey {
        didSet { save() }
    }

    // MARK: - Init

    private init() {
        let defaults = UserDefaults.standard

        if let data = defaults.data(forKey: "toggleHotkey"),
           let key = try? JSONDecoder().decode(Hotkey.self, from: data) {
            toggleHotkey = key
        } else {
            toggleHotkey = .defaultToggle
        }

        if let data = defaults.data(forKey: "ocrHotkey"),
           let key = try? JSONDecoder().decode(Hotkey.self, from: data) {
            ocrHotkey = key
        } else {
            ocrHotkey = .defaultOCR
        }
    }

    private func save() {
        let defaults = UserDefaults.standard
        if let data = try? JSONEncoder().encode(toggleHotkey) {
            defaults.set(data, forKey: "toggleHotkey")
        }
        if let data = try? JSONEncoder().encode(ocrHotkey) {
            defaults.set(data, forKey: "ocrHotkey")
        }
    }

    // MARK: - Build display string from Carbon key code + modifiers

    static func displayString(keyCode: UInt32, modifiers: UInt32) -> String {
        var parts: [String] = []
        if modifiers & UInt32(cmdKey) != 0 { parts.append("⌘") }
        if modifiers & UInt32(shiftKey) != 0 { parts.append("⇧") }
        if modifiers & UInt32(optionKey) != 0 { parts.append("⌥") }
        if modifiers & UInt32(controlKey) != 0 { parts.append("⌃") }
        parts.append(keyCodeToString(keyCode))
        return parts.joined()
    }

    /// 将 Carbon virtual key code 转为可读字符串。
    /// 优先使用当前键盘布局翻译，字母键以外回退到物理位置映射表。
    static func keyCodeToString(_ code: UInt32) -> String {
        // 功能键和特殊键：直接查表
        switch code {
        case 48, 49: return "Space"
        case 50: return "`"
        case 51: return "⌫"
        case 53: return "⎋"
        case 96: return "F5"; case 97: return "F6"; case 98: return "F7"; case 99: return "F3"
        case 100: return "F8"; case 101: return "F9"; case 103: return "F11"
        case 105: return "F13"; case 107: return "F14"; case 109: return "F10"
        case 111: return "F12"; case 113: return "F15"; case 118: return "F4"; case 119: return "End"
        case 120: return "F2"; case 121: return "PgDn"; case 122: return "F1"
        case 123: return "←"; case 124: return "→"; case 125: return "↓"; case 126: return "↑"
        case 47: return "⇥"
        case 35: return "↩"
        default: break
        }

        // 用 Carbon UCKeyTranslate 根据当前键盘布局翻译 keyCode → 字符
        return keyCodeToCharacter(code) ?? "?(\(code))"
    }

    /// 使用当前键盘布局将 virtual key code 翻译为大写字符。
    private static func keyCodeToCharacter(_ keyCode: UInt32) -> String? {
        // 用 ASCII-capable 布局（忽略中文输入法等 IME），获取底层物理键盘映射
        guard let keyboard = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let layoutData = TISGetInputSourceProperty(keyboard, kTISPropertyUnicodeKeyLayoutData)
        else {
            return nil
        }

        let layoutPtr = layoutData.assumingMemoryBound(to: UCKeyboardLayout.self)
        var deadKeyState: UInt32 = 0
        var chars = [UniChar](repeating: 0, count: 4)
        var length = 0

        let err = UCKeyTranslate(
            layoutPtr,
            UInt16(keyCode),
            UInt16(kUCKeyActionDisplay),
            0, // no modifiers → base character
            UInt32(LMGetKbdType()),
            UInt32(kUCKeyTranslateNoDeadKeysBit),
            &deadKeyState,
            chars.count,
            &length,
            &chars
        )
        guard err == noErr, length > 0 else { return nil }

        let str = String(utf16CodeUnits: chars, count: length).uppercased()
        // 只取第一个字符，过滤掉不可显示的
        guard let first = str.first, first.isLetter || first.isNumber || first.isSymbol else { return nil }
        return String(first)
    }
}
