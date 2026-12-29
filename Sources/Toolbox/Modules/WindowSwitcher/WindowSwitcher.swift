import AppKit
import Carbon
import SwiftUI

enum SwitcherLayout {
    static let cardWidth: CGFloat = 220
    static let thumbHeight: CGFloat = 138
    static let cardHeight: CGFloat = thumbHeight + 40
    static let spacing: CGFloat = 12
    static let padding: CGFloat = 18
}

@MainActor
final class SwitcherModel: ObservableObject {
    @Published var windows: [WindowInfo] = []
    @Published var thumbnails: [CGWindowID: NSImage] = [:]
    @Published var selected = 0
    @Published var columns = 1
    @Published var needsScreenPermission = false
    /// Card under the mouse, highlighted only. It never changes `selected`, so hovering doesn't decide
    /// what opens when ⌥ is released. Stays nil until the mouse has really moved since the panel opened.
    @Published var hovered: Int?
    var mouseLocationAtOpen: CGPoint = .zero
    var mouseMovedSinceOpen = false

    func move(_ delta: Int) {
        guard !windows.isEmpty else { return }
        selected = (selected + delta + windows.count) % windows.count
    }
}

/// Most-recently-used window order. Screen stacking order isn't MRU (activating an app can raise
/// all its windows), so we track focus ourselves: on app switches, every second, and on each switch.
@MainActor
final class WindowMRU {
    private var order: [CGWindowID] = []
    private var timer: Timer?
    private var observer: Any?

    init() {
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.touchFocused() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.touchFocused() }
        }
    }

    func touch(_ id: CGWindowID) {
        order.removeAll { $0 == id }
        order.insert(id, at: 0)
        if order.count > 300 { order.removeLast() }
    }

    func touchFocused() {
        guard Permissions.accessibility, let id = WindowList.focusedWindowID(), order.first != id else { return }
        touch(id)
    }

    /// Known windows by recency first; never-focused ones after, in screen order.
    func sorted(_ windows: [WindowInfo]) -> [WindowInfo] {
        let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        return windows.enumerated().sorted { a, b in
            let ra = rank[a.element.id] ?? Int.max, rb = rank[b.element.id] ?? Int.max
            return ra != rb ? ra < rb : a.offset < b.offset
        }.map(\.element)
    }
}

/// AltTab-style switcher: hold ⌥, tap ⇥ to cycle (⇧ reverses), release ⌥ to switch.
/// Windows are ordered most-recently-used, so a quick ⌥⇥ toggles between the last two.
@MainActor
final class WindowSwitcher {
    private let model = SwitcherModel()
    private let panel = FloatingPanel()
    private var modifierPoll: Timer?
    private var keyMonitor: Any?
    private var thumbnailTask: Task<Void, Never>?
    /// Last known image per window, shown instantly on open (like AltTab) and refreshed in the background.
    private var thumbnailCache: [CGWindowID: NSImage] = [:]
    private var warmTimer: Timer?
    private let mru = WindowMRU()
    /// Modifiers that must stay held while the switcher is open (from the configured shortcut).
    private var holdFlags: NSEvent.ModifierFlags = [.option]

    func setup() {
        panel.setRootView(SwitcherView(model: model) { [weak self] index in
            self?.model.selected = index
            self?.commit()
        })

        // Keep the cache warm so even a quick ⌥⇥ tap shows real previews.
        refreshThumbnails(for: WindowList.fetch())
        warmTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.panel.isVisible else { return }
                self.refreshThumbnails(for: WindowList.fetch())
            }
        }
    }

    private func refreshThumbnails(for windows: [WindowInfo]) {
        guard Permissions.screenRecording else {
            NSLog("Toolbox: Screen Recording not granted — showing app icons instead of previews")
            return
        }
        thumbnailTask?.cancel()
        thumbnailTask = Task { [weak self] in
            await WindowList.captureThumbnails(for: windows.map(\.id)) { id, image in
                guard let self else { return }
                self.thumbnailCache[id] = image
                if self.panel.isVisible { self.model.thumbnails[id] = image }
            }
        }
    }

    func trigger(step: Int) {
        if panel.isVisible {
            model.move(step)
            return
        }
        guard Permissions.ensureAccessibility(prompt: true) else { return }

        mru.touchFocused()
        let windows = mru.sorted(WindowList.fetch())
        guard !windows.isEmpty else { return }
        holdFlags = (AppSettings.shared.shortcut(for: .switcher)?.eventFlags ?? .option).subtracting(.shift)

        model.needsScreenPermission = !Permissions.screenRecording
        model.windows = windows
        let liveIDs = Set(windows.map(\.id))
        thumbnailCache = thumbnailCache.filter { liveIDs.contains($0.key) } // drop closed windows
        model.thumbnails = thumbnailCache
        model.selected = 0
        model.hovered = nil
        model.mouseLocationAtOpen = NSEvent.mouseLocation
        model.mouseMovedSinceOpen = false
        model.move(step) // index 0 is the current window, so ⌥⇥ lands on the previously used one

        let size = panelSize(for: windows.count)
        panel.present(size: size)
        startTracking()

        refreshThumbnails(for: windows)
    }

    private func panelSize(for count: Int) -> NSSize {
        let screenWidth = (NSScreen.main?.visibleFrame.width ?? 1440) * 0.9
        let fit = Int((screenWidth - SwitcherLayout.padding * 2 + SwitcherLayout.spacing)
                      / (SwitcherLayout.cardWidth + SwitcherLayout.spacing))
        let columns = max(1, min(count, fit))
        let rows = Int(ceil(Double(count) / Double(columns)))
        model.columns = columns
        return NSSize(
            width: CGFloat(columns) * SwitcherLayout.cardWidth + CGFloat(columns - 1) * SwitcherLayout.spacing + SwitcherLayout.padding * 2,
            height: CGFloat(rows) * SwitcherLayout.cardHeight + CGFloat(rows - 1) * SwitcherLayout.spacing + SwitcherLayout.padding * 2
                + (model.needsScreenPermission ? 40 : 0)
        )
    }

    // Poll the global modifier state: reliable regardless of which app has focus.
    private func startTracking() {
        modifierPoll?.invalidate()
        modifierPoll = Timer.scheduledTimer(withTimeInterval: 0.025, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.holdFlags.isEmpty else { return }
                if !NSEvent.modifierFlags.contains(self.holdFlags) { self.commit() }
            }
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let keyCode = Int(event.keyCode)
            let handled = MainActor.assumeIsolated { () -> Bool in
                guard let self else { return false }
                switch keyCode {
                case kVK_Escape: self.dismiss()
                case kVK_Return: self.commit()
                case kVK_LeftArrow: self.model.move(-1)
                case kVK_RightArrow: self.model.move(1)
                case kVK_UpArrow: self.model.move(-self.model.columns)
                case kVK_DownArrow: self.model.move(self.model.columns)
                default: return false
                }
                return true
            }
            return handled ? nil : event
        }
    }

    private func commit() {
        guard panel.isVisible else { return }
        let target = model.windows.indices.contains(model.selected) ? model.windows[model.selected] : nil
        dismiss()
        if let target {
            mru.touch(target.id)
            WindowList.focus(target)
        }
    }

    private func dismiss() {
        modifierPoll?.invalidate()
        modifierPoll = nil
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        panel.orderOut(nil)
    }
}

