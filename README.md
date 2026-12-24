<div align="center">

# Hey Claude

**Say “Hey Claude” to your Mac and start talking. It only answers to your voice.**

[![Build](https://github.com/anm0lmishra/hey-claude/actions/workflows/build.yml/badge.svg)](https://github.com/anm0lmishra/hey-claude/actions/workflows/build.yml)
![macOS 26+](https://img.shields.io/badge/macOS-26%2B-29246b)
![Apple silicon](https://img.shields.io/badge/Apple-silicon-8c3380)
![Swift](https://img.shields.io/badge/Swift-SwiftUI-f58052)
[![MIT](https://img.shields.io/badge/license-MIT-1f9d63)](LICENSE)

<img src="docs/demo.svg" width="820" alt="You say Hey Claude, it checks your voice, asks whether to continue or start new, then opens Claude in voice mode">

</div>

A menu bar app that listens for “Hey Claude”, checks that it's you, asks **“Continue your last session, or start a new one?”**, then opens that session in the Claude app and turns on voice mode. The listening and voice matching run on your Mac.

> Unofficial. Not made or endorsed by Anthropic.

## Set up

You need an Apple silicon Mac on macOS 26 or later, the [Claude desktop app](https://claude.ai/download), and Apple's free Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/anm0lmishra/hey-claude.git && cd hey-claude && scripts/setup.sh --install
```

This downloads the speech engine and models (57 MB, checked against fixed checksums), builds the app, puts it in `~/Applications` and opens it. Then, once, in its window:

| | Step | What to do |
|---|---|---|
| 1 | **Microphone** | Click **Allow…** |
| 2 | **Your voice** | Click **Start**, say “Hey Claude” 8 times, then “last session” and “new session” twice each |
| 3 | **Start voice mode for you** | Click **Allow…** and switch on Hey Claude in Accessibility |
| 4 | **Open when I log in** | Switch it on if you like |

<p align="center"><img src="docs/learning.png" width="400" alt="The setup window learning a voice"> <img src="docs/setup.png" width="400" alt="The setup window when everything is ready"></p>

### Set it up with Claude Code

Open Claude Code in the cloned folder and paste:

```text
Read README.md, run scripts/setup.sh --install, fix anything that fails, then tell me the steps left for me.
```

What that costs in tokens, measured on Medium effort:

| Model | New tokens | Total, with cached context re-read |
|---|---|---|
| Opus 5.5 | about 16,000 | about 72,000 |
| Opus 5.6 | about 17,000 to 20,000 | about 133,000 to 163,000 |

One run with Opus 5.5 and two with Opus 5.6, building without `--install`, with no plugins and no errors to fix. Yours will vary with the steps it takes, your plugins and anything that fails.

## Use it

- Say **“Hey Claude”**, then “last session”, “continue”, “new session”, “start a new one” or “never mind”. The buttons work too.
- “Last session” is the most recently active one in Claude's Code tab.
- Pick one of four voices under **Set Up > How it sounds**.
- It lets go of the microphone while the screen is locked, while another app is using it, and while you talk to Claude.
- Voice mode didn't start? Send or clear any unsent text in Claude's message box and press ⌃⌘I.

## How it works

<img src="docs/high-level.svg" alt="High-level diagram: microphone, phrase spotter, voice check, question, answer spotter, launcher, Claude app">

### In detail

```mermaid
sequenceDiagram
    autonumber
    actor You
    participant Ears as Ears<br/>(mic, 16 kHz)
    participant PL as PhraseListener<br/>(2 spotters)
    participant SM as SpeakerModel<br/>+ Voiceprint
    participant App as AppModel<br/>(states)
    participant CL as ClaudeLauncher
    You->>Ears: “Hey Claude”
    Ears->>PL: 20 ms frames
    Note over PL: Wakes when speech starts,<br/>idles after 0.9 s of quiet
    PL->>SM: just the audio of the phrase
    SM->>App: match score
    alt below your bar (0.55 to 0.68)
        App-->>You: nothing happens
    else it's you
        App->>You: glass panel + spoken question
        You->>Ears: “Last session” (8 s, asks twice)
        Ears->>App: answer, if the voice matches (0.45)
        App->>Ears: release the microphone
        App->>CL: open(.last)
        CL->>CL: claude://code/continue?session=last
        CL->>CL: ⌃⌘I, only if Claude is in front
        CL->>CL: is Claude using the mic yet?
        CL-->>App: started, or what went wrong
    end
```

```mermaid
stateDiagram-v2
    direction LR
    [*] --> Setup
    Setup --> Listening: mic + voice learned
    Listening --> Asking: your “Hey Claude”
    Asking --> Opening: “last” / “new”
    Asking --> Listening: “never mind” or no answer
    Opening --> Waiting: Claude has the mic
    Waiting --> Listening: mic is free again
    Listening --> Waiting: another app uses the mic
    Listening --> Locked: screen locks
    Locked --> Listening: unlocked
```

- **Voiceprint.** Each “Hey Claude” becomes a list of numbers. Your 8 samples are averaged, and the bar is set from how much they vary, so it adapts to you.
- **Two spotters.** One follows the whole sentence, the other restarts after each short pause, so “…anyway. Hey Claude” is caught too.
- **Light when idle.** The models don't run in a quiet room: about 0% CPU and 230 MB of memory on the Mac it was built on.

### The glass, and how it pops up

<img src="docs/glass.svg" alt="How the glass panel is layered and how it pops up">

<p align="center"><img src="docs/panel.png" width="560" alt="The real panel over a colourful background"></p>

The whole effect is one modifier in [`Views.swift`](Sources/HeyClaude/Views.swift):

```swift
background(.black.opacity(0.15), in: shape)                       // keeps white text readable on white pages
    .glassEffect(.clear.tint(.black.opacity(0.3)), in: shape)     // Liquid Glass bends and blurs what's behind
```

It sits in a borderless, transparent `NSPanel` that floats above every app without taking the keyboard. [`main.swift`](Sources/HeyClaude/main.swift) slides it in from under the menu bar.

## Tech stack

| Part | Built with |
|---|---|
| App and glass | Swift, SwiftUI, AppKit, Liquid Glass |
| Microphone | AVAudioEngine; Core Audio to see which apps are using the mic |
| Phrase spotting | [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) 2.0.4, Zipformer (GigaSpeech, 3.3M) |
| Voice check | [3D-Speaker](https://github.com/modelscope/3D-Speaker) CAM++ (VoxCeleb) |
| Spoken lines | Recorded once with [Kokoro](https://github.com/hexgrad/kokoro) v1.0, played instantly |
| Opening Claude | `claude://` links and the ⌃⌘I shortcut |

<details><summary><b>Where things are</b></summary>

| Path | What it does |
|---|---|
| `Sources/WakeCore` | Phrases, spotting, voiceprint. No UI |
| `Sources/HeyClaude/AppModel.swift` | The states and the conversation |
| `Sources/HeyClaude/Ears.swift`, `Voice.swift` | Microphone in, spoken lines out |
| `Sources/HeyClaude/Views.swift`, `main.swift` | Glass panel, setup window, menu bar |
| `Sources/HeyClaude/ClaudeLauncher.swift` | Everything that touches the Claude app |
| `Sources/wakecheck` | Checks the listening on sound files |
| `scripts/setup.sh`, `build.sh` | Fetch and build |
| `scripts/test.sh` | The full conversation on Mac voices: no mic, no sound, Claude never opens |
| `scripts/voices.sh` | Records the spoken lines again, for example with your own wording |

</details>

## What isn't in this repo, and how to get it

| Missing | How you get it |
|---|---|
| Speech engine and models | `scripts/setup.sh` downloads them from the official sherpa-onnx releases |
| Your voiceprint | Made when you teach it your voice. Stays in `~/Library/Application Support/Hey Claude/` |
| A signing certificate | Optional, see below |
| A ready-made app | Build it yourself: a signed app contains the signer's name |

**Your own certificate (optional, free).** Without one the app works, but macOS asks for the microphone and Accessibility again after each rebuild. To avoid that:

1. In Xcode, open **Settings > Accounts** and add your Apple Account. A free one works.
2. Click **Manage Certificates… > + > Apple Development**.
3. Run `scripts/setup.sh --install` again. It finds the certificate by itself.

If you have several, choose one from `security find-identity -v -p codesigning` with `SIGN_ID=<its long code> scripts/setup.sh --install`. Never commit certificates or `build/`; `.gitignore` already leaves them out.

## Privacy and limits

- Sound is held in memory for a few seconds, then dropped. This app never saves or sends it. Once voice mode starts, you're talking to Claude as usual.
- The voice match is a convenience, not a lock. A good recording of you, or a very similar voice, could get through.
- It understands English phrases only.
- It relies on Claude's session links and ⌃⌘I. If an update changes them, edit `ClaudeLauncher.swift`. The tests stop just before this step.

**Remove it:** switch off “Open when I log in”, quit it from the menu bar, then delete the app and its Application Support folder.

## License

[MIT](LICENSE). Uses sherpa-onnx, 3D-Speaker and Kokoro ([Apache-2.0](LICENSES/Apache-2.0.txt)) and ONNX Runtime (MIT). `Sources/CSherpa/include/sherpa_min.h` is a subset of sherpa-onnx's interface, under Apache-2.0.
