import SwiftUI
import Carbon

struct SettingsView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        TabView {
            HotkeySettingsTab()
                .tabItem {
                    Label("快捷键", systemImage: "keyboard")
                }
        }
        .frame(width: 420, height: 260)
    }
}

// MARK: - Hotkey Settings Tab

struct HotkeySettingsTab: View {
    @Environment(AppState.self) private var appState
    @State private var recordingField: RecordingField?
    @State private var errorMessage: String?

    @ObservationIgnored @MainActor
    private let storage = HotkeyStorage.shared

    private enum RecordingField: String {
        case toggle = "toggle"
        case ocr = "ocr"
    }

    var body: some View {
        @Bindable var storage = storage

        Form {
            Section {
                HStack {
                    Text("打开剪贴板历史")
                        .frame(width: 140, alignment: .leading)
                    Spacer()

                    hotkeyRecorder(
                        value: storage.toggleHotkey,
                        field: .toggle,
                        placeholder: "⌘⇧V"
                    )
                }

                HStack {
                    Text("OCR 屏幕文字")
                        .frame(width: 140, alignment: .leading)
                    Spacer()

                    hotkeyRecorder(
                        value: storage.ocrHotkey,
                        field: .ocr,
                        placeholder: "⌘⇧R"
                    )
                }
            } header: {
                Text("全局快捷键")
                    .font(.headline)
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    if let errorMessage {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                            .font(.system(size: 11))
                    } else if recordingField != nil {
                        Text("按下新的快捷键组合…")
                            .foregroundStyle(.secondary)
                            .font(.system(size: 11))
                    } else {
                        Text("点击快捷键按钮后按下新的组合键即可修改")
                            .foregroundStyle(.secondary)
                            .font(.system(size: 11))
                    }

                    Button("恢复默认快捷键") {
                        resetToDefaults()
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    // MARK: - Hotkey Recorder Button

    @ViewBuilder
    private func hotkeyRecorder(
        value: HotkeyStorage.Hotkey,
        field: RecordingField,
        placeholder: String
    ) -> some View {
        Button {
            if recordingField == field {
                recordingField = nil
            } else {
                recordingField = field
                errorMessage = nil
                startListening(for: field)
            }
        } label: {
            HStack(spacing: 6) {
                if recordingField == field {
                    Circle()
                        .fill(.red)
                        .frame(width: 6, height: 6)
                }
                Text(recordingField == field ? "录制中…" : value.displayString)
                    .monospaced()
            }
            .frame(width: 120)
            .padding(.vertical, 4)
        }
        .buttonStyle(.bordered)
        .tint(recordingField == field ? .red.opacity(0.1) : nil)
    }

    // MARK: - Key Listening

    @MainActor
    private func startListening(for field: RecordingField) {
        // Use NSEvent local monitor to capture key combination
        // We need to make the window key and listen
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            self.handleKeyEvent(event, for: field)
            return nil // consume the event
        }
    }

    @MainActor
    private func handleKeyEvent(_ event: NSEvent, for field: RecordingField) {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        // Require at least one modifier (Cmd, Shift, Option, or Control)
        guard !modifiers.isEmpty else {
            errorMessage = "需要至少一个修饰键（⌘⇧⌥⌃）"
            return
        }

        let carbonModifiers = carbonModifierFlags(from: modifiers)
        let keyCode = UInt32(event.keyCode)
        let display = HotkeyStorage.displayString(keyCode: keyCode, modifiers: carbonModifiers)

        let newHotkey = HotkeyStorage.Hotkey(
            keyCode: keyCode,
            modifiers: carbonModifiers,
            displayString: display
        )

        // Check for conflict with the other hotkey
        let otherKey: HotkeyStorage.Hotkey = (field == .toggle) ? storage.ocrHotkey : storage.toggleHotkey
        if newHotkey == otherKey {
            errorMessage = "快捷键冲突，请选择其他组合"
            return
        }

        // Apply
        switch field {
        case .toggle:
            storage.toggleHotkey = newHotkey
        case .ocr:
            storage.ocrHotkey = newHotkey
        }

        // Re-register hotkeys
        appState.reloadHotkeysAction?()

        errorMessage = nil
        recordingField = nil
    }

    @MainActor
    private func resetToDefaults() {
        storage.toggleHotkey = .defaultToggle
        storage.ocrHotkey = .defaultOCR
        appState.reloadHotkeysAction?()
        errorMessage = nil
        recordingField = nil
    }

    // MARK: - Helpers

    private func carbonModifierFlags(from nsModifiers: NSEvent.ModifierFlags) -> UInt32 {
        var flags: UInt32 = 0
        if nsModifiers.contains(.command) { flags |= UInt32(cmdKey) }
        if nsModifiers.contains(.shift)   { flags |= UInt32(shiftKey) }
        if nsModifiers.contains(.option)  { flags |= UInt32(optionKey) }
        if nsModifiers.contains(.control) { flags |= UInt32(controlKey) }
        return flags
    }
}