// MARK: - Views

struct SwitcherView: View {
    @ObservedObject var model: SwitcherModel
    var onPick: (Int) -> Void

    var body: some View {
        VStack(spacing: 10) {
            if model.needsScreenPermission {
                Button {
                    Permissions.requestScreenRecording()
                    Permissions.openSettings(.screenRecording)
                } label: {
                    Label("Window previews need Screen Recording — click to enable, then relaunch Toolbox",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.orange)
                }
                .buttonStyle(.plain)
                .frame(height: 30)
            }
            grid
        }
        .padding(SwitcherLayout.padding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(VisualEffectBackground(cornerRadius: 18))
    }

    private var grid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(SwitcherLayout.cardWidth), spacing: SwitcherLayout.spacing),
                                 count: model.columns),
                  spacing: SwitcherLayout.spacing) {
            ForEach(Array(model.windows.enumerated()), id: \.element.id) { index, window in
                WindowCard(window: window, thumbnail: model.thumbnails[window.id],
                           selected: index == model.selected, hovered: index == model.hovered)
                    .contentShape(Rectangle())
                    // Only a click picks with the mouse. Hover only highlights and must not change the
                    // selection, or the window under a resting cursor gets chosen when ⌥ is released.
                    .onTapGesture { onPick(index) }
                    .onContinuousHover { phase in
                        switch phase {
                        case .active:
                            if !model.mouseMovedSinceOpen {
                                guard NSEvent.mouseLocation != model.mouseLocationAtOpen else { return }
                                model.mouseMovedSinceOpen = true
                            }
                            if model.hovered != index { model.hovered = index }
                        case .ended:
                            if model.hovered == index { model.hovered = nil }
                        }
                    }
            }
        }
    }
}

private struct WindowCard: View {
    let window: WindowInfo
    let thumbnail: NSImage?
    let selected: Bool
    let hovered: Bool

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(.black.opacity(0.15))
                if let thumbnail {
                    Image(nsImage: thumbnail).resizable().aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .padding(4)
                } else if let icon = window.icon {
                    Image(nsImage: icon).resizable().frame(width: 72, height: 72)
                }
            }
            .opacity(window.state == .normal ? 1 : 0.55)
            .overlay(alignment: .topTrailing) {
                if window.state != .normal {
                    Label(window.state == .minimized ? "Minimized" : "Hidden",
                          systemImage: window.state == .minimized ? "arrow.down.right.and.arrow.up.left" : "eye.slash")
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(Capsule().fill(.black.opacity(0.6)))
                        .foregroundStyle(.white)
                        .padding(6)
                }
            }
            .frame(height: SwitcherLayout.thumbHeight)

            HStack(spacing: 6) {
                if let icon = window.icon { Image(nsImage: icon).resizable().frame(width: 18, height: 18) }
                Text(window.displayTitle).font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .frame(height: 22)
        }
        .padding(6)
        .frame(width: SwitcherLayout.cardWidth, height: SwitcherLayout.cardHeight)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(selected ? Color.accentColor.opacity(0.35) : hovered ? Color.primary.opacity(0.10) : .clear)
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(
                    selected ? Color.accentColor : hovered ? Color.primary.opacity(0.35) : .clear, lineWidth: 2))
        )
        .help("\(window.appName) — \(window.displayTitle)")
    }
}
