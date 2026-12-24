#if REHEARSAL
// Plays recorded voices through the real app logic. No microphone, no sound, and Claude is never opened.
// Run it with scripts/test.sh
import AVFoundation
import WakeCore

@MainActor enum Rehearsal {
    static var opened: [Choice] = []
    private static let model = AppModel()
    private static var failures = 0

    private static func play(_ name: String) {
        let url = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(name + ".wav")
        guard let f = try? AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false),
              let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)),
              (try? f.read(into: b)) != nil else { print("cannot read \(name)"); failures += 1; return }
        func hush(_ s: Double) -> [Float] { (0..<Int(s * 16000)).map { _ in Float.random(in: -0.002...0.002) } }
        note("playing \(name)")
        model.testEars.play(hush(1.5) + Array(UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength))) + hush(1.2))
    }
    private static func wait(_ s: Double = 10, _ done: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(s)
        while Date() < end { if done() { return true }; try? await Task.sleep(for: .milliseconds(50)) }
        return done()
    }
    private static func check(_ what: String, _ ok: Bool) { 
        print(ok ? "  ok   " : "  FAIL ", what)
        if !ok { print("stopped at the first failure. Recent changes:\n" + trace.suffix(12).joined(separator: "\n")); exit(1) }
    }
    private static var trace: [String] = []
    private static let began = Date()
    private static func note(_ s: String) { trace.append(String(format: "    %6.2fs ", Date().timeIntervalSince(began)) + s) }
    private static func wakeUp(_ name: String) async {
        play(name)
        check("\(name): asks the question", await wait { model.status == .asking })
        try? await Task.sleep(for: .seconds(3.4))     // the spoken question
    }

    static func run() async {
        setvbuf(stdout, nil, _IONBF, 0)
        model.onStatus = { note("status: \(model.status)") }
        model.onPanel = { note("panel: \(model.panel.map { "\($0)" } ?? "closed")") }
        model.start()
        check("models load, and it asks for setup first", await wait { model.status == .needsSetup })
        model.startLearning()
        for r in [130, 150, 165, 175] { play("wake_Rishi_\(r)"); try? await Task.sleep(for: .seconds(0.7)) }
        let before = model.learned["WAKE"]?.count ?? 0
        play("wake_Kathy_175"); try? await Task.sleep(for: .seconds(0.8))
        check("someone else speaking while teaching is refused (\(before) kept)", model.learned["WAKE"]?.count == before && before > 0)
        for r in [190, 205, 220, 130, 175, 190, 205] where model.lesson?.name == "WAKE" { play("wake_Rishi_\(r)"); try? await Task.sleep(for: .seconds(0.7)) }
        check("moves on to “last session”", model.lesson?.name == "LAST")
        for n in ["last_155", "last_195", "new_155", "new_195"] { play("teach_\(n)_Rishi"); try? await Task.sleep(for: .seconds(0.7)) }
        check("voice learned, now listening", await wait { model.status == .listening && model.hasVoice })

        for other in ["Daniel", "Samantha", "Tara", "Aman"] {
            play("wake_\(other)_175"); try? await Task.sleep(for: .seconds(0.9))
            check("\(other) is ignored: \(model.lastHeard)", model.status == .listening)
        }
        play("neg_2_Rishi"); try? await Task.sleep(for: .seconds(0.9))
        check("owner’s ordinary speech is ignored", model.status == .listening)

        await wakeUp("wake_Rishi_175")
        for v in Voice.speakers { play("own_\(v.id)_ask") }
        try? await Task.sleep(for: .seconds(1.5))
        check("hearing its own voice is not taken as an answer", model.status == .asking && opened.isEmpty)
        play("ans_new_4_Rishi")
        check("“new session” opens a new one", await wait { opened == [.new] && model.status == .listening })
        await wakeUp("wake_Rishi_205"); play("ans_last_0_Rishi")
        check("“last session” continues the last one", await wait { opened == [.new, .last] && model.status == .listening })
        await wakeUp("wake_Rishi_190"); play("ans_cancel_8_Rishi")
        check("“never mind” closes the question", await wait { opened.count == 2 && model.status == .listening })
        await wakeUp("wake_Rishi_175")
        check("no answer: asks once more", await wait(12) { model.panel == .question(heardNothing: true) })
        check("still no answer: goes back to listening", await wait(16) { model.status == .listening } && opened.count == 2)
        model.togglePause(); check("pause works", model.status == .pausedByYou)
        model.togglePause(); check("resume works", model.status == .listening)
        print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
        exit(failures == 0 ? 0 : 1)
    }
}
#endif
