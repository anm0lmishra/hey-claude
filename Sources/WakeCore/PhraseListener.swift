import Foundation

/// Listens to a live stream for a set of phrases.
///
/// The model works best when it starts right as someone begins to speak, and poorly after a long silence.
/// So nothing runs while the room is quiet (which also saves battery), and each time speech begins the
/// detectors start fresh. Two of them run side by side: one follows the whole utterance, the other starts
/// again after every short pause, so "…anyway. Hey Claude" is caught too.
public final class PhraseListener {
    private let whole: KeywordSpotter, afterPause: KeywordSpotter
    private var recent = RecentAudio(seconds: 4)
    private var pending: [Float] = []
    private var floor: Float = 0.002
    private var quietFrames = 1000, loudFrames = 0
    private var active = false
    private static let frame = sampleRate / 50   // 20 ms

    public init(models: URL, phrases: [Phrase]) throws {
        whole = try KeywordSpotter(models: models, phrases: phrases, searchWidth: 12)
        afterPause = try KeywordSpotter(models: models, phrases: phrases, searchWidth: 12)
    }

    public func reset() {
        recent.clear(); pending.removeAll(); active = false; quietFrames = 1000; loudFrames = 0
    }

    /// Returns the phrase that was spotted and the audio of it being said.
    public func feed(_ samples: [Float]) -> (Detection, [Float])? {
        pending += samples
        var ready: [Float] = []
        while pending.count >= Self.frame {
            let f = Array(pending.prefix(Self.frame))
            pending.removeFirst(Self.frame)
            recent.append(f)
            let level = rms(f[...])
            // The floor drops quickly to a quieter room and creeps up slowly under steady noise.
            floor = level < floor ? floor * 0.9 + level * 0.1 : min(floor * 1.002, 0.03)
            let loud = level > max(floor * 2.5, 0.0012)
            if loud {
                loudFrames += 1
                if loudFrames == 2 {
                    if !active {
                        active = true
                        ready.removeAll()
                        whole.restart(); afterPause.restart()
                        if let d = whole.feed(preRoll(0.36)) ?? afterPause.feed(preRoll(0.22)) { return finish(d) }
                        quietFrames = 0
                        continue
                    } else if quietFrames >= 12 {
                        if let d = flush(&ready) { return finish(d) }
                        afterPause.restart()
                        if let d = afterPause.feed(preRoll(0.30)) { return finish(d) }
                        if let d = whole.feed(f) { return finish(d) }
                        quietFrames = 0
                        continue
                    }
                }
                if loudFrames >= 2 { quietFrames = 0 }
            } else {
                loudFrames = 0
                quietFrames += 1
            }
            guard active else { continue }
            ready += f
            if quietFrames > 45 {           // 0.9 s of quiet: go back to idling
                if let d = flush(&ready) { return finish(d) }
                active = false
            }
        }
        return flush(&ready).map(finish)
    }

    private func preRoll(_ seconds: Double) -> [Float] { normalize(recent.last(seconds: seconds)) }

    private func flush(_ ready: inout [Float]) -> Detection? {
        guard !ready.isEmpty else { return nil }
        let audio = normalize(ready)
        ready.removeAll()
        let a = whole.feed(audio), b = afterPause.feed(audio)
        return a ?? b
    }

    private var gain: Float = 1
    /// Brings quiet, far-away speech up to a level the model is used to.
    private func normalize(_ s: [Float]) -> [Float] {
        let loudest = recent.last(seconds: 1.5).reduce(Float(0)) { max($0, abs($1)) }
        let wanted = min(max(0.4 / max(loudest, 0.001), 1), 12)
        gain += (wanted - gain) * 0.5
        return s.map { max(-1, min(1, $0 * gain)) }
    }

    private func finish(_ d: Detection) -> (Detection, [Float]) {
        let phrase = recent.phrase(d)
        reset()
        return (d, phrase)
    }
}
