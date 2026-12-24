import SwiftUI

/// Clear glass: what's behind shows through, with just enough shade to keep white text readable.
extension View {
    func clearGlass(_ shape: some Shape, shade: Double = 0.15) -> some View {
        background(.black.opacity(shade), in: shape).glassEffect(.clear.tint(.black.opacity(0.3)), in: shape)
    }
}

/// A light, frosted pill that brightens under the pointer and dips when pressed.
struct FrostButton: ButtonStyle {
    @State private var over = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration c: Configuration) -> some View {
        c.label
            .background(.white.opacity(c.isPressed ? 0.42 : over ? 0.32 : 0.2), in: .capsule)
            .overlay(Capsule().strokeBorder(.white.opacity(0.28), lineWidth: 0.75))
            .contentShape(.capsule)
            .scaleEffect(c.isPressed ? 0.97 : 1)
            .opacity(enabled ? 1 : 0.45)
            .animation(.easeOut(duration: 0.12), value: over).animation(.easeOut(duration: 0.12), value: c.isPressed)
            .onHover { over = $0 }
    }
}

/// Five bars that move with the voice you hear, then with yours.
struct VoiceBars: View {
    let model: AppModel
    var working = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: still)) { t in
            let time = t.date.timeIntervalSinceReferenceDate, level = Double(model.soundLevel)
            HStack(spacing: 4) {
                ForEach(0..<5, id: \.self) { i in
                    let wave = (sin(time * (working ? 5 : 7) + Double(i) * 0.9) + 1) / 2
                    let reach = [0.55, 0.85, 1, 0.8, 0.5][i]
                    Capsule().fill(.white)
                        .frame(width: 4, height: 6 + 24 * reach * (working ? wave * 0.6 : 0.12 * wave + level * (0.45 + 0.55 * wave)))
                }
            }
        }
        .frame(width: 40, height: 34)
        .accessibilityHidden(true)
    }
}

struct PanelView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Group {
            switch model.panel {
            case .question(let again): question(again)
            case .opening(let last):
                HStack(spacing: 14) {
                    VoiceBars(model: model, working: true)
                    Text(last ? "Opening your last session" : "Starting a new session").font(.title3.weight(.medium))
                }
                .padding(.leading, 20).padding(.trailing, 26).padding(.vertical, 14)
                .clearGlass(.capsule)
            case .note(let text):
                HStack(alignment: .top, spacing: 14) {
                    Text(text).fixedSize(horizontal: false, vertical: true).frame(width: 330, alignment: .leading)
                    close
                }
                .padding(20)
                .clearGlass(.rect(cornerRadius: 26), shade: 0.2)
            case nil: EmptyView()
            }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
        .environment(\.colorScheme, .dark)
        .padding(24)     // room for the glass's own soft edge
        .fixedSize()
    }

    private func question(_ again: Bool) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                VoiceBars(model: model)
                VStack(alignment: .leading, spacing: 2) {
                    Text(again ? "Last session, or a new one?" : "Continue, or start new?").font(.title3.weight(.semibold))
                    Text("Just say it").font(.callout).opacity(0.9)
                }
                Spacer(minLength: 20)
                close
            }
            HStack(spacing: 10) {
                choice("Last Session", "arrow.uturn.backward") { model.choose(.last) }
                choice("New Session", "plus") { model.choose(.new) }
            }
        }
        .padding(18)
        .frame(width: 372)
        .clearGlass(.rect(cornerRadius: 30))
    }

    private var close: some View {
        Button { model.dismiss() } label: {
            Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).frame(width: 26, height: 26).contentShape(.circle)
        }
        .buttonStyle(.plain).opacity(0.75).accessibilityLabel("Close")
    }

    private func choice(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).fontWeight(.medium).frame(maxWidth: .infinity).padding(.vertical, 11)
        }
        .buttonStyle(FrostButton())
    }
}

struct SetupView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(model.setupDone ? "Hey Claude is ready" : "Set up Hey Claude").font(.title2.weight(.semibold))
            Text(model.setupDone ? "Just say “Hey Claude”." : "Do this once. Voice matching stays on this Mac.")
                .opacity(0.8).padding(.top, 3).padding(.bottom, 14)

            row("mic.fill", "Microphone", done: model.micAllowed) {
                if !model.micAllowed { button("Allow…") { model.allowMicrophone() } }
            }
            row("person.wave.2.fill", "Your voice", done: model.hasVoice && !model.isLearning) {
                if !model.isLearning { button(model.hasVoice ? "Teach Again" : "Start") { model.startLearning() }.disabled(!model.micAllowed) }
            }
            if model.isLearning { lesson }
            row("command", "Start voice mode for you", model.keysAllowed ? nil : "Switch on Hey Claude in Accessibility. Already on? Switch it off and on again.", done: model.keysAllowed) {
                if !model.keysAllowed { button("Allow…") { model.allowKeys() } }
            }
            row("speaker.wave.2.fill", "How it sounds") {
                Picker("Voice", selection: Binding(get: { model.speaker }, set: { model.speaker = $0 })) {
                    ForEach(Voice.speakers) { Text($0.name).tag($0.id) }
                }.labelsHidden().fixedSize()
                Button { model.previewVoice() } label: { Image(systemName: "play.fill").frame(width: 28, height: 28) }
                    .buttonStyle(FrostButton()).accessibilityLabel("Play this voice")
            }
            row("power", "Open when I log in", model.loginProblem.isEmpty ? nil : model.loginProblem) {
                Toggle("Open when I log in", isOn: Binding(get: { model.opensAtLogin }, set: { model.setOpensAtLogin($0) })).labelsHidden().toggleStyle(.switch)
            }
            Text(model.lastHeard.isEmpty ? model.status.text : "\(model.status.text) · \(model.lastHeard)")
                .font(.callout).opacity(0.75).padding(.top, 12)
        }
        .padding(.horizontal, 26).padding(.top, 40).padding(.bottom, 22)
        .frame(width: 460, alignment: .leading)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
    }

    @ViewBuilder private var lesson: some View {
        if let l = model.lesson {
            let count = model.learned[l.name, default: []].count
            VStack(spacing: 10) {
                Text("Say “\(l.say)”").font(.title2.weight(.semibold))
                HStack(spacing: 7) {
                    ForEach(0..<l.times, id: \.self) { i in
                        Circle().fill(.white.opacity(i < count ? 1 : 0.25)).frame(width: 9, height: 9)
                    }
                }.accessibilityElement().accessibilityLabel("\(count) of \(l.times) heard")
                Text(model.learnHint.isEmpty ? "Pause a second between each one." : model.learnHint)
                    .font(.callout).opacity(0.8).multilineTextAlignment(.center)
                button("Cancel") { model.stopLearning() }
            }
            .frame(maxWidth: .infinity).padding(16)
            .background(.white.opacity(0.08), in: .rect(cornerRadius: 18)).padding(.vertical, 6)
        }
    }

    private func button(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).fontWeight(.medium).padding(.horizontal, 14).padding(.vertical, 6) }
            .buttonStyle(FrostButton())
    }

    private func row(_ icon: String, _ title: String, _ detail: String? = nil, done: Bool = false, @ViewBuilder trailing: () -> some View) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 15, weight: .medium)).frame(width: 24).opacity(0.9)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.medium)
                if let detail { Text(detail).font(.callout).opacity(0.8).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 12)
            trailing()
            if done { Image(systemName: "checkmark").fontWeight(.bold).accessibilityLabel("Done") }
        }.frame(minHeight: 32).padding(.vertical, 6)
    }
}
