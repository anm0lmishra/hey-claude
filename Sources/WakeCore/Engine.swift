import CSherpa
import Foundation

public let sampleRate = 16_000

public struct EngineError: LocalizedError {
    public let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

/// A phrase to listen for, spelled in the model's own word pieces.
public struct Phrase {
    let pieces: String, name: String, boost: Float, threshold: Float
    public init(_ pieces: String, name: String, boost: Float, threshold: Float) {
        (self.pieces, self.name, self.boost, self.threshold) = (pieces, name, boost, threshold)
    }
    var line: String { "\(pieces) :\(boost) #\(threshold) @\(name)" }
}

public enum Phrases {
    /// "Hey Claude", plus the ways the model tends to hear it across accents.
    /// Loose on purpose: the voice check afterwards does the strict filtering.
    public static let wake: [Phrase] = [
        "▁HE Y ▁C LA U DE", "▁HE Y ▁C LO U D", "▁HE Y ▁C LA W ED", "▁HE Y ▁C LA U D",
        "▁HE Y ▁C LO U DE", "▁HA Y ▁C LA U DE",
    ].map { Phrase($0, name: "WAKE", boost: 1.0, threshold: 0.20) }

    public static let answers: [Phrase] = {
        func make(_ name: String, _ list: [String]) -> [Phrase] {
            list.map { Phrase($0, name: name, boost: 1.5, threshold: 0.15) }
        }
        return make("LAST", ["▁LAST ▁SE S S ION", "▁LAST ▁ONE", "▁THE ▁LAST", "▁PRE V IOUS ▁SE S S ION",
                             "▁SAME ▁SE S S ION", "▁CON T IN U E", "▁RE U SE", "▁RE S U ME"])
            + make("NEW", ["▁NEW ▁SE S S ION", "▁NEW ▁ONE", "▁START ▁NEW", "▁A ▁NEW"])
            + make("CANCEL", ["▁CAN CE L", "▁NEVER ▁MIN D", "▁NEVER M IN D"])
    }()
}

public struct Detection {
    public let name: String
    /// Rough length of the phrase in seconds, from the first to the last word piece.
    public let duration: Double
}

/// Keyword spotting. Not thread safe: use each instance from one queue.
public final class KeywordSpotter {
    private let spotter: OpaquePointer
    private var stream: OpaquePointer

    public init(models: URL, phrases: [Phrase], searchWidth: Int = 4) throws {
        var strings: [UnsafeMutablePointer<CChar>] = []
        func c(_ s: String) -> UnsafePointer<CChar> {
            let p = strdup(s)!
            strings.append(p)
            return UnsafePointer(p)
        }
        defer { strings.forEach { free($0) } }
        func path(_ name: String) -> UnsafePointer<CChar> { c(models.appendingPathComponent(name).path) }

        let words = phrases.map(\.line).joined(separator: "\n")
        var config = SherpaOnnxKeywordSpotterConfig()
        config.feat_config = .init(sample_rate: Int32(sampleRate), feature_dim: 80)
        config.model_config.transducer = .init(
            encoder: path("kws-encoder.onnx"), decoder: path("kws-decoder.onnx"), joiner: path("kws-joiner.onnx"))
        config.model_config.tokens = path("tokens.txt")
        config.model_config.num_threads = 1
        config.model_config.provider = c("cpu")
        config.max_active_paths = Int32(searchWidth)
        config.num_trailing_blanks = 1
        config.keywords_score = 1.0
        config.keywords_threshold = 0.25
        config.keywords_buf = c(words)
        config.keywords_buf_size = Int32(words.utf8.count)
        guard let s = SherpaOnnxCreateKeywordSpotter(&config) else { throw EngineError("The wake-phrase model could not be loaded.") }
        guard let st = SherpaOnnxCreateKeywordStream(s) else {
            SherpaOnnxDestroyKeywordSpotter(s)
            throw EngineError("The wake-phrase model could not start.")
        }
        (spotter, stream) = (s, st)
    }

    deinit {
        SherpaOnnxDestroyOnlineStream(stream)
        SherpaOnnxDestroyKeywordSpotter(spotter)
    }

    public func feed(_ samples: [Float]) -> Detection? {
        SherpaOnnxOnlineStreamAcceptWaveform(stream, Int32(sampleRate), samples, Int32(samples.count))
        while SherpaOnnxIsKeywordStreamReady(spotter, stream) != 0 {
            SherpaOnnxDecodeKeywordStream(spotter, stream)
            guard let result = SherpaOnnxGetKeywordResult(spotter, stream) else { continue }
            defer { SherpaOnnxDestroyKeywordResult(result) }
            let name = result.pointee.keyword.map { String(cString: $0) } ?? ""
            guard !name.isEmpty else { continue }
            var duration = 0.0
            let count = Int(result.pointee.count)
            if count > 1, let t = result.pointee.timestamps { duration = Double(t[count - 1] - t[0]) }
            restart()
            return Detection(name: name, duration: duration)
        }
        return nil
    }

    /// Forgets everything heard so far.
    public func restart() {
        guard let fresh = SherpaOnnxCreateKeywordStream(spotter) else { return }
        SherpaOnnxDestroyOnlineStream(stream)
        stream = fresh
    }
}

/// Turns a piece of speech into a vector that describes who is speaking.
public final class SpeakerModel {
    private let extractor: OpaquePointer

    public init(models: URL) throws {
        let path = models.appendingPathComponent("speaker.onnx").path
        let made: OpaquePointer? = path.withCString { model in
            "cpu".withCString { provider in
                var config = SherpaOnnxSpeakerEmbeddingExtractorConfig(model: model, num_threads: 2, debug: 0, provider: provider)
                return SherpaOnnxCreateSpeakerEmbeddingExtractor(&config)
            }
        }
        guard let made else { throw EngineError("The voice-recognition model could not be loaded.") }
        extractor = made
    }

    deinit { SherpaOnnxDestroySpeakerEmbeddingExtractor(extractor) }

    public func embed(_ samples: [Float]) -> [Float]? {
        guard let stream = SherpaOnnxSpeakerEmbeddingExtractorCreateStream(extractor) else { return nil }
        defer { SherpaOnnxDestroyOnlineStream(stream) }
        let level = normalizedLevel(samples)
        SherpaOnnxOnlineStreamAcceptWaveform(stream, Int32(sampleRate), level, Int32(level.count))
        SherpaOnnxOnlineStreamInputFinished(stream)
        guard SherpaOnnxSpeakerEmbeddingExtractorIsReady(extractor, stream) != 0,
              let raw = SherpaOnnxSpeakerEmbeddingExtractorComputeEmbedding(extractor, stream) else { return nil }
        defer { SherpaOnnxSpeakerEmbeddingExtractorDestroyEmbedding(raw) }
        let n = Int(SherpaOnnxSpeakerEmbeddingExtractorDim(extractor))
        return unit(Array(UnsafeBufferPointer(start: raw, count: n)))
    }
}

func unit(_ v: [Float]) -> [Float] {
    let length = v.reduce(0) { $0 + $1 * $1 }.squareRoot()
    return length > 0 ? v.map { $0 / length } : v
}

func normalizedLevel(_ s: [Float]) -> [Float] {
    let peak = s.reduce(0) { max($0, abs($1)) }
    return peak > 0.001 ? s.map { $0 * 0.7 / peak } : s
}

public func rms(_ s: ArraySlice<Float>) -> Float {
    s.isEmpty ? 0 : (s.reduce(0) { $0 + $1 * $1 } / Float(s.count)).squareRoot()
}
