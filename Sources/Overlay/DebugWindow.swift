import AppKit

/// A developer-facing window that shows live state and a scrolling event log,
/// with manual controls to exercise the audio → STT → typing pipeline without
/// the global hotkey.
final class DebugWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow!
    private let logView = NSTextView()
    private let statusLabel = NSTextField(labelWithString: "")
    private let levelBar = NSProgressIndicator()
    private let startStopButton = NSButton()

    var onStart: (() -> Void)?
    var onStop: (() -> Void)?

    private var lines: [String] = []
    private let maxLines = 500

    // Snapshot of current state, refreshed by AppDelegate.
    private var trusted = false
    private var micState = "unknown"
    private var modelState = "loading"
    private var monitorsOn = false
    private var recording = false
    private var level: Float = 0
    private var lastTranscript = ""

    override init() {
        super.init()
        build()
    }

    private func build() {
        let width: CGFloat = 640, height: CGFloat = 520
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "SpeechFlow — Debug"
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.center()

        let content = NSView(frame: window.contentView!.bounds)
        content.autoresizingMask = [.width, .height]

        // Status panel (top)
        statusLabel.frame = NSRect(x: 16, y: height - 132, width: width - 32, height: 116)
        statusLabel.autoresizingMask = [.width, .minYMargin]
        statusLabel.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        statusLabel.maximumNumberOfLines = 8
        statusLabel.lineBreakMode = .byWordWrapping
        content.addSubview(statusLabel)

        // Audio level bar
        levelBar.frame = NSRect(x: 16, y: height - 152, width: width - 32, height: 12)
        levelBar.autoresizingMask = [.width, .minYMargin]
        levelBar.isIndeterminate = false
        levelBar.minValue = 0
        levelBar.maxValue = 1
        levelBar.doubleValue = 0
        content.addSubview(levelBar)

        // Buttons row
        let buttonY: CGFloat = height - 190
        startStopButton.frame = NSRect(x: 16, y: buttonY, width: 160, height: 28)
        startStopButton.autoresizingMask = [.minYMargin]
        startStopButton.bezelStyle = .rounded
        startStopButton.title = "Start dictation"
        startStopButton.target = self
        startStopButton.action = #selector(toggleTapped)
        content.addSubview(startStopButton)

        let clearButton = NSButton(frame: NSRect(x: 186, y: buttonY, width: 100, height: 28))
        clearButton.autoresizingMask = [.minYMargin]
        clearButton.bezelStyle = .rounded
        clearButton.title = "Clear log"
        clearButton.target = self
        clearButton.action = #selector(clearTapped)
        content.addSubview(clearButton)

        let copyButton = NSButton(frame: NSRect(x: 296, y: buttonY, width: 100, height: 28))
        copyButton.autoresizingMask = [.minYMargin]
        copyButton.bezelStyle = .rounded
        copyButton.title = "Copy log"
        copyButton.target = self
        copyButton.action = #selector(copyTapped)
        content.addSubview(copyButton)

        // Log view (fills remaining space)
        let scroll = NSScrollView(frame: NSRect(x: 16, y: 16, width: width - 32, height: buttonY - 24))
        scroll.autoresizingMask = [.width, .height]
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        logView.isEditable = false
        logView.isRichText = false
        logView.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        logView.autoresizingMask = [.width]
        logView.isVerticallyResizable = true
        logView.textContainer?.widthTracksTextView = true
        scroll.documentView = logView
        content.addSubview(scroll)

        window.contentView = content
        refreshStatusLabel()
    }

    // MARK: - Public API (main thread)

    func show() {
        NSApp.setActivationPolicy(.regular)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func append(_ line: String) {
        lines.append(line)
        if lines.count > maxLines { lines.removeFirst(lines.count - maxLines) }
        logView.string = lines.joined(separator: "\n")
        logView.scrollToEndOfDocument(nil)
    }

    func updateState(trusted: Bool, mic: String, model: String, monitors: Bool,
                     recording: Bool, transcript: String) {
        self.trusted = trusted
        self.micState = mic
        self.modelState = model
        self.monitorsOn = monitors
        self.recording = recording
        self.lastTranscript = transcript
        startStopButton.title = recording ? "Stop dictation" : "Start dictation"
        refreshStatusLabel()
    }

    func updateLevel(_ level: Float) {
        self.level = level
        levelBar.doubleValue = Double(min(1, level * 4)) // scale for visibility
    }

    private func refreshStatusLabel() {
        func mark(_ ok: Bool) -> String { ok ? "✓" : "✗" }
        statusLabel.stringValue = """
        Accessibility trusted : \(mark(trusted)) \(trusted ? "yes" : "NO — hotkey will not receive events")
        Microphone            : \(micState)
        Model                 : \(modelState)
        Input monitors        : \(mark(monitorsOn)) \(monitorsOn ? "installed" : "not installed")
        Recording             : \(recording ? "● LIVE" : "idle")
        Last transcript       : \(lastTranscript.isEmpty ? "—" : lastTranscript)
        """
    }

    // MARK: - Actions

    @objc private func toggleTapped() {
        if recording { onStop?() } else { onStart?() }
    }

    @objc private func clearTapped() {
        lines.removeAll()
        logView.string = ""
    }

    @objc private func copyTapped() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
    }

    // Keep the app a menu-bar agent again once the debug window closes.
    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}
