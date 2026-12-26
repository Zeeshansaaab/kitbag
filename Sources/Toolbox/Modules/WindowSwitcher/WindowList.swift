import AppKit
import ApplicationServices
import ScreenCaptureKit

struct WindowInfo: Identifiable, Hashable {
    let id: CGWindowID
    let pid: pid_t
    let appName: String
    let title: String
    let icon: NSImage?
    var state: State = .normal

    enum State: Hashable { case normal, minimized, hidden }

    var displayTitle: String { title.isEmpty ? appName : title }
}

/// Private but stable API (used by AltTab, Rectangle, yabai) to map an AX window to its CGWindowID.
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

enum WindowList {
    private static let ignoredOwners: Set<String> = ["Window Server", "Dock", "Control Center", "Notification Center",
                                                     "Spotlight", "SystemUIServer", "WindowManager"]

    /// Normal app windows on the current Space, front-to-back (so index 0 is the active window).
    static func fetch() -> [WindowInfo] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let raw = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return [] }
        let ownPID = ProcessInfo.processInfo.processIdentifier

        let onScreen = raw.compactMap { dict -> WindowInfo? in
            guard (dict[kCGWindowLayer as String] as? Int) == 0,
                  let id = dict[kCGWindowNumber as String] as? CGWindowID,
                  let pid = dict[kCGWindowOwnerPID as String] as? pid_t, pid != ownPID,
                  let owner = dict[kCGWindowOwnerName as String] as? String, !ignoredOwners.contains(owner),
                  (dict[kCGWindowAlpha as String] as? Double ?? 1) > 0.01,
                  let boundsDict = dict[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict),
                  bounds.width > 60, bounds.height > 60
            else { return nil }

            let app = NSRunningApplication(processIdentifier: pid)
            guard app?.activationPolicy == .regular else { return nil }
            return WindowInfo(id: id, pid: pid,
                              appName: app?.localizedName ?? owner,
                              title: dict[kCGWindowName as String] as? String ?? "", // needs Screen Recording
                              icon: app?.icon)
        }
        return onScreen + offScreenWindows(excluding: Set(onScreen.map(\.id)))
    }

    /// Minimized windows and windows of hidden (⌘H) apps aren't in the on-screen list, so ask each
    /// app via Accessibility. Only standard windows on the current Space are returned by AX.
    private static func offScreenWindows(excluding known: Set<CGWindowID>) -> [WindowInfo] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let debug = UserDefaults.standard.bool(forKey: "debugSwitcher")
        var log: [String] = debug ? ["--- \(Date()) on-screen ids: \(known.sorted())"] : []
        var result: [WindowInfo] = []
        for app in NSWorkspace.shared.runningApplications
        where app.activationPolicy == .regular && app.processIdentifier != ownPID {
            let axApp = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(axApp, 0.25) // don't let a frozen app stall the switcher
            var value: CFTypeRef?
            let err = AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &value)
            let axWindows = (value as? [AXUIElement]) ?? []
            if debug { log.append("\(app.localizedName ?? "?") pid=\(app.processIdentifier) hidden=\(app.isHidden) axErr=\(err.rawValue) windows=\(axWindows.count)") }

            for axWindow in axWindows {
                var wid: CGWindowID = 0
                let widErr = _AXUIElementGetWindow(axWindow, &wid)
                let subrole = attribute(axWindow, kAXSubroleAttribute) as? String
                let minimized = (attribute(axWindow, kAXMinimizedAttribute) as? Bool) ?? false
                let title = (attribute(axWindow, kAXTitleAttribute) as? String) ?? ""
                if debug {
                    log.append("    wid=\(wid) widErr=\(widErr.rawValue) subrole=\(subrole ?? "nil") minimized=\(minimized) onScreen=\(known.contains(wid)) title=\(title.prefix(40))")
                }
                guard widErr == .success, wid != 0, !known.contains(wid) else { continue }
                // Accept standard windows; some apps report no subrole for minimized windows.
                guard subrole == nil || subrole == (kAXStandardWindowSubrole as String) || subrole == (kAXDialogSubrole as String)
                else { continue }
                guard minimized || app.isHidden else { continue }
                result.append(WindowInfo(id: wid, pid: app.processIdentifier,
                                         appName: app.localizedName ?? "App",
                                         title: title,
                                         icon: app.icon,
                                         state: minimized ? .minimized : .hidden))
            }
        }
        if debug {
            log.append("=> off-screen windows added: \(result.map { "\($0.appName):\($0.id)" })")
            let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Toolbox")
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? (log.joined(separator: "\n") + "\n").write(to: dir.appendingPathComponent("switcher.log"), atomically: true, encoding: .utf8)
        }
        return result
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    /// The key window of the frontmost app (needs Accessibility).
    static func focusedWindowID() -> CGWindowID? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXFocusedWindowAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        var wid: CGWindowID = 0
        return _AXUIElementGetWindow(value as! AXUIElement, &wid) == .success ? wid : nil
    }

    /// Raise the exact window (not just its app) and bring its app to the front.
    static func focus(_ window: WindowInfo) {
        let axApp = AXUIElementCreateApplication(window.pid)
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &value) == .success,
           let axWindows = value as? [AXUIElement] {
            for axWindow in axWindows {
                var wid: CGWindowID = 0
                if _AXUIElementGetWindow(axWindow, &wid) == .success, wid == window.id {
                    if window.state == .minimized {
                        AXUIElementSetAttributeValue(axWindow, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
                    }
                    AXUIElementSetAttributeValue(axWindow, kAXMainAttribute as CFString, kCFBooleanTrue)
                    AXUIElementPerformAction(axWindow, kAXRaiseAction as CFString)
                    break
                }
            }
        }
        if window.state == .hidden { NSRunningApplication(processIdentifier: window.pid)?.unhide() }
        // AXFrontmost works from a background app; NSRunningApplication.activate is a fallback.
        AXUIElementSetAttributeValue(axApp, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        NSRunningApplication(processIdentifier: window.pid)?.activate()
    }

    /// Capture thumbnails concurrently, delivering each one as soon as it's ready.
    /// Needs Screen Recording; without it SCShareableContent throws and we just keep app icons.
    static func captureThumbnails(for ids: [CGWindowID], maxWidth: CGFloat = 360,
                                  deliver: @escaping @MainActor (CGWindowID, NSImage) -> Void) async {
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        } catch {
            NSLog("Toolbox: no thumbnails (\(error.localizedDescription)) — grant Screen Recording")
            return
        }

        let wanted = Set(ids)
        await withTaskGroup(of: (CGWindowID, CGImage?).self) { group in
            for window in content.windows where wanted.contains(window.windowID) {
                group.addTask {
                    let filter = SCContentFilter(desktopIndependentWindow: window)
                    let config = SCStreamConfiguration()
                    let scale = min(1, maxWidth / max(window.frame.width, 1)) * 2 // 2x for Retina
                    config.width = max(1, Int(window.frame.width * scale))
                    config.height = max(1, Int(window.frame.height * scale))
                    config.showsCursor = false
                    let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                    return (window.windowID, image)
                }
            }
            for await (id, cg) in group {
                guard let cg, !Task.isCancelled else { continue }
                let image = NSImage(cgImage: cg, size: NSSize(width: cg.width / 2, height: cg.height / 2))
                await deliver(id, image)
            }
        }
    }
}
