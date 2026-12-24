import Foundation

/// What is remembered about the owner's voice: numbers only, never a recording.
public struct Voiceprint: Codable {
    public var samples: [[Float]]
    /// The owner saying "last session" and "new session", by answer name.
    public var answers: [String: [[Float]]]
    /// Lowest score that counts as the owner. Set from their own samples at enrollment.
    public var threshold: Float

    /// Lower than for the wake phrase, because answers can be worded in several ways.
    public static let answerBar: Float = 0.45
    public static let floor: Float = 0.55, ceiling: Float = 0.68

    /// Builds a voiceprint, setting the bar from how much the owner's samples vary among themselves.
    public init(samples: [[Float]], answers: [String: [[Float]]] = [:]) {
        self.samples = samples
        self.answers = answers
        let own = samples.indices.map { i in
            Self.score(samples[i], against: samples.enumerated().filter { $0.offset != i }.map(\.element))
        }.sorted()
        let typicalLow = own.count > 2 ? own[1] : (own.first ?? Self.ceiling)
        threshold = min(max(typicalLow - 0.10, Self.floor), Self.ceiling)
    }

    /// 1 is identical; different people usually land well under the threshold.
    public func score(_ v: [Float]) -> Float { Self.score(v, against: samples) }

    /// Compares an answer with how the owner says answers, and with their "Hey Claude".
    public func answerScore(_ v: [Float]) -> Float {
        answers.values.map { Self.score(v, against: $0) }.reduce(score(v), max)
    }

    static func score(_ v: [Float], against samples: [[Float]]) -> Float {
        guard let first = samples.first else { return 0 }
        var mean = [Float](repeating: 0, count: first.count)
        for s in samples { for i in mean.indices { mean[i] += s[i] } }
        return zip(unit(mean), v).reduce(0) { $0 + $1.0 * $1.1 }
    }
}

/// Keeps the last few seconds of audio in memory so the phrase can be cut out once it is spotted.
public struct RecentAudio {
    private var buffer: [Float] = []
    private let capacity: Int
    public init(seconds: Double) { capacity = Int(seconds * Double(sampleRate)) }

    public mutating func append(_ s: [Float]) {
        buffer.append(contentsOf: s)
        if buffer.count > capacity { buffer.removeFirst(buffer.count - capacity) }
    }
    public mutating func clear() { buffer.removeAll(keepingCapacity: true) }

    public func last(seconds: Double) -> [Float] { Array(buffer.suffix(Int(seconds * Double(sampleRate)))) }

    /// The spoken phrase, with the quiet before and after removed.
    public func phrase(_ d: Detection) -> [Float] {
        let window = last(seconds: min(max(d.duration + 0.9, 1.2), 2.2))
        let step = sampleRate / 100
        let levels = stride(from: 0, to: window.count - step, by: step).map { rms(window[$0..<$0 + step]) }
        guard let peak = levels.max(), peak > 0,
              let a = levels.firstIndex(where: { $0 > peak * 0.06 }),
              let b = levels.lastIndex(where: { $0 > peak * 0.06 }) else { return window }
        return Array(window[max(0, (a - 5) * step)..<min(window.count, (b + 6) * step)])
    }
}
