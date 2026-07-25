import Foundation

/// Thin wrapper around the sherpa-onnx offline Moonshine recognizer.
///
/// Moonshine is a non-streaming model, so "streaming" is emulated: we hold the
/// recognizer alive and decode a growing buffer of samples on demand — cheaply
/// enough (~100-300 ms for a few seconds of audio) to drive a live overlay.
final class SherpaRecognizer {
    private let recognizer: SherpaOnnxOfflineRecognizer

    init?(model: ModelLoader.Model) {
        let moonshine = sherpaOnnxOfflineMoonshineModelConfig(
            preprocessor: model.preprocessor,
            encoder: model.encoder,
            uncachedDecoder: model.uncachedDecoder,
            cachedDecoder: model.cachedDecoder
        )
        let modelConfig = sherpaOnnxOfflineModelConfig(
            tokens: model.tokens,
            numThreads: 2,
            debug: 0,
            moonshine: moonshine
        )
        let featConfig = sherpaOnnxFeatureConfig()
        var config = sherpaOnnxOfflineRecognizerConfig(
            featConfig: featConfig,
            modelConfig: modelConfig
        )
        self.recognizer = SherpaOnnxOfflineRecognizer(config: &config)
    }

    /// Decode PCM samples (16 kHz, mono, normalized to [-1, 1]).
    func transcribe(samples: [Float], sampleRate: Int = 16_000) -> String {
        guard !samples.isEmpty else { return "" }
        let result = recognizer.decode(samples: samples, sampleRate: sampleRate)
        return result.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
