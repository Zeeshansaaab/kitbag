import AppKit
import SwiftUI

struct CaptureToolbar: View {
    @ObservedObject var state: EditorState
    var onCommand: (ToolbarCommand) -> Void

    static let palette: [NSColor] = [.systemRed, .systemOrange, .systemYellow, .systemGreen,
                                     .systemBlue, .systemPurple, .white, .black]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Tool.allCases) { tool in
                ToolButton(symbol: tool.symbol, help: "\(tool.title)  (\(tool.key.uppercased()))", active: state.tool == tool) {
                    state.tool = tool
                }
            }

            separator

            ForEach(Array(Self.palette.enumerated()), id: \.offset) { _, color in
                Circle()
                    .fill(Color(nsColor: color))
                    .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
                    .frame(width: 15, height: 15)
                    .padding(3)
                    .background(Circle().strokeBorder(state.color == color ? Color.accentColor : .clear, lineWidth: 2))
                    .contentShape(Circle())
                    .onTapGesture { state.color = color }
            }

            separator

            ToolButton(symbol: "minus", help: "Thinner (scroll down)") { state.width = max(1, state.width - 1) }
            Text("\(Int(state.width))")
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .frame(width: 20)
                .help("Thickness / text size")
            ToolButton(symbol: "plus", help: "Thicker (scroll up)") { state.width = min(30, state.width + 1) }

            separator

            ToolButton(symbol: "arrow.uturn.backward", help: "Undo  (⌘Z)", disabled: !state.canUndo) { onCommand(.undo) }
            ToolButton(symbol: "arrow.uturn.forward", help: "Redo  (⇧⌘Z)", disabled: !state.canRedo) { onCommand(.redo) }

            separator

            ToolButton(symbol: "doc.on.doc", help: "Copy to clipboard  (↩ or ⌘C)") { onCommand(.copy) }
            ToolButton(symbol: "square.and.arrow.down", help: "Save to folder  (⌘S)") { onCommand(.save) }
            ToolButton(symbol: "folder", help: "Save as…  (⇧⌘S)") { onCommand(.saveAs) }
            ToolButton(symbol: "pin", help: "Pin on screen  (⌘P)") { onCommand(.pin) }
            ToolButton(symbol: "text.viewfinder", help: "Copy text in selection  (⌘T)") { onCommand(.ocr) }
            ToolButton(symbol: "xmark", help: "Close  (esc)") { onCommand(.cancel) }
        }
        .padding(6)
        .background(VisualEffectBackground(cornerRadius: 10))
        .fixedSize()
    }

    private var separator: some View {
        Rectangle().fill(.white.opacity(0.2)).frame(width: 1, height: 20).padding(.horizontal, 4)
    }
}

private struct ToolButton: View {
    let symbol: String
    let help: String
    var active = false
    var disabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 6).fill(active ? Color.accentColor.opacity(0.45) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .disabled(disabled)
        .opacity(disabled ? 0.35 : 1)
    }
}
