import AppKit
import SwiftUI

/// The player's keyboard shortcuts: whether they work at all, and the keys of each action.
struct PlayerShortcutsSettingsSection: View {
    @AppStorage(Prefs.playerShortcutsEnabled) private var isEnabled: Bool
    @State private var recording: PlayerAction?
    /// Says which action the latest recording took its shortcut from.
    @State private var notice: String?

    var body: some View {
        Section {
            Toggle("Keyboard Shortcuts", isOn: $isEnabled)
                .onChange(of: isEnabled) { recording = nil }
            Group {
                ForEach(PlayerAction.allCases) { action in
                    ShortcutRow(action: action, recording: $recording, notice: $notice)
                }
                if let notice {
                    Text(notice).font(.caption).foregroundStyle(.secondary)
                }
                Button("Restore Defaults") {
                    for action in PlayerAction.allCases {
                        Prefs.set(Prefs.playerShortcut(action), action.defaultShortcut)
                    }
                    recording = nil
                    notice = nil
                }
            }
            .disabled(!isEnabled)
        } header: {
            Text("Keyboard Shortcuts")
        } footer: {
            Text("The shortcuts work while the open island shows the player. The island takes keyboard focus then, so the keys you press go to the player instead of the app you are using. To change a shortcut, click it and press the new keys.")
        }
    }
}

/// One action's shortcut. A click records the next key pressed, Esc included. A second click stops recording.
private struct ShortcutRow: View {
    let action: PlayerAction
    @Binding var recording: PlayerAction?
    @Binding var notice: String?
    @AppStorage private var shortcut: KeyShortcut

    init(action: PlayerAction, recording: Binding<PlayerAction?>, notice: Binding<String?>) {
        self.action = action
        _recording = recording
        _notice = notice
        _shortcut = AppStorage(Prefs.playerShortcut(action))
    }

    private var isRecording: Bool { recording == action }

    var body: some View {
        LabeledContent(action.title) {
            HStack(spacing: 6) {
                Button {
                    notice = nil
                    recording = isRecording ? nil : action
                } label: {
                    Text(isRecording ? "Type Shortcut…" : shortcut.displayName)
                        .foregroundStyle(isRecording || shortcut == .unbound ? .secondary : .primary)
                        .frame(minWidth: 110)
                }
                .background {
                    if isRecording { NextKeyDown(onKey: record) }
                }
                Button {
                    shortcut = .unbound
                } label: {
                    Label("Remove Shortcut", systemImage: "xmark.circle.fill").labelStyle(.iconOnly)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Remove Shortcut")
                .opacity(shortcut == .unbound || isRecording ? 0 : 1)
                .disabled(shortcut == .unbound || isRecording)
            }
        }
    }

    private func record(_ event: NSEvent) {
        let recorded = KeyShortcut(event)
        if let previous = action.bind(recorded) {
            notice = "\(recorded.displayName) moved from \(previous.title) to \(action.title). \(previous.title) has no shortcut now."
        }
        recording = nil
    }
}

/// Hands the next key pressed in this view's window to `onKey` before AppKit acts on it, and stops it there,
/// so Command-W records a shortcut instead of closing Settings. Keys in other windows, such as the island's, pass.
private struct NextKeyDown: NSViewRepresentable {
    let onKey: (NSEvent) -> Void

    func makeNSView(context: Context) -> KeyDownView { KeyDownView() }

    func updateNSView(_ view: KeyDownView, context: Context) {
        view.onKey = onKey
    }

    final class KeyDownView: NSView {
        var onKey: ((NSEvent) -> Void)?
        private var monitor: Any?

        /// The recorder button in front of this view takes the clicks, so a second click stops recording.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                let taken = MainActor.assumeIsolated { self?.take(event) ?? false }
                return taken ? nil : event
            }
        }

        private func take(_ event: NSEvent) -> Bool {
            guard event.window === window else { return false }
            stop()
            onKey?(event)
            return true
        }

        private func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}
