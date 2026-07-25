import AppKit
import CoreGraphics

/// Injects text into whatever application currently has keyboard focus by
/// synthesizing Unicode keyboard events. Works across native apps, editors,
/// and web views without needing per-app Accessibility element access.
enum KeyboardInjector {
    /// Type an arbitrary string into the focused app.
    static func type(_ text: String) {
        guard !text.isEmpty else { return }
        let source = CGEventSource(stateID: .combinedSessionState)

        // Post in chunks: CGEventKeyboardSetUnicodeString handles multiple
        // UTF-16 units per event, but very long strings are safer split up.
        for scalarChunk in chunks(of: Array(text.utf16), size: 20) {
            guard let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
                  let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false)
            else { continue }
            var units = scalarChunk
            down.keyboardSetUnicodeString(stringLength: units.count, unicodeString: &units)
            up.keyboardSetUnicodeString(stringLength: units.count, unicodeString: &units)
            down.post(tap: .cgAnnotatedSessionEventTap)
            up.post(tap: .cgAnnotatedSessionEventTap)
        }
    }

    private static func chunks(of array: [UInt16], size: Int) -> [[UInt16]] {
        stride(from: 0, to: array.count, by: size).map {
            Array(array[$0..<min($0 + size, array.count)])
        }
    }
}
