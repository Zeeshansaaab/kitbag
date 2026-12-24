import AppKit
import Carbon
import SwiftUI

@MainActor
final class SettingsWindowController {
    private var window: NSWindow?
    private let bindings: HotKeyBindings

    init(bindings: HotKeyBindings) { self.bindings = bindings }

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 580, height: 600),
                             styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "Toolbox Settings"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView(settings: .shared, bindings: bindings))
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var bindings: HotKeyBindings

    var body: some View {
        Form {
            Section {
                ForEach(HotKeyAction.allCases) { action in
                    HStack {
                        Text(action.title)
                        if bindings.failures.contains(action) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                                .help("Already used by macOS or another app. Pick a different shortcut.")
                        }
                        Spacer()
                        ShortcutRecorder(shortcut: settings.shortcut(for: action), bindings: bindings) { new in
                            settings.setShortcut(new, for: action)
                            bindings.apply()
                        }
                        Button {
                            settings.resetShortcut(action)
                            bindings.apply()
                        } label: {
                            Image(systemName: "arrow.counterclockwise")
                        }
                        .buttonStyle(.borderless)
                        .help("Reset to default (\(action.defaultShortcut?.display ?? "none"))")
                    }
                }
            } header: {
                Text("Keyboard Shortcuts")
            } footer: {
                Text("Click a shortcut and press the new keys. ⌫ clears it, esc cancels. The window switcher also uses the same keys + ⇧ to go backwards.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Screenshots & Recordings") {
                HStack {
                    Text("Save to")
                    Spacer()
                    Text(settings.saveFolder.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    Button("Choose…", action: chooseFolder)
                }
                Toggle("Also copy to clipboard when saving", isOn: $settings.copyOnSave)
            }

            Section("Screenshot editor keys") {
                Text("""
                V select/move · R rectangle · C circle · A arrow · L line · P pen · M marker · T text · N counter · B pixelate
                ↩ or ⌘C copy · ⌘S save · ⇧⌘S save as · ⌘P pin · ⌘T copy text · ⌘Z undo · ⇧⌘Z redo · scroll = thickness · esc close
                """)
                .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 580, height: 600)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = settings.saveFolder
        if panel.runModal() == .OK, let url = panel.url { settings.saveFolder = url }
    }
}

/// Click, then press a key combination.
struct ShortcutRecorder: View {
    let shortcut: Shortcut?
    let bindings: HotKeyBindings
    let onChange: (Shortcut?) -> Void

    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        Button {
            recording ? stop() : start()
        } label: {
            Text(recording ? "Type shortcut…" : (shortcut?.display ?? "None"))
                .frame(minWidth: 110)
                .foregroundStyle(recording ? Color.accentColor : (shortcut == nil ? .secondary : .primary))
        }
        .buttonStyle(.bordered)
        .onDisappear { stop() }
    }

    private func start() {
        recording = true
        bindings.suspend()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let code = Int(event.keyCode)
            let mods = Shortcut.carbonModifiers(from: event.modifierFlags)
            MainActor.assumeIsolated { handle(code: code, mods: mods) }
            return nil
        }
    }

    private func handle(code: Int, mods: Int) {
        if mods == 0 && code == kVK_Escape { stop(); return }
        if mods == 0 && (code == kVK_Delete || code == kVK_ForwardDelete) { onChange(nil); stop(); return }
        // Require ⌘/⌥/⌃ (or a function key) so plain typing can't be hijacked.
        guard mods & (cmdKey | optionKey | controlKey) != 0 || KeyNames.functionKeys.contains(code) else {
            NSSound.beep()
            return
        }
        onChange(Shortcut(keyCode: code, modifiers: mods))
        stop()
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if recording {
            recording = false
            bindings.apply()
        }
    }
}
