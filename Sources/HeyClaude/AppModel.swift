import AppKit
import AVFoundation
import ServiceManagement
import SwiftUI
import WakeCore

@MainActor final class AppModel: ObservableObject {
    enum Status: Equatable {
        case loading, needsSetup, listening, pausedByYou, micBusy, locked, learning, asking, opening
        case problem(String)

        var text: String {
            switch self {
            case .loading: "Starting…"
            case .needsSetup: "Setup isn’t finished"
            case .listening: "Listening for “Hey Claude”"
            case .pausedByYou: "Paused"
            case .micBusy: "Waiting: another app is using the microphone"
            case .locked: "Off while the screen is locked"
            case .learning: "Learning your voice"
            case .asking: "Waiting for your answer"
            case .opening: "Opening Claude…"
            case .problem(let why): why
            }
        }
        var icon: String {
            switch self {
            case .listening, .learning: "waveform"
            case .asking, .opening: "waveform.circle.fill"
            case .problem, .needsSetup: "exclamationmark.triangle"
            default: "waveform.slash"
            }
        }
    }
    enum Panel: Equatable { case question(heardNothing: Bool), opening(Bool), note(String) }

    static let lessons: [(name: String, say: String, times: Int)] =
        [("WAKE", "Hey Claude", 8), ("LAST", "Last session", 2), ("NEW", "New session", 2)]

    @Published private(set) var status = Status.loading { didSet { if status != oldValue { onStatus() } } }
    @Published private(set) var panel: Panel? { didSet { if panel != oldValue { onPanel() } } }
    @Published private(set) var lastHeard = ""
    @Published private(set) var learned: [String: [[Float]]] = [:]
    @Published private(set) var learnHint = ""
    @Published private(set) var micAllowed = false
    @Published private(set) var keysAllowed = false
    @Published private(set) var hasVoice = false
    @Published private(set) var opensAtLogin = false
    @Published private(set) var loginProblem = ""
    var onStatus: () -> Void = {}, onPanel: () -> Void = {}

    private let ears = Ears(), voice = Voice(folder: AppModel.resources.appendingPathComponent("voice"))
    private var micLevel: Float = 0
    /// What the moving bars follow: the app's voice while it talks, then yours.
    var soundLevel: Float { voice.level ?? (status == .asking ? micLevel : 0) }
    private var loaded = false, failure: String?, paused = false, screenLocked = false, learning = false, busy = false
    private var retryAt = Date.distantPast
    private var timeout: Task<Void, Never>?, timer: Timer?

    private static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Hey Claude", isDirectory: true)
    #if REHEARSAL
    private static let resources = URL(fileURLWithPath: "Resources")
    private static var file: URL { URL(fileURLWithPath: CommandLine.arguments[2]).appendingPathComponent("voiceprint.json") }
    var testEars: Ears { ears }
    #else
    private static let resources = Bundle.main.resourceURL!
    private static var file: URL { folder.appendingPathComponent("voiceprint.json") }
    #endif

