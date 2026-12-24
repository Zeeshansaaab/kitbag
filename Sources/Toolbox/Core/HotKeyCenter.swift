import AppKit
import Carbon

/// Global hotkeys via Carbon's RegisterEventHotKey: works without Accessibility
/// permission and swallows the keystroke so the frontmost app never sees it.
@MainActor
final class HotKeyCenter {
    static let shared = HotKeyCenter()

    private struct Entry {
        let ref: EventHotKeyRef
        let handler: () -> Void
    }

    private var entries: [UInt32: Entry] = [:]
    private var nextID: UInt32 = 1
    private var installed = false

    /// Returns false if the combination is already taken (by macOS or another app).
    @discardableResult
    func register(_ shortcut: Shortcut, handler: @escaping () -> Void) -> Bool {
        installHandlerIfNeeded()
        let id = nextID
        nextID += 1

        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x5442_4F58), id: id) // 'TBOX'
        let status = RegisterEventHotKey(UInt32(shortcut.keyCode), UInt32(shortcut.modifiers), hotKeyID,
                                         GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else {
            NSLog("Toolbox: hotkey \(shortcut.display) unavailable (status \(status))")
            return false
        }
        entries[id] = Entry(ref: ref, handler: handler)
        return true
    }

    func unregisterAll() {
        for entry in entries.values { UnregisterEventHotKey(entry.ref) }
        entries.removeAll()
    }

    fileprivate func fire(_ id: UInt32) { entries[id]?.handler() }

    private func installHandlerIfNeeded() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hotKeyID = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            let id = hotKeyID.id
            Task { @MainActor in HotKeyCenter.shared.fire(id) }
            return noErr
        }, 1, &spec, nil, nil)
    }
}

/// Maps actions to handlers and (re)registers them whenever shortcuts change.
@MainActor
final class HotKeyBindings: ObservableObject {
    @Published private(set) var failures: Set<HotKeyAction> = []
    private var handlers: [HotKeyAction: () -> Void] = [:]
    var switcherReverse: (() -> Void)?

    func set(_ action: HotKeyAction, _ handler: @escaping () -> Void) { handlers[action] = handler }

    func apply() {
        let center = HotKeyCenter.shared
        center.unregisterAll()
        var failed = Set<HotKeyAction>()
        for action in HotKeyAction.allCases {
            guard let shortcut = AppSettings.shared.shortcut(for: action), let handler = handlers[action] else { continue }
            if !center.register(shortcut, handler: handler) { failed.insert(action) }
            // Switcher: same keys + ⇧ cycles backwards.
            if action == .switcher, shortcut.modifiers & shiftKey == 0, let reverse = switcherReverse {
                center.register(Shortcut(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers | shiftKey), handler: reverse)
            }
        }
        failures = failed
    }

    /// While recording a new shortcut, release all hotkeys so the keystroke reaches the recorder.
    func suspend() { HotKeyCenter.shared.unregisterAll() }
}
