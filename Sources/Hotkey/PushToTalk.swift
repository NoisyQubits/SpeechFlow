import AppKit

/// Global hotkey driver.
///
/// Trigger: **double-tap the Right Shift key** (within `doubleTapWindow`) to
/// toggle dictation on/off. While active, **Esc** cancels the utterance.
///
/// To avoid false triggers while typing capitals, the double-tap only counts if
/// no other key was pressed between the two Right Shift taps.
///
/// Uses NSEvent global + local monitors (not a CGEventTap): they are simpler,
/// never get "disabled by timeout", and deliver reliably to an Accessibility-
/// trusted app. Requires the app to be trusted in System Settings → Privacy →
/// Accessibility.
final class PushToTalk {
    private static let rightShiftKeyCode: UInt16 = 60
    private static let escapeKeyCode: UInt16 = 53
    private static let doubleTapWindow: TimeInterval = 0.35

    /// Fired on a double-tap of Right Shift — caller toggles recording.
    var onToggle: (() -> Void)?
    /// Fired on Escape while recording is active.
    var onCancel: (() -> Void)?
    /// Whether recording is currently active (so Esc handling knows the state).
    var isActive: () -> Bool = { false }

    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var lastShiftDownTime: TimeInterval = 0
    private var shiftWasDown = false
    private var sawFirstEvent = false

    var isRunning: Bool { globalMonitor != nil }

    @discardableResult
    func start() -> Bool {
        if globalMonitor != nil { return true }

        let mask: NSEvent.EventTypeMask = [.flagsChanged, .keyDown]

        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            self?.handle(event)
        }
        // Local monitor so the hotkey also works when one of our own windows
        // (e.g. the debug window) is focused.
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            self?.handle(event)
            return event
        }

        Log.msg("NSEvent monitors installed (global + local).")
        return globalMonitor != nil
    }

    func stop() {
        if let m = globalMonitor { NSEvent.removeMonitor(m) }
        if let m = localMonitor { NSEvent.removeMonitor(m) }
        globalMonitor = nil
        localMonitor = nil
    }

    @discardableResult
    func restart() -> Bool {
        stop()
        return start()
    }

    private func handle(_ event: NSEvent) {
        if !sawFirstEvent {
            sawFirstEvent = true
            Log.msg("First keyboard event received — event delivery is working.")
        }

        switch event.type {
        case .flagsChanged:
            let isRightShift = event.keyCode == Self.rightShiftKeyCode
            let shiftDown = event.modifierFlags.contains(.shift)
            Log.event("flagsChanged keyCode=\(event.keyCode) shift=\(shiftDown)\(isRightShift ? " [RightShift]" : "")")
            guard isRightShift else { return }

            if shiftDown && !shiftWasDown {
                let now = ProcessInfo.processInfo.systemUptime
                let delta = now - lastShiftDownTime
                if delta <= Self.doubleTapWindow {
                    lastShiftDownTime = 0
                    Log.msg("Double-tap Right Shift detected (Δ=\(String(format: "%.2f", delta))s) → toggle.")
                    onToggle?()
                } else {
                    lastShiftDownTime = now
                    Log.event("Right Shift tap 1 registered — waiting for second tap…")
                }
            }
            shiftWasDown = shiftDown

        case .keyDown:
            Log.event("keyDown keyCode=\(event.keyCode)")
            // Any real keystroke between shift taps means it was not a clean
            // double-tap (e.g. typing a capital letter) — reset the timer.
            lastShiftDownTime = 0
            if event.keyCode == Self.escapeKeyCode, isActive() {
                Log.msg("Escape → cancel.")
                onCancel?()
            }

        default:
            break
        }
    }
}
