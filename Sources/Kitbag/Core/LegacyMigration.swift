import Foundation

/// One-time carry-over of data from when the app was called "Toolbox" (bundle id `dev.local.toolbox`):
/// the clipboard history folder and the saved settings. Runs before anything reads either of them.
/// Safe to run on every launch: it only copies what is missing and never overwrites Kitbag data.
enum LegacyMigration {
    private static let legacyBundleID = "dev.local.toolbox"
    private static let settingsKeys = ["shortcuts", "saveFolder", "copyOnSave"]

    static func run() {
        moveSupportFolder()
        copySettings()
    }

    private static func moveSupportFolder() {
        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let old = support.appendingPathComponent("Toolbox", isDirectory: true)
        let new = support.appendingPathComponent("Kitbag", isDirectory: true)
        guard fm.fileExists(atPath: old.path), !fm.fileExists(atPath: new.path) else { return }
        do { try fm.moveItem(at: old, to: new) } catch { NSLog("Kitbag: could not move old data folder: \(error)") }
    }

    private static func copySettings() {
        guard Bundle.main.bundleIdentifier != legacyBundleID,
              let old = UserDefaults(suiteName: legacyBundleID) else { return }
        let defaults = UserDefaults.standard
        for key in settingsKeys where defaults.object(forKey: key) == nil {
            if let value = old.object(forKey: key) { defaults.set(value, forKey: key) }
        }
    }
}