    func start() {
        #if REHEARSAL
        voice.volume = 0
        #endif
        ears.onEvent = { [weak self] in self?.handle($0) }
        ears.load(models: Self.resources.appendingPathComponent("models"))
        if let data = try? Data(contentsOf: Self.file), let v = try? JSONDecoder().decode(Voiceprint.self, from: data) {
            ears.use(v); hasVoice = true
        }
        let center = DistributedNotificationCenter.default()
        for (name, locked) in [("com.apple.screenIsLocked", true), ("com.apple.screenIsUnlocked", false)] {
            center.addObserver(forName: .init(name), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.screenLocked = locked; if locked { self?.dismiss() }; self?.refresh() }
            }
        }
        checkLoginItem()
        timer = .scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
        refresh()
    }

    var setupDone: Bool { micAllowed && hasVoice && keysAllowed }

    /// Decides once a second, and after every change, whether the microphone should be on.
    private func refresh() {
        #if REHEARSAL
        let mic = true, keys = true
        #else
        let mic = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized, keys = CGPreflightPostEventAccess()
        #endif
        if mic != micAllowed { micAllowed = mic }
        if keys != keysAllowed { keysAllowed = keys }
        guard !busy else { return }
        let next: Status
        if let failure { next = .problem(failure) }
        else if !loaded { next = .loading }
        else if learning && micAllowed { next = .learning }
        else if !micAllowed || !hasVoice { next = .needsSetup }
        else if screenLocked { next = .locked }
        else if paused { next = .pausedByYou }
        else if MicUsers.otherApp { next = .micBusy }
        else { next = .listening }
        guard next != status else { return }
        if next == .listening {
            guard Date() >= retryAt else { return }
            ears.listen(for: .wake)
        } else if next != .learning { ears.stop() }
        status = next
    }

    private func handle(_ event: Ears.Event) {
        switch event {
        case .loaded: loaded = true; refresh(); if learning { nextLesson() }
        case .failed(let why):
            if loaded {          // the microphone, which may come back
                retryAt = Date().addingTimeInterval(5); status = .problem(why)
            } else { failure = why; refresh() }
        case .stopped:
            guard !busy else { return }
            if learning { nextLesson() } else { retryAt = Date().addingTimeInterval(1); status = .loading }
        case .wake(let score, let isOwner):
            guard status == .listening else { return }
            let percent = Int((max(0, score) * 100).rounded())
            lastHeard = isOwner ? "Last heard: you (\(percent)% match)" : "Ignored another voice (\(percent)% match)"
            if isOwner { ask() }
        case .answer(let name):
            guard status == .asking else { return }
            switch name {
            case "LAST": choose(.last)
            case "NEW": choose(.new)
            default: dismiss()
            }
        case .sample(let name, let v): learn(name, v)
        case .level(let l): micLevel = l
        }
    }

    // MARK: The question

    private func ask() {
        busy = true
        status = .asking
        question(again: false)
    }

    private func question(again: Bool) {
        panel = .question(heardNothing: again)
        ears.listen(for: .ignore)        // so it doesn't hear itself ask
        micLevel = 0
        voice.say(again ? .again : .ask) { [weak self] in
            guard let self, status == .asking else { return }
            timeout = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(220))   // let its own voice fade from the room
                guard let self, !Task.isCancelled, status == .asking else { return }
                ears.listen(for: .answer)
                try? await Task.sleep(for: .seconds(8))
                guard !Task.isCancelled, status == .asking else { return }
                if again { dismiss() } else { question(again: true) }
            }
        }
    }

    func choose(_ choice: Choice) {
        hush()
        busy = true
        status = .opening
        panel = .opening(choice == .last)
        ears.stop()                      // hand the microphone over to Claude
        Task {
            let note: String? = switch await ClaudeLauncher.open(choice) {
            case .started: nil
            case .notInstalled: "The Claude app isn’t installed on this Mac."
            case .couldNotOpen: "Claude didn’t open. Try opening it yourself, then say “Hey Claude” again."
            case .needsKeyAccess: "Your session is open. To start voice for you, this app needs Accessibility access: open Set Up from the menu bar icon. For now, press ⌃⌘I."
            case .voiceDidNotStart: "Your session is open, but voice mode didn’t start. Send or clear any unsent text in the message box, then press ⌃⌘I."
            }
            if let note {
                panel = .note(note)
                try? await Task.sleep(for: .seconds(12))
                if panel != .note(note) { return }
            }
            dismiss()
        }
    }

    func dismiss() {
        guard busy else { return }
        hush()
        panel = nil
        busy = false
        status = .loading                // makes refresh() start listening again from scratch
        refresh()
    }

    private func hush() {
        timeout?.cancel(); timeout = nil
        voice.stop()
    }

    var speaker: String {
        get { voice.speaker }
        set { objectWillChange.send(); voice.speaker = newValue; previewVoice() }
    }
    func previewVoice() { if !busy { voice.say(.ask) } }

    // MARK: Learning the voice

    var lesson: (name: String, say: String, times: Int)? { Self.lessons.first { learned[$0.name, default: []].count < $0.times } }
    var isLearning: Bool { learning }

    func startLearning() {
        learned = [:]; learnHint = ""; learning = true
        refresh()
        nextLesson()
    }

    func stopLearning() {
        guard learning else { return }
        learning = false; learned = [:]; learnHint = ""
        status = .loading
        refresh()
    }

    private func nextLesson() {
        guard loaded, learning, let lesson else { return }
        ears.listen(for: lesson.name == "WAKE" ? .learnWake : .learnAnswer)
    }

    private func learn(_ name: String, _ v: [Float]) {
        guard learning, let lesson else { return }
        guard name == lesson.name else { learnHint = "That sounded like something else. Please say “\(lesson.say)”."; return }
        let soFar = learned[name, default: []]
        // Someone else speaking, or a loud noise, would spoil the voiceprint.
        if soFar.count >= 2, Voiceprint(samples: soFar).score(v) < 0.45 {
            learnHint = "That one didn’t sound like the others. Try again somewhere quieter."
            return
        }
        learned[name] = soFar + [v]
        learnHint = ""
        guard self.lesson == nil else { return nextLesson() }
        let print = Voiceprint(samples: learned["WAKE"]!, answers: learned.filter { $0.key != "WAKE" })
        do {
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try JSONEncoder().encode(print).write(to: Self.file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.file.path)
        } catch {
            learned = [:]; learnHint = "Your voiceprint couldn’t be saved: \(error.localizedDescription)"
            return nextLesson()
        }
        ears.use(print)
        hasVoice = true
        stopLearning()
    }

    // MARK: Buttons

    func togglePause() { paused.toggle(); refresh() }
    var isPaused: Bool { paused }

    func allowMicrophone() {
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { _ in Task { @MainActor in self.refresh() } }
        } else { openSettings("Privacy_Microphone") }
    }

    func allowKeys() {
        if !CGRequestPostEventAccess() { openSettings("Privacy_Accessibility") }
    }

    private func openSettings(_ page: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(page)")!)
    }

    func setOpensAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginProblem = SMAppService.mainApp.status == .requiresApproval ? "Allow it in System Settings > General > Login Items." : ""
        } catch { loginProblem = error.localizedDescription }
        checkLoginItem()
    }
    func checkLoginItem() { opensAtLogin = SMAppService.mainApp.status == .enabled }

    /// Fixed example states, used only to draw the pictures that check the layout.
    func pose(status: Status, panel: Panel? = nil, mic: Bool = false, voice: Bool = false, keys: Bool = false, learned: [String: Int]? = nil) {
        self.status = status; self.panel = panel
        (micAllowed, hasVoice, keysAllowed) = (mic, voice, keys)
        learning = learned != nil
        self.learned = (learned ?? [:]).mapValues { Array(repeating: [], count: $0) }
    }
}
