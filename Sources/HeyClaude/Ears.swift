import AVFoundation
import WakeCore

/// Owns the microphone and the on-device models. All audio stays in memory and is dropped after a few seconds.
final class Ears {
    enum Mode { case ignore, wake, answer, learnWake, learnAnswer }
    enum Event {
        case loaded, failed(String), stopped
        case wake(score: Float, isOwner: Bool)
        case answer(String)
        case sample(String, [Float])
        case level(Float)
    }

    var onEvent: @MainActor (Event) -> Void = { _ in }
    private let queue = DispatchQueue(label: "ears", qos: .userInitiated)
    private var engine: AVAudioEngine?
    private var watcher: NSObjectProtocol?
    private var wake: PhraseListener?, answers: PhraseListener?, speaker: SpeakerModel?
    private var mode = Mode.ignore
    private var voiceprint: Voiceprint?

    func load(models: URL) {
        queue.async { [self] in
            do {
                wake = try PhraseListener(models: models, phrases: Phrases.wake)
                answers = try PhraseListener(models: models, phrases: Phrases.answers)
                speaker = try SpeakerModel(models: models)
                send(.loaded)
            } catch { send(.failed(error.localizedDescription)) }
        }
    }

    func use(_ v: Voiceprint?) { queue.async { self.voiceprint = v } }

    func listen(for new: Mode) {
        queue.async { [self] in
            mode = new
            wake?.reset(); answers?.reset()
            #if REHEARSAL
            return
            #else
            guard engine == nil else { return }
            do { try open() } catch { close(); send(.failed(error.localizedDescription)) }
            #endif
        }
    }

    #if REHEARSAL
    func play(_ samples: [Float]) {
        queue.async { for i in stride(from: 0, to: samples.count, by: 1600) { self.hear(Array(samples[i..<min(i + 1600, samples.count)])) } }
    }
    #endif

    /// Lets go of the microphone completely, so the orange dot goes away.
    func stop() { queue.async { self.close() } }

    private func open() throws {
        struct NoMicrophone: LocalizedError { var errorDescription: String? { "No microphone was found." } }
        let e = AVAudioEngine()
        let from = e.inputNode.outputFormat(forBus: 0)
        guard from.sampleRate > 0, from.channelCount > 0,
              let to = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(sampleRate), channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: from, to: to) else { throw NoMicrophone() }
        e.inputNode.installTap(onBus: 0, bufferSize: 4096, format: from) { [weak self] buffer, _ in
            let room = AVAudioFrameCount(Double(buffer.frameLength) * to.sampleRate / from.sampleRate) + 64
            guard let out = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: room) else { return }
            var given = false
            converter.convert(to: out, error: nil) { _, status in
                status.pointee = given ? .noDataNow : .haveData
                given = true
                return buffer
            }
            guard out.frameLength > 0, let data = out.floatChannelData else { return }
            let samples = Array(UnsafeBufferPointer(start: data[0], count: Int(out.frameLength)))
            self?.queue.async { self?.hear(samples) }
        }
        e.prepare()
        try e.start()
        engine = e
        // Plugging in headphones or changing the input ends the stream; the app then starts it again.
        watcher = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: e, queue: nil) { [weak self] _ in
            self?.queue.async { self?.close(); self?.send(.stopped) }
        }
    }

    private func close() {
        if let watcher { NotificationCenter.default.removeObserver(watcher) }
        watcher = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        mode = .ignore
        wake?.reset(); answers?.reset()
    }

    private func hear(_ samples: [Float]) {
        switch mode {
        case .ignore: return
        case .wake:
            guard let (_, phrase) = wake?.feed(samples), let voiceprint, let v = speaker?.embed(phrase) else { return }
            let score = voiceprint.score(v)
            send(.wake(score: score, isOwner: score >= voiceprint.threshold))
        case .learnWake, .learnAnswer:
            let listener = mode == .learnWake ? wake : answers
            guard let (d, phrase) = listener?.feed(samples), let v = speaker?.embed(phrase) else { return }
            send(.sample(d.name, v))
        case .answer:
            send(.level(max(0, min(1, (20 * log10(max(rms(samples[...]), 0.00001)) + 55) / 35))))
            guard let (d, phrase) = answers?.feed(samples), let voiceprint, let v = speaker?.embed(phrase),
                  voiceprint.answerScore(v) >= Voiceprint.answerBar else { return }
            send(.answer(d.name))
        }
    }

    private func send(_ e: Event) { DispatchQueue.main.async { MainActor.assumeIsolated { self.onEvent(e) } } }
}
