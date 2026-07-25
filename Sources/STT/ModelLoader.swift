import Foundation

/// Locates the moonshine model directory on disk.
///
/// Search order:
///   1. ~/Library/Application Support/SpeechFlow/moonshine-base
///   2. SPEECHFLOW_MODEL_DIR environment variable
///
/// If nothing is found, `ModelDownloader` fetches it on first run.
enum ModelLoader {
    struct Model {
        let preprocessor: String
        let encoder: String
        let uncachedDecoder: String
        let cachedDecoder: String
        let tokens: String
    }

    /// The canonical install location for the model.
    static var installDir: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/SpeechFlow/moonshine-base")
    }

    static func locate() -> Model? {
        let fm = FileManager.default

        var candidates: [String] = [installDir.path]

        if let env = ProcessInfo.processInfo.environment["SPEECHFLOW_MODEL_DIR"] {
            candidates.append(env)
        }

        for dir in candidates {
            let preprocessor = dir + "/preprocess.onnx"
            let encoder = dir + "/encode.int8.onnx"
            let uncached = dir + "/uncached_decode.int8.onnx"
            let cached = dir + "/cached_decode.int8.onnx"
            let tokens = dir + "/tokens.txt"

            if fm.fileExists(atPath: preprocessor),
               fm.fileExists(atPath: encoder),
               fm.fileExists(atPath: uncached),
               fm.fileExists(atPath: cached),
               fm.fileExists(atPath: tokens) {
                NSLog("[SpeechFlow] Using model at \(dir)")
                return Model(
                    preprocessor: preprocessor,
                    encoder: encoder,
                    uncachedDecoder: uncached,
                    cachedDecoder: cached,
                    tokens: tokens
                )
            }
        }

        NSLog("[SpeechFlow] No model found. Searched: \(candidates)")
        return nil
    }
}
