import AppKit
import Carbon.HIToolbox
import CoreAudio

enum Choice { case last, new }

/// Who is using the microphone right now, according to macOS.
enum MicUsers {
    private static func value<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ start: T) -> T? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<T>.size), result = start
        let status = withUnsafeMutablePointer(to: &result) { AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0) }
        return status == noErr ? result : nil
    }

    static func current() -> [String] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var list = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &list) == noErr else { return [] }
        return list.compactMap { object in
            guard value(object, kAudioProcessPropertyIsRunningInput, UInt32(0)) == 1,
                  value(object, kAudioProcessPropertyPID, pid_t(0)) != getpid() else { return nil }
            return value(object, kAudioProcessPropertyBundleID, "" as CFString).map { $0 as String }
        }
    }

    static var claude: Bool { current().contains { $0.hasPrefix(ClaudeLauncher.bundleID) } }

    /// Calls and recordings in other apps. macOS's own background listeners don't count.
    static var otherApp: Bool {
        #if REHEARSAL
        return false     // the test must not depend on what else is running
        #else
        let appleApps = ["com.apple.FaceTime", "com.apple.avconferenced", "com.apple.VoiceMemos", "com.apple.QuickTimePlayerX", "com.apple.PhotoBooth"]
        return current().contains { !$0.isEmpty && (!$0.hasPrefix("com.apple.") || appleApps.contains($0)) }
        #endif
    }
}

/// Opens the chosen session in the Claude app, then presses its "Use voice mode" shortcut (⌃⌘I).
/// That one shortcut is the only thing this app ever does inside Claude, and only after the owner's voice asked for it.
enum ClaudeLauncher {
    static let bundleID = "com.anthropic.claudefordesktop"
    enum Outcome { case started, notInstalled, couldNotOpen, needsKeyAccess, voiceDidNotStart }

    @MainActor static func open(_ choice: Choice) async -> Outcome {
        #if REHEARSAL
        Rehearsal.opened.append(choice)
        return .started
        #endif
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return .notInstalled }
        let link = URL(string: choice == .last ? "claude://code/continue?session=last" : "claude://code/new")!
        let wasClosed = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        do { _ = try await NSWorkspace.shared.open([link], withApplicationAt: app, configuration: config) } catch { return .couldNotOpen }
        guard await wait(upTo: wasClosed ? 30 : 10, until: { inFront }) else { return .couldNotOpen }
        // Give the session time to appear before asking for voice.
        try? await Task.sleep(for: .seconds(wasClosed ? 5 : 1.5))
        guard CGPreflightPostEventAccess() else { return .needsKeyAccess }
        for _ in 0..<2 {
            guard inFront else { return .voiceDidNotStart }
            pressVoiceShortcut()
            if await wait(upTo: 7, until: { MicUsers.claude }) { return .started }
        }
        return .voiceDidNotStart
    }

    @MainActor private static var inFront: Bool { NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleID }

    @MainActor private static func wait(upTo seconds: Double, until done: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if done() { return true }
            try? await Task.sleep(for: .milliseconds(200))
        }
        return done()
    }

    private static func pressVoiceShortcut() {
        let source = CGEventSource(stateID: .hidSystemState), key = keyCode(for: "i")
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down)
            e?.flags = [.maskCommand, .maskControl]
            e?.post(tap: .cghidEventTap)
        }
    }

    /// Finds the key that types this letter on the current keyboard layout.
    private static func keyCode(for letter: String) -> CGKeyCode {
        let fallback = CGKeyCode(kVK_ANSI_I)
        guard let layout = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(layout, kTISPropertyUnicodeKeyLayoutData) else { return fallback }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        return data.withUnsafeBytes { bytes in
            guard let table = bytes.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return fallback }
            for code in UInt16(0)..<128 {
                var dead: UInt32 = 0, length = 0, chars = [UniChar](repeating: 0, count: 4)
                UCKeyTranslate(table, code, UInt16(kUCKeyActionDown), 0, UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &length, &chars)
                if length > 0, String(utf16CodeUnits: chars, count: length) == letter { return code }
            }
            return fallback
        }
    }
}
