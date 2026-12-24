import AppKit
import Carbon
import SwiftUI

@MainActor
final class ClipboardViewModel: ObservableObject {
    @Published var query = "" { didSet { selected = 0 } }
    @Published var selected = 0
}

/// ⇧⌘V: searchable history. ↑↓ select, ↩ paste, ⌘P pin, ⌘⌫ delete, esc close.
@MainActor
final class ClipboardController {
    let store = ClipboardStore()
    private let vm = ClipboardViewModel()
    private let panel = FloatingPanel()
    private var keyMonitor: Any?
    private var resignObserver: Any?

    func setup() { store.start() }

    func toggle() { panel.isVisible ? dismiss() : show() }

    private var visibleItems: [ClipItem] { store.filtered(vm.query) }

    func show() {
        vm.query = ""
        vm.selected = 0
        // Fresh hosting view each time so the search field gets focus.
        panel.setRootView(ClipboardView(store: store, vm: vm) { [weak self] item in self?.paste(item) })
        panel.present(size: NSSize(width: 560, height: 440))

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let keyCode = Int(event.keyCode)
            let cmd = event.modifierFlags.contains(.command)
            let handled = MainActor.assumeIsolated { self?.handle(keyCode: keyCode, cmd: cmd) ?? false }
            return handled ? nil : event
        }
        resignObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification,
                                                                object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.dismiss() }
        }
    }

    private func handle(keyCode: Int, cmd: Bool) -> Bool {
        let items = visibleItems
        switch keyCode {
        case kVK_Escape: dismiss()
        case kVK_DownArrow: vm.selected = min(vm.selected + 1, max(items.count - 1, 0))
        case kVK_UpArrow: vm.selected = max(vm.selected - 1, 0)
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if items.indices.contains(vm.selected) { paste(items[vm.selected]) }
        case kVK_ANSI_P where cmd:
            if items.indices.contains(vm.selected) { store.togglePin(items[vm.selected]) }
        case kVK_Delete where cmd:
            if items.indices.contains(vm.selected) {
                store.delete(items[vm.selected])
                vm.selected = min(vm.selected, max(visibleItems.count - 1, 0))
            }
        default: return false
        }
        return true
    }

    private func paste(_ item: ClipItem) {
        store.copyToPasteboard(item)
        dismiss()
        // Panel is non-activating, so the previous app is still frontmost: send it ⌘V.
        guard Permissions.accessibility else { return } // without it, the item is just on the clipboard
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            let src = CGEventSource(stateID: .combinedSessionState)
            let down = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true)
            let up = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false)
            down?.flags = .maskCommand
            up?.flags = .maskCommand
            down?.post(tap: .cghidEventTap)
            up?.post(tap: .cghidEventTap)
        }
    }

    private func dismiss() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        keyMonitor = nil
        resignObserver = nil
        panel.orderOut(nil)
    }
}

// MARK: - View

struct ClipboardView: View {
    @ObservedObject var store: ClipboardStore
    @ObservedObject var vm: ClipboardViewModel
    var onPaste: (ClipItem) -> Void
    @FocusState private var searchFocused: Bool

    var body: some View {
        let items = store.filtered(vm.query)
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "doc.on.clipboard").foregroundStyle(.secondary)
                TextField("Search clipboard history", text: $vm.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 18))
                    .focused($searchFocused)
            }
            .padding(14)

            Divider()

            if items.isEmpty {
                Text(store.items.isEmpty ? "Copy something to start your history" : "No matches")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                ClipRow(item: item, selected: index == vm.selected)
                                    .id(item.id)
                                    .contentShape(Rectangle())
                                    .onTapGesture { onPaste(item) }
                                    .onHover { if $0 { vm.selected = index } }
                            }
                        }
                        .padding(6)
                    }
                    .onChange(of: vm.selected) { _, new in
                        if items.indices.contains(new) { proxy.scrollTo(items[new].id) }
                    }
                }
            }

            Divider()
            Text("↩ paste   ⌘P pin   ⌘⌫ delete   esc close")
                .font(.caption).foregroundStyle(.secondary)
                .padding(8)
        }
        .background(VisualEffectBackground(cornerRadius: 16))
        .onAppear { searchFocused = true }
    }
}

private struct ClipRow: View {
    let item: ClipItem
    let selected: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: item.pinned ? "pin.fill" : "text.alignleft")
                .foregroundStyle(item.pinned ? .orange : .secondary)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.text.trimmingCharacters(in: .whitespacesAndNewlines))
                    .lineLimit(2).font(.system(size: 13))
                Text([item.sourceApp, item.date.formatted(.relative(presentation: .named))]
                        .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.accentColor.opacity(0.3) : .clear))
    }
}
