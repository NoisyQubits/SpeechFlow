import AppKit

/// A small, non-activating floating panel that shows the live transcript and
/// recording state near the bottom center of the active screen.
final class OverlayWindow {
    private let panel: NSPanel
    private let label: NSTextField
    private let dot: NSView

    init() {
        let width: CGFloat = 520
        let height: CGFloat = 64
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .statusBar
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        let container = NSVisualEffectView(frame: panel.contentView!.bounds)
        container.autoresizingMask = [.width, .height]
        container.material = .hudWindow
        container.blendingMode = .behindWindow
        container.state = .active
        container.wantsLayer = true
        container.layer?.cornerRadius = 16
        container.layer?.masksToBounds = true

        dot = NSView(frame: NSRect(x: 20, y: height / 2 - 6, width: 12, height: 12))
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 6
        dot.layer?.backgroundColor = NSColor.systemRed.cgColor

        label = NSTextField(labelWithString: "Listening…")
        label.frame = NSRect(x: 44, y: 0, width: width - 60, height: height)
        label.font = .systemFont(ofSize: 16, weight: .medium)
        label.textColor = .labelColor
        label.lineBreakMode = .byTruncatingHead
        label.cell?.usesSingleLineMode = true
        label.alignment = .left

        container.addSubview(dot)
        container.addSubview(label)
        panel.contentView = container
    }

    func showListening() {
        DispatchQueue.main.async {
            self.label.stringValue = "Listening…"
            self.dot.layer?.backgroundColor = NSColor.systemRed.cgColor
            self.reposition()
            self.panel.orderFrontRegardless()
        }
    }

    func update(text: String) {
        DispatchQueue.main.async {
            self.label.stringValue = text.isEmpty ? "Listening…" : text
        }
    }

    func hide() {
        DispatchQueue.main.async {
            self.panel.orderOut(nil)
        }
    }

    private func reposition() {
        guard let screen = NSScreen.main else { return }
        let frame = screen.visibleFrame
        let size = panel.frame.size
        let x = frame.midX - size.width / 2
        let y = frame.minY + 120
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }
}
