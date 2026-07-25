import AppKit
import AVFoundation

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let audio = AudioCapture()
    private let overlay = OverlayWindow()
    private let debug = DebugWindow()
    private let ptt = PushToTalk()
    private var recognizer: SherpaRecognizer?
    private var modelDownloader: ModelDownloader?

    private let decodeQueue = DispatchQueue(label: "speechflow.decode", qos: .userInitiated)
    private var partialTimer: DispatchSourceTimer?
    private var stateTimer: Timer?
    private var decoding = false
    private var isRecording = false
    private var cancelled = false
    private var lastTranscript = ""
    private var silentAlertShown = false
    private var accessibilityRetryTimer: DispatchSourceTimer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusItem()
        setupDebug()
        loadModel()
        requestMicrophone()
        setupHotkey()
    }

    // MARK: - Debug window

    private func setupDebug() {
        Log.onLine = { [weak self] line in self?.debug.append(line) }
        debug.onStart = { [weak self] in self?.startRecording() }
        debug.onStop = { [weak self] in self?.finishRecording() }

        audio.onLevel = { [weak self] level in
            DispatchQueue.main.async { self?.debug.updateLevel(level) }
        }

        // Periodically push current state into the debug window.
        stateTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.refreshDebugState()
        }
        Log.msg("SpeechFlow launched. Build \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] ?? "?").")

        // The debug window is available on demand from the menu bar
        // ("Open Debug Window…", ⌘D). Set SPEECHFLOW_DEBUG=1 to auto-open it.
        if ProcessInfo.processInfo.environment["SPEECHFLOW_DEBUG"] == "1" {
            DispatchQueue.main.async { [weak self] in self?.debug.show() }
        }
    }

    private func refreshDebugState() {
        debug.updateState(
            trusted: AXIsProcessTrusted(),
            mic: micStateString(),
            model: recognizer == nil ? "loading…" : "loaded ✓",
            monitors: ptt.isRunning,
            recording: isRecording,
            transcript: lastTranscript
        )
    }

    private func micStateString() -> String {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return "authorized ✓"
        case .denied: return "DENIED ✗"
        case .restricted: return "restricted ✗"
        case .notDetermined: return "not determined"
        @unknown default: return "unknown"
        }
    }

    @objc private func openDebug() {
        debug.show()
        refreshDebugState()
    }

    // MARK: - Menu bar

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "mic", accessibilityDescription: "SpeechFlow")
            button.image?.isTemplate = true
        }
        rebuildMenu(status: "Ready")
    }

    private func rebuildMenu(status: String) {
        let menu = NSMenu()
        menu.addItem(withTitle: "SpeechFlow — \(status)", action: nil, keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Double-tap Right ⇧ Shift to start / stop", action: nil, keyEquivalent: "")
        menu.addItem(withTitle: "Press Esc while active to cancel", action: nil, keyEquivalent: "")
        let trusted = AXIsProcessTrusted()
        menu.addItem(withTitle: trusted ? "Accessibility: granted ✓" : "Accessibility: NOT granted ✗",
                     action: #selector(openAccessibility), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Open Debug Window…",
                     action: #selector(openDebug), keyEquivalent: "d")
        menu.addItem(withTitle: "Open Accessibility Settings…",
                     action: #selector(openAccessibility), keyEquivalent: "")
        menu.addItem(withTitle: "Open Microphone Settings…",
                     action: #selector(openMicrophone), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit SpeechFlow", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
    }

    private func setStatus(_ status: String) {
        DispatchQueue.main.async { self.rebuildMenu(status: status) }
    }

    private func setIconActive(_ active: Bool) {
        DispatchQueue.main.async {
            let name = active ? "mic.fill" : "mic"
            self.statusItem.button?.image = NSImage(systemSymbolName: name, accessibilityDescription: "SpeechFlow")
            self.statusItem.button?.image?.isTemplate = true
        }
    }

    // MARK: - Setup

    private func loadModel() {
        setStatus("Preparing model…")
        let downloader = ModelDownloader()
        modelDownloader = downloader
        downloader.ensure { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let error):
                self.setStatus("Model download failed")
                self.alert("Couldn't download the speech model",
                           "\(error.localizedDescription)\n\nCheck your internet connection and relaunch SpeechFlow.")
            case .success:
                guard let model = ModelLoader.locate() else {
                    self.setStatus("Model not found")
                    return
                }
                self.decodeQueue.async {
                    let rec = SherpaRecognizer(model: model)
                    DispatchQueue.main.async {
                        self.recognizer = rec
                        self.setStatus(rec == nil ? "Recognizer failed" : "Ready")
                    }
                }
            }
        }
    }

    private func requestMicrophone() {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            break
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { _ in }
        default:
            setStatus("Mic denied")
        }
    }

    private func setupHotkey() {
        ptt.onToggle = { [weak self] in self?.toggleRecording() }
        ptt.onCancel = { [weak self] in self?.cancelRecording() }
        ptt.isActive = { [weak self] in self?.isRecording ?? false }

        // Monitors install regardless, but macOS only delivers events to an
        // Accessibility-trusted app. The real signal is AXIsProcessTrusted().
        ptt.start()

        if AXIsProcessTrusted() {
            Log.msg("Accessibility trusted at launch — hotkey live (double-tap Right Shift).")
            setStatus(recognizer == nil ? "Loading…" : "Ready")
            return
        }

        Log.msg("Not Accessibility-trusted — prompting and polling for grant.")
        setStatus("Needs Accessibility")
        promptAccessibility()

        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + 1.5, repeating: 1.5)
        timer.setEventHandler { [weak self] in
            guard let self else { timer.cancel(); return }
            guard AXIsProcessTrusted() else { return }
            // Reinstall monitors so event delivery starts without a relaunch.
            self.ptt.restart()
            Log.msg("Accessibility granted — monitors reinstalled, hotkey live.")
            self.setStatus(self.recognizer == nil ? "Loading…" : "Ready")
            timer.cancel()
        }
        accessibilityRetryTimer = timer
        timer.resume()
    }

    private func toggleRecording() {
        if isRecording {
            finishRecording()
        } else {
            startRecording()
        }
    }

    // MARK: - Recording lifecycle

    private func startRecording() {
        guard !isRecording else { return }
        guard recognizer != nil else {
            Log.msg("startRecording ignored — recognizer not loaded yet.")
            return
        }

        // Gate on microphone permission — otherwise the engine runs but only
        // delivers silent buffers.
        let micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        Log.msg("Mic permission at record start: \(micStateString())")
        switch micStatus {
        case .authorized:
            break
        case .notDetermined:
            Log.msg("Requesting microphone permission…")
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                Log.msg("Microphone permission \(granted ? "granted" : "denied") by user.")
            }
            return
        case .denied, .restricted:
            Log.msg("Microphone permission is denied — opening Microphone settings.")
            alert("Microphone access needed",
                  "SpeechFlow can't hear your mic. Enable SpeechFlow under System Settings → Privacy & Security → Microphone, then try again.")
            openMicrophone()
            return
        @unknown default:
            break
        }

        isRecording = true
        cancelled = false
        do {
            try audio.start()
        } catch {
            isRecording = false
            Log.msg("Audio start FAILED: \(error.localizedDescription)")
            setStatus("Mic error")
            return
        }
        Log.msg("Recording started — capturing microphone.")
        setIconActive(true)
        setStatus("Listening…")
        overlay.showListening()
        startPartialTimer()
    }

    private func finishRecording() {
        guard isRecording else { return }
        isRecording = false
        stopPartialTimer()
        audio.stop()
        setIconActive(false)

        let samples = audio.currentSamples()
        let seconds = Double(samples.count) / 16_000.0
        let peak = audio.peakAmplitude()
        Log.msg("Recording stopped — \(samples.count) samples (\(String(format: "%.1f", seconds))s), peak amplitude=\(String(format: "%.4f", peak)).")
        if peak < 0.001 {
            Log.msg("⚠️ Captured audio is SILENT (peak≈0). Mic isn't delivering signal — check Microphone permission and input device.")
            if !silentAlertShown {
                silentAlertShown = true
                alert("No audio detected",
                      "The captured audio was silent. If SpeechFlow is not listed (or is off) under System Settings → Privacy & Security → Microphone, enable it and restart SpeechFlow.")
                openMicrophone()
            }
        }
        overlay.update(text: "Transcribing…")

        decodeQueue.async { [weak self] in
            guard let self, let rec = self.recognizer else { return }
            let text = rec.transcribe(samples: samples)
            DispatchQueue.main.async {
                self.overlay.hide()
                self.setStatus("Ready")
                self.lastTranscript = text
                Log.msg("Final transcript: \"\(text)\"")
                guard !self.cancelled, !text.isEmpty else {
                    Log.msg(self.cancelled ? "Cancelled — not typing." : "Empty transcript — nothing to type.")
                    return
                }
                KeyboardInjector.type(text + " ")
                Log.msg("Typed \(text.count) chars into focused app.")
            }
        }
    }

    private func cancelRecording() {
        guard isRecording else { return }
        isRecording = false
        cancelled = true
        stopPartialTimer()
        audio.stop()
        setIconActive(false)
        overlay.hide()
        setStatus("Ready")
    }

    // MARK: - Live partials

    private func startPartialTimer() {
        let timer = DispatchSource.makeTimerSource(queue: decodeQueue)
        timer.schedule(deadline: .now() + 0.6, repeating: 0.6)
        timer.setEventHandler { [weak self] in
            guard let self, self.isRecording, !self.decoding, let rec = self.recognizer else { return }
            self.decoding = true
            let samples = self.audio.currentSamples()
            let text = rec.transcribe(samples: samples)
            self.decoding = false
            if self.isRecording {
                self.overlay.update(text: text)
            }
        }
        partialTimer = timer
        timer.resume()
    }

    private func stopPartialTimer() {
        partialTimer?.cancel()
        partialTimer = nil
    }

    // MARK: - Permissions helpers

    private func promptAccessibility() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
    }

    @objc private func openAccessibility() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    @objc private func openMicrophone() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
    }

    private func alert(_ title: String, _ message: String) {
        DispatchQueue.main.async {
            let a = NSAlert()
            a.messageText = title
            a.informativeText = message
            a.runModal()
        }
    }
}
