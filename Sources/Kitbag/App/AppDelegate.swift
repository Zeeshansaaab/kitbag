import AppKit
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let settings = AppSettings.shared
    private let bindings = HotKeyBindings()
    private let switcher = WindowSwitcher()
    private let clipboard = ClipboardController()
    private let powerTimer = PowerTimer()
    private let screenshots = ScreenshotController()
    private lazy var settingsWindow = SettingsWindowController(bindings: bindings)

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Before anything asks for permissions: they can't stick to a copy running from Downloads.
        if AppLocation.moveToApplicationsIfNeeded() { return }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "bag", accessibilityDescription: "Kitbag")
        statusItem.button?.imagePosition = .imageLeading

        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        switcher.setup()
        clipboard.setup()

        bindings.set(.switcher) { [weak self] in self?.switcher.trigger(step: 1) }
        bindings.switcherReverse = { [weak self] in self?.switcher.trigger(step: -1) }
        bindings.set(.clipboard) { [weak self] in self?.clipboard.toggle() }
        bindings.set(.screenshotArea) { [weak self] in self?.screenshots.captureArea() }
        bindings.set(.screenshotFull) { [weak self] in self?.screenshots.captureFullScreen() }
        bindings.set(.ocr) { [weak self] in self?.screenshots.captureText() }
        bindings.set(.record) { [weak self] in self?.screenshots.toggleRecording() }
        bindings.set(.pinLast) { [weak self] in self?.screenshots.pinLast() }
        bindings.apply()

        powerTimer.onTick = { [weak self] in self?.updateStatusTitle() }
        screenshots.onStatusChange = { [weak self] in self?.updateStatusTitle() }

        // Accessibility: switching windows + auto-paste. Screen Recording: previews, titles, screenshots.
        Permissions.ensureAccessibility(prompt: true)
        if !Permissions.screenRecording { Permissions.requestScreenRecording() }
    }

    private func updateStatusTitle() {
        let parts = [screenshots.recordingText, powerTimer.remainingText.map { "⏻ \($0)" }].compactMap { $0 }
        statusItem.button?.title = parts.isEmpty ? "" : " " + parts.joined(separator: "  ")
    }

    // MARK: - Menu (rebuilt each time it opens so state is always fresh)

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        menu.addItem(header("Window Switcher", hint: hint(.switcher)))
        menu.addItem(item("Clipboard History", action: #selector(openClipboard), hint: hint(.clipboard)))
        menu.addItem(item("Clear Clipboard History (keeps pinned)", action: #selector(clearClipboard)))
        menu.addItem(.separator())

        menu.addItem(header("Screenshots"))
        menu.addItem(item("Capture Area…", action: #selector(captureArea), hint: hint(.screenshotArea)))
        menu.addItem(item("Capture Full Screen…", action: #selector(captureFull), hint: hint(.screenshotFull)))
        menu.addItem(item("Copy Text from Screen…", action: #selector(captureText), hint: hint(.ocr)))
        menu.addItem(item(screenshots.isRecording ? "Stop Recording" : "Record Area…",
                          action: #selector(toggleRecording), hint: hint(.record)))
        menu.addItem(item("Pin Last Capture", action: #selector(pinLast), hint: hint(.pinLast)))
        menu.addItem(item("Open Screenshots Folder", action: #selector(openFolder)))
        menu.addItem(.separator())

        let timerItem = NSMenuItem(title: "Power Timer", action: nil, keyEquivalent: "")
        timerItem.submenu = powerTimerMenu()
        menu.addItem(timerItem)
        menu.addItem(.separator())

        menu.addItem(item("Settings…", key: ",", action: #selector(openSettings)))
        let perms = NSMenuItem(title: "Permissions", action: nil, keyEquivalent: "")
        let permsMenu = NSMenu()
        permsMenu.addItem(item("Accessibility: \(Permissions.accessibility ? "✓ granted" : "grant…")",
                               action: #selector(grantAccessibility)))
        permsMenu.addItem(item("Screen Recording: \(Permissions.screenRecording ? "✓ granted" : "grant…")",
                               action: #selector(grantScreenRecording)))
        perms.submenu = permsMenu
        menu.addItem(perms)

        let login = item("Launch at Login", action: #selector(toggleLaunchAtLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)

        menu.addItem(.separator())
        menu.addItem(item("Quit Kitbag", key: "q", action: #selector(quit)))
    }

    private func hint(_ action: HotKeyAction) -> String? { settings.shortcut(for: action)?.display }

    private func powerTimerMenu() -> NSMenu {
        let m = NSMenu()
        if let text = powerTimer.statusDescription {
            m.addItem(header(text))
            m.addItem(item("Cancel Timer", action: #selector(cancelTimer)))
            m.addItem(.separator())
        }
        for action in PowerTimer.Action.allCases {
            let parent = NSMenuItem(title: "\(action.rawValue) in", action: nil, keyEquivalent: "")
            let sub = NSMenu()
            for minutes in [5, 15, 30, 60, 90, 120] {
                let i = item(minutes < 60 ? "\(minutes) min" : "\(minutes / 60)h\(minutes % 60 == 0 ? "" : " \(minutes % 60)m")",
                             action: #selector(scheduleTimer(_:)))
                i.representedObject = [action.rawValue, minutes] as [Any]
                sub.addItem(i)
            }
            parent.submenu = sub
            m.addItem(parent)
        }
        return m
    }

    private func header(_ title: String, hint: String? = nil) -> NSMenuItem {
        let i = NSMenuItem(title: hint.map { "\(title)  \($0)" } ?? title, action: nil, keyEquivalent: "")
        i.isEnabled = false
        return i
    }

    private func item(_ title: String, key: String = "", action: Selector, hint: String? = nil) -> NSMenuItem {
        let i = NSMenuItem(title: hint.map { "\(title)  \($0)" } ?? title, action: action, keyEquivalent: key)
        i.target = self
        return i
    }

    // MARK: - Actions

    @objc private func openClipboard() { clipboard.toggle() }
    @objc private func clearClipboard() { clipboard.store.clearUnpinned() }
    @objc private func captureArea() { screenshots.captureArea(fromMenu: true) }
    @objc private func captureFull() { screenshots.captureFullScreen(fromMenu: true) }
    @objc private func captureText() { screenshots.captureText(fromMenu: true) }
    @objc private func toggleRecording() { screenshots.toggleRecording(fromMenu: true) }
    @objc private func pinLast() { screenshots.pinLast() }
    @objc private func openFolder() { screenshots.openFolder() }
    @objc private func openSettings() { settingsWindow.show() }
    @objc private func grantAccessibility() {
        if !Permissions.ensureAccessibility(prompt: true) { Permissions.openSettings(.accessibility) }
    }
    @objc private func grantScreenRecording() {
        if !Permissions.requestScreenRecording() { Permissions.openSettings(.screenRecording) }
    }
    @objc private func scheduleTimer(_ sender: NSMenuItem) {
        guard let info = sender.representedObject as? [Any],
              let raw = info[0] as? String, let action = PowerTimer.Action(rawValue: raw),
              let minutes = info[1] as? Int else { return }
        powerTimer.schedule(action, minutes: minutes)
    }
    @objc private func cancelTimer() { powerTimer.cancel() }
    @objc private func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            NSLog("Kitbag: launch-at-login failed: \(error)")
        }
    }
    @objc private func quit() { NSApp.terminate(nil) }
}
