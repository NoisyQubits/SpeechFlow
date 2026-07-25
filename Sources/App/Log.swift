import Foundation

/// Minimal logger. Writes durable lines to a file, mirrors to NSLog, and
/// broadcasts every line to an optional live observer (the debug window).
enum Log {
    /// Set by the debug window to receive every line on the main thread.
    static var onLine: ((String) -> Void)?

    private static let url: URL = {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/SpeechFlow")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("speechflow.log")
    }()

    private static let queue = DispatchQueue(label: "speechflow.log")
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    /// Durable log line: file + NSLog + live observer.
    static func msg(_ s: String) {
        emit(s, toFile: true)
    }

    /// High-frequency event line: live observer only (not written to file).
    static func event(_ s: String) {
        emit(s, toFile: false)
    }

    private static func emit(_ s: String, toFile: Bool) {
        let stamped = "[\(formatter.string(from: Date()))] \(s)"
        NSLog("[SpeechFlow] \(s)")

        let observer = onLine
        if observer != nil {
            DispatchQueue.main.async { observer?(stamped) }
        }

        guard toFile else { return }
        let line = stamped + "\n"
        queue.async {
            if let data = line.data(using: .utf8) {
                if let handle = try? FileHandle(forWritingTo: url) {
                    handle.seekToEndOfFile()
                    handle.write(data)
                    try? handle.close()
                } else {
                    try? data.write(to: url)
                }
            }
        }
    }
}
