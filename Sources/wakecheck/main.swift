// Offline checks for the listening code, run on sound files. Never opens the microphone.
import AVFoundation
import WakeCore

func load(_ url: URL) -> [Float] {
    guard let f = try? AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false),
          let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)),
          (try? f.read(into: b)) != nil, let d = b.floatChannelData else { return [] }
    return Array(UnsafeBufferPointer(start: d[0], count: Int(b.frameLength)))
}
var rng = SystemRandomNumberGenerator()
func noise(_ n: Int, _ level: Float) -> [Float] { (0..<n).map { _ in Float.random(in: -level...level, using: &rng) } }
let env = ProcessInfo.processInfo.environment
let gain = Float(env["GAIN"] ?? "") ?? 1, lead = Double(env["LEAD"] ?? "") ?? 2.5
/// A quiet room before and after, faint noise throughout. GAIN below 1 imitates speaking from further away.
func room(_ s: [Float], _ level: Float) -> [Float] {
    let body = zip(s, noise(s.count, level)).map { $0 * gain + $1 }
    return noise(Int(lead * Double(sampleRate)), level) + body + noise(sampleRate, level)
}
func chunks(_ a: [Float]) -> [[Float]] { stride(from: 0, to: a.count, by: 1600).map { Array(a[$0..<min($0 + 1600, a.count)]) } }
func run(_ l: PhraseListener, _ audio: [Float]) -> (Detection, [Float])? {
    l.reset()
    for c in chunks(audio) { if let hit = l.feed(c) { return hit } }
    return nil
}

let args = CommandLine.arguments
guard args.count >= 4 else { print("usage: wakecheck wake|answers|voices <models> <wav folder> [noise level]"); exit(2) }
let models = URL(fileURLWithPath: args[2]), dir = URL(fileURLWithPath: args[3])
let level = args.count > 4 ? Float(args[4]) ?? 0.002 : 0.002
let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
    .filter { $0.pathExtension == "wav" }.sorted { $0.path < $1.path }
func named(_ p: String) -> [URL] { files.filter { $0.lastPathComponent.hasPrefix(p) } }
func stem(_ u: URL) -> String { u.deletingPathExtension().lastPathComponent }

/// Tries other sensitivities without rebuilding: PHRASES="…|…" BOOST=2 THRESHOLD=0.1 ONLY=_175,_205
func wakePhrases() -> [Phrase] {
    guard let list = env["PHRASES"] else { return Phrases.wake }
    return list.split(separator: "|").map { Phrase(String($0), name: "WAKE", boost: Float(env["BOOST"] ?? "") ?? 1.5, threshold: Float(env["THRESHOLD"] ?? "") ?? 0.15) }
}

