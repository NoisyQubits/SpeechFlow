import AppKit

/// Fetches the Moonshine model on first run (it is not bundled, to keep the app
/// download small) and installs it to `ModelLoader.installDir`. Shows a small
/// progress window while downloading.
final class ModelDownloader: NSObject, URLSessionDownloadDelegate {
    static let modelURL = URL(string:
        "https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/sherpa-onnx-moonshine-base-en-int8.tar.bz2")!
    /// Directory name inside the tarball.
    static let archiveTopDir = "sherpa-onnx-moonshine-base-en-int8"

    private var completion: ((Result<Void, Error>) -> Void)?
    private var window: NSWindow?
    private var bar: NSProgressIndicator?
    private var label: NSTextField?

    /// If the model is already present, calls completion immediately. Otherwise
    /// downloads + extracts it, showing progress.
    func ensure(completion: @escaping (Result<Void, Error>) -> Void) {
        if ModelLoader.locate() != nil {
            completion(.success(()))
            return
        }
        self.completion = completion
        Log.msg("Model not found — downloading Moonshine base model (~370 MB) on first run.")
        showWindow()

        let session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
        session.downloadTask(with: Self.modelURL).resume()
    }

    // MARK: - Progress window

    private func showWindow() {
        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 130),
            styleMask: [.titled], backing: .buffered, defer: false)
        w.title = "SpeechFlow — First-time setup"
        w.center()
        w.isReleasedWhenClosed = false

        let content = NSView(frame: w.contentView!.bounds)

        let title = NSTextField(labelWithString: "Downloading speech model (~370 MB)…")
        title.frame = NSRect(x: 20, y: 82, width: 420, height: 20)
        title.font = .systemFont(ofSize: 14, weight: .medium)
        content.addSubview(title)

        let detail = NSTextField(labelWithString: "This happens once. The model runs fully offline afterwards.")
        detail.frame = NSRect(x: 20, y: 58, width: 420, height: 18)
        detail.font = .systemFont(ofSize: 11)
        detail.textColor = .secondaryLabelColor
        content.addSubview(detail)

        let bar = NSProgressIndicator(frame: NSRect(x: 20, y: 28, width: 420, height: 16))
        bar.isIndeterminate = false
        bar.minValue = 0; bar.maxValue = 1; bar.doubleValue = 0
        content.addSubview(bar)
        self.bar = bar
        self.label = detail

        w.contentView = content
        NSApp.setActivationPolicy(.regular)
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = w
    }

    private func closeWindow() {
        window?.orderOut(nil)
        window = nil
        NSApp.setActivationPolicy(.accessory)
    }

    // MARK: - URLSessionDownloadDelegate

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let fraction = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        let mb = Double(totalBytesWritten) / 1_048_576
        let totalMB = Double(totalBytesExpectedToWrite) / 1_048_576
        DispatchQueue.main.async {
            self.bar?.doubleValue = fraction
            self.label?.stringValue = String(format: "%.0f / %.0f MB", mb, totalMB)
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        // Move off the temporary location before the delegate returns.
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("speechflow-model-\(UUID().uuidString).tar.bz2")
        do {
            try FileManager.default.moveItem(at: location, to: tmp)
        } catch {
            finish(.failure(error))
            return
        }
        DispatchQueue.global(qos: .userInitiated).async { self.extract(tmp) }
        session.finishTasksAndInvalidate()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { finish(.failure(error)) }
    }

    // MARK: - Extraction

    private func extract(_ archive: URL) {
        let fm = FileManager.default
        let workDir = fm.temporaryDirectory.appendingPathComponent("speechflow-extract-\(UUID().uuidString)")
        do {
            try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: workDir); try? fm.removeItem(at: archive) }

            DispatchQueue.main.async { self.label?.stringValue = "Extracting…" }

            // macOS `tar` uses libarchive and handles .tar.bz2 natively.
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
            proc.arguments = ["-xjf", archive.path, "-C", workDir.path]
            try proc.run()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else {
                throw NSError(domain: "SpeechFlow", code: 1,
                              userInfo: [NSLocalizedDescriptionKey: "tar failed with status \(proc.terminationStatus)"])
            }

            let extracted = workDir.appendingPathComponent(Self.archiveTopDir)
            guard fm.fileExists(atPath: extracted.path) else {
                throw NSError(domain: "SpeechFlow", code: 2,
                              userInfo: [NSLocalizedDescriptionKey: "Unexpected archive layout (missing \(Self.archiveTopDir))"])
            }

            let dest = ModelLoader.installDir
            try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
            try fm.moveItem(at: extracted, to: dest)

            Log.msg("Model installed to \(dest.path).")
            finish(.success(()))
        } catch {
            Log.msg("Model install FAILED: \(error.localizedDescription)")
            finish(.failure(error))
        }
    }

    private func finish(_ result: Result<Void, Error>) {
        DispatchQueue.main.async {
            self.closeWindow()
            self.completion?(result)
            self.completion = nil
        }
    }
}
