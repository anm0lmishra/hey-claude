import AVFoundation

/// The app's spoken lines, recorded once with a natural speech model and played back instantly.
@MainActor final class Voice: NSObject, AVAudioPlayerDelegate {
    enum Line: String { case ask, again }
    struct Speaker: Identifiable, Hashable { let id, name: String }
    static let speakers = [
        Speaker(id: "heart", name: "Heart"), Speaker(id: "bella", name: "Bella"),
        Speaker(id: "emma", name: "Emma (British)"), Speaker(id: "michael", name: "Michael"),
    ]

    var speaker: String {
        didSet { UserDefaults.standard.set(speaker, forKey: "speaker"); prepare() }
    }
    private let folder: URL
    private var players: [Line: AVAudioPlayer] = [:]
    private var playing: AVAudioPlayer?, whenDone: (() -> Void)?
    var volume: Float = 1

    init(folder: URL) {
        self.folder = folder
        let saved = UserDefaults.standard.string(forKey: "speaker") ?? ""
        speaker = Self.speakers.contains { $0.id == saved } ? saved : Self.speakers[0].id
        super.init()
        prepare()
    }

    /// Loads the lines ahead of time so the reply starts the moment "Hey Claude" is recognised.
    private func prepare() {
        for line in [Line.ask, .again] {
            let player = try? AVAudioPlayer(contentsOf: folder.appendingPathComponent("\(speaker)-\(line.rawValue).m4a"))
            player?.delegate = self
            player?.isMeteringEnabled = true
            player?.prepareToPlay()
            players[line] = player
        }
    }

    func say(_ line: Line, then done: @escaping () -> Void = {}) {
        stop()
        guard let player = players[line] else { return done() }
        whenDone = done
        playing = player
        player.volume = volume
        player.currentTime = 0
        if !player.play() { finish() }
    }

    func stop() {
        whenDone = nil
        playing?.stop()
        playing = nil
    }

    /// How loud the voice is right now, 0 to 1.
    var level: Float? {
        guard let playing, playing.isPlaying else { return nil }
        playing.updateMeters()
        return max(0, min(1, (playing.averagePower(forChannel: 0) + 42) / 34))
    }

    private func finish() {
        let next = whenDone
        whenDone = nil; playing = nil
        next?()
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully ok: Bool) {
        let id = ObjectIdentifier(player)
        Task { @MainActor in if let playing, ObjectIdentifier(playing) == id { finish() } }
    }
}
