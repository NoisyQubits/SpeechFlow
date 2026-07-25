import AVFoundation

/// Captures microphone audio via AVAudioEngine and converts it to 16 kHz mono
/// Float32 PCM, accumulating samples for the current utterance.
final class AudioCapture {
    private let engine = AVAudioEngine()
    private var converter: AVAudioConverter?
    private let targetFormat: AVAudioFormat
    private let lock = NSLock()
    private var buffer: [Float] = []
    private var running = false

    /// Called on the audio thread with the instantaneous input level (0...1).
    var onLevel: ((Float) -> Void)?

    init() {
        targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 16_000,
            channels: 1,
            interleaved: false
        )!
    }

    /// Snapshot of samples accumulated so far.
    func currentSamples() -> [Float] {
        lock.lock(); defer { lock.unlock() }
        return buffer
    }

    func start() throws {
        guard !running else { return }
        lock.lock(); buffer.removeAll(keepingCapacity: true); lock.unlock()

        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        Log.msg("Audio input format: \(inputFormat.sampleRate) Hz, \(inputFormat.channelCount) ch")
        if inputFormat.sampleRate == 0 || inputFormat.channelCount == 0 {
            Log.msg("Input format is invalid (0 Hz / 0 ch) — mic permission likely denied.")
        }
        converter = AVAudioConverter(from: inputFormat, to: targetFormat)

        input.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] pcm, _ in
            self?.process(pcm)
        }

        engine.prepare()
        try engine.start()
        running = true
    }

    /// Peak absolute amplitude across all captured samples (0 = pure silence).
    func peakAmplitude() -> Float {
        lock.lock(); defer { lock.unlock() }
        var peak: Float = 0
        for s in buffer { peak = max(peak, abs(s)) }
        return peak
    }

    func stop() {
        guard running else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        running = false
    }

    private func process(_ pcm: AVAudioPCMBuffer) {
        guard let converter else { return }

        let ratio = targetFormat.sampleRate / pcm.format.sampleRate
        let capacity = AVAudioFrameCount(Double(pcm.frameLength) * ratio) + 1
        guard let out = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else { return }

        var fed = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if fed {
                status.pointee = .noDataNow
                return nil
            }
            fed = true
            status.pointee = .haveData
            return pcm
        }
        if let error {
            NSLog("[SpeechFlow] convert error: \(error)")
            return
        }

        let n = Int(out.frameLength)
        guard n > 0, let ch = out.floatChannelData?[0] else { return }

        var peak: Float = 0
        for i in 0..<n { peak = max(peak, abs(ch[i])) }
        onLevel?(peak)

        lock.lock()
        buffer.append(contentsOf: UnsafeBufferPointer(start: ch, count: n))
        lock.unlock()
    }
}