switch args[1] {
case "wake":
    let s = try PhraseListener(models: models, phrases: wakePhrases())
    let only = env["ONLY"]?.split(separator: ",").map(String.init)
    let wakes = named("wake_").filter { f in only?.contains { stem(f).hasSuffix($0) } ?? true }, negs = named("neg_")
    let missed = wakes.filter { run(s, room(load($0), level)) == nil }.map(stem)
    let wrong = negs.filter { run(s, room(load($0), level)) != nil }.map(stem)
    print("noise \(level): heard \(wakes.count - missed.count)/\(wakes.count) wake phrases, false wakes \(wrong.count)/\(negs.count)")
    print("  missed:", missed.joined(separator: " ")); print("  false:", wrong.joined(separator: " "))
case "talk":
    // Long ordinary speech: how often would it wake by mistake?
    let s = try PhraseListener(models: models, phrases: wakePhrases())
    var seconds = 0.0, hits: [String] = []
    for f in named("talk_") {
        let audio = room(load(f), level)
        seconds += Double(audio.count) / Double(sampleRate); s.reset()
        for (i, c) in chunks(audio).enumerated() where s.feed(c) != nil { hits.append("\(stem(f))@\(i / 10)s") }
    }
    print(String(format: "talk: %d false wakes in %.1f min of speech", hits.count, seconds / 60), hits.joined(separator: " "))
case "own":
    // Could the app's own recorded voice pass as the owner? VOICEPRINT=<file>. Prints scores only.
    let v = try JSONDecoder().decode(Voiceprint.self, from: Data(contentsOf: URL(fileURLWithPath: env["VOICEPRINT"]!))), m = try SpeakerModel(models: models)
    for f in named("own_") { print(stem(f), String(format: "wake %.2f (needs %.2f), answer %.2f (needs %.2f)", v.score(m.embed(load(f))!), v.threshold, v.answerScore(m.embed(load(f))!), Voiceprint.answerBar)) }
case "answers":
    let s = try PhraseListener(models: models, phrases: Phrases.answers)
    var bad: [String] = []
    let all = named("ans_")
    for f in all {
        let want = stem(f).split(separator: "_")[1].uppercased(), got = run(s, room(load(f), level))?.0.name ?? "-"
        if got != want { bad.append("\(stem(f))→\(got)") }
    }
    print("noise \(level): answers right \(all.count - bad.count)/\(all.count)"); print("  wrong:", bad.joined(separator: " "))
case "voices":
    let s = try PhraseListener(models: models, phrases: Phrases.wake), m = try SpeakerModel(models: models)
    var by: [String: [[Float]]] = [:]
    var lengths: [Double] = []
    for f in named("wake_") {
        let p = stem(f).split(separator: "_")
        guard let (_, phrase) = run(s, room(load(f), level)), let e = m.embed(phrase) else { continue }
        lengths.append(Double(phrase.count) / Double(sampleRate)); by[String(p[1]), default: []].append(e)
    }
    lengths.sort()
    print(String(format: "noise %.3f: phrase length %.2f–%.2f s, median %.2f", level, lengths.first!, lengths.last!, lengths[lengths.count / 2]))
    var own: [Float] = [], other: [(Float, String)] = [], refused = 0, let_in = 0
    for (owner, v) in by where v.count >= 6 {
        // Enroll on every other sample, test on the rest and on everybody else.
        let print_ = Voiceprint(samples: v.enumerated().filter { $0.offset % 2 == 0 }.map(\.element))
        for e in v.enumerated().filter({ $0.offset % 2 == 1 }).map(\.element) { let x = print_.score(e); own.append(x); if x < print_.threshold { refused += 1 } }
        for (o, w) in by where o != owner { for e in w { let x = print_.score(e); other.append((x, "\(o)→\(owner)")); if x >= print_.threshold { let_in += 1 } } }
    }
    own.sort(); other.sort { $0.0 < $1.0 }
    print(String(format: "  owner scores: min %.2f median %.2f   others: median %.2f 99%% %.2f max %.2f", own.first!, own[own.count / 2], other[other.count / 2].0, other[other.count * 99 / 100].0, other.last!.0))
    print("  owner refused \(refused)/\(own.count), others let in \(let_in)/\(other.count)")
    // Spoken answers: taught two ways of saying each at two speeds, tested on other wordings and other people.
    let a = try PhraseListener(models: models, phrases: Phrases.answers)
    func heard(_ prefix: String) -> [(String, [Float])] {
        named(prefix).compactMap { f in
            guard let (_, phrase) = run(a, room(load(f), level)), let e = m.embed(phrase) else { return nil }
            return (stem(f).split(separator: "_").map(String.init)[3], e)
        }
    }
    var taught: [String: [String: [[Float]]]] = [:]
    for (who, e) in heard("teach_last_") { taught[who, default: [:]]["LAST", default: []].append(e) }
    for (who, e) in heard("teach_new_") { taught[who, default: [:]]["NEW", default: []].append(e) }
    var mine: [Float] = [], theirs: [Float] = []
    for (who, e) in heard("ans_") {
        for (owner, v) in by where taught[owner] != nil {
            let x = Voiceprint(samples: v, answers: taught[owner]!).answerScore(e)
            if owner == who { mine.append(x) } else { theirs.append(x) }
        }
    }
    mine.sort(); theirs.sort()
    if !mine.isEmpty {
        for bar in [Voiceprint.answerBar, 0.40, 0.50, 0.55] as [Float] {
            print(String(format: "  answers, bar %.2f: owner accepted %d/%d (min %.2f), others %d/%d (max %.2f)", bar, mine.filter { $0 >= bar }.count, mine.count, mine[0], theirs.filter { $0 >= bar }.count, theirs.count, theirs.last!))
        }
    }
    print("  closest pairs:", other.suffix(6).map { String(format: "%@ %.2f", $0.1, $0.0) }.joined(separator: ", "))
default: print("unknown check"); exit(2)
}
