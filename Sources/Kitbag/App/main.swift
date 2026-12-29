import AppKit

MainActor.assumeIsolated {
    LegacyMigration.run() // before AppDelegate creates AppSettings and the clipboard store
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory) // menu bar only, no Dock icon
    app.run()
}
