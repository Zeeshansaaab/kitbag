import AppKit

/// Offers to move Kitbag into /Applications when it was opened straight from Downloads.
///
/// A downloaded app that hasn't been moved is quarantined, and macOS runs it from a random read-only copy
/// ("App Translocation"). That copy's path changes on every launch, so Screen Recording and Accessibility
/// can't remember it: Kitbag never appears in those lists and the "+" picker can't add it. Running from
/// /Applications fixes this.
@MainActor
enum AppLocation {
    /// Returns true if Kitbag is relaunching from /Applications and this copy should stop launching.
    static func moveToApplicationsIfNeeded() -> Bool {
        let running = Bundle.main.bundleURL
        guard running.pathExtension == "app" else { return false } // `swift run` and other dev setups

        let translocated = isTranslocated(running)
        let source = translocated ? originalURL(ofTranslocated: running) : running
        guard translocated || isInDownloads(running) else { return false }

        let alert = NSAlert()
        alert.messageText = "Move Kitbag to your Applications folder?"
        alert.informativeText = translocated
            ? "Kitbag is running from a temporary copy that macOS made because it wasn't moved out of Downloads. "
                + "Screen Recording and Accessibility can't be turned on for it until it's in Applications."
            : "Kitbag works best from the Applications folder. Screen Recording and Accessibility "
                + "permissions are kept there across updates."
        alert.addButton(withTitle: "Move to Applications")
        alert.addButton(withTitle: "Not Now")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return false }

        guard let source else {
            fail("macOS didn't say where the downloaded app is. Quit Kitbag, drag Kitbag.app into Applications in Finder, then open it from there.")
            return false
        }
        let destination = URL(fileURLWithPath: "/Applications").appendingPathComponent(source.lastPathComponent)
        do {
            try install(from: source, to: destination)
        } catch {
            fail("Kitbag couldn't be moved: \(error.localizedDescription)\n\nQuit Kitbag, drag Kitbag.app into Applications in Finder, then open it from there.")
            return false
        }
        relaunch(destination)
        return true
    }

    private static func install(from source: URL, to destination: URL) throws {
        let fm = FileManager.default
        if source.standardizedFileURL != destination.standardizedFileURL {
            if fm.fileExists(atPath: destination.path) {
                try fm.trashItem(at: destination, resultingItemURL: nil) // an older version
            }
            try fm.copyItem(at: source, to: destination)
            try? fm.trashItem(at: source, resultingItemURL: nil) // keep only one copy around
        }
        // The user already chose to open this app, so the download quarantine has done its job. Leaving it on
        // would make macOS translocate the /Applications copy too.
        let xattr = Process()
        xattr.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        xattr.arguments = ["-dr", "com.apple.quarantine", destination.path]
        try xattr.run()
        xattr.waitUntilExit()
    }

    /// Opens the moved copy once this process has exited, then quits.
    private static func relaunch(_ app: URL) {
        let pid = ProcessInfo.processInfo.processIdentifier
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = ["-c", "while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$0\"", app.path]
        try? shell.run()
        NSApp.terminate(nil)
    }

    private static func fail(_ message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Couldn't move Kitbag"
        alert.informativeText = message
        alert.runModal()
    }

    private static func isInDownloads(_ url: URL) -> Bool {
        guard let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else {
            return false
        }
        return url.standardizedFileURL.path.hasPrefix(downloads.standardizedFileURL.path + "/")
    }

    // App Translocation lookups live in Security.framework but aren't in its public headers. They've been
    // stable since macOS 10.12 and are what other apps use for this; loaded dynamically so a missing symbol
    // just turns the check off.
    private typealias IsTranslocatedFn = @convention(c) (CFURL, UnsafeMutablePointer<DarwinBoolean>, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> DarwinBoolean
    private typealias OriginalPathFn = @convention(c) (CFURL, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFURL>?

    private static let security = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY)

    private static func isTranslocated(_ url: URL) -> Bool {
        guard let sym = dlsym(security, "SecTranslocateIsTranslocatedURL") else {
            return url.path.contains("/AppTranslocation/")
        }
        var result: DarwinBoolean = false
        let ok = unsafeBitCast(sym, to: IsTranslocatedFn.self)(url as CFURL, &result, nil)
        return ok.boolValue && result.boolValue
    }

    private static func originalURL(ofTranslocated url: URL) -> URL? {
        guard let sym = dlsym(security, "SecTranslocateCreateOriginalPathForURL"),
              let original = unsafeBitCast(sym, to: OriginalPathFn.self)(url as CFURL, nil) else { return nil }
        return original.takeRetainedValue() as URL
    }
}
