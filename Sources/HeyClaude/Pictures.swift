import AppKit
import ScreenCaptureKit
import SwiftUI

/// `HeyClaude --pictures <folder>` checks the layout: it shows each screen over a test backdrop for a moment and
/// photographs only this app's own windows. The microphone stays off. Add `scenic` for the README's backdrop.
@MainActor enum Pictures {
    private struct Scenery: View {
        var body: some View {
            ZStack {
                LinearGradient(colors: [Color(red: 0.16, green: 0.14, blue: 0.42), Color(red: 0.55, green: 0.2, blue: 0.5), Color(red: 0.96, green: 0.5, blue: 0.32)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Circle().fill(LinearGradient(colors: [.yellow, .orange], startPoint: .top, endPoint: .bottom)).frame(width: 210).offset(x: 150, y: -20)
                Circle().fill(LinearGradient(colors: [.cyan, .blue], startPoint: .top, endPoint: .bottom)).frame(width: 270).offset(x: -170, y: 70)
                Circle().fill(LinearGradient(colors: [.pink, .purple], startPoint: .top, endPoint: .bottom)).frame(width: 130).offset(x: -60, y: -150)
            }.clipped()
        }
    }
    private struct Backdrop: View {
        var body: some View {
            HStack(spacing: 0) {
                ZStack(alignment: .topLeading) {
                    Color.white
                    Text(String(repeating: "Quarterly notes and a long paragraph of ordinary document text. ", count: 60)).foregroundStyle(.black).padding(12)
                }
                LinearGradient(colors: [.orange, .pink, .indigo, .teal], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
    }

    static func take(into folder: URL, scenic: Bool) async {
        let area = NSScreen.main!.visibleFrame, frame = NSRect(x: area.midX - 310, y: area.midY - 330, width: 620, height: 660)
        let back = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        back.level = .floating
        back.contentView = scenic ? NSHostingView(rootView: Scenery()) : NSHostingView(rootView: Backdrop())
        back.orderFrontRegardless()

        func shoot(_ name: String, _ w: NSWindow) async {
            w.level = .floating
            w.contentView?.layoutSubtreeIfNeeded()
            let size = w.contentView!.fittingSize
            w.setFrame(NSRect(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2, width: size.width, height: size.height), display: true)
            w.orderFrontRegardless()
            try? await Task.sleep(for: .milliseconds(700))
            do {
                let mine = try await SCShareableContent.currentProcess
                guard let display = mine.displays.first(where: { $0.frame.contains(CGPoint(x: 10, y: 10)) }) ?? mine.displays.first else { return print("no display") }
                let config = SCStreamConfiguration(), top = NSScreen.screens[0].frame.maxY
                config.sourceRect = CGRect(x: frame.minX, y: top - frame.maxY, width: frame.width, height: frame.height)
                config.width = Int(frame.width) * 2; config.height = Int(frame.height) * 2
                config.showsCursor = false
                let image = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: display, including: mine.windows), configuration: config)
                try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name + ".png"))
                print("took", name)
            } catch { print(name, "failed:", error.localizedDescription) }
            w.orderOut(nil)
        }

        let m = AppModel()
        m.pose(status: .asking, panel: .question(heardNothing: false)); await shoot("panel-question", Windows.panel(m))
        m.pose(status: .opening, panel: .opening(true)); await shoot("panel-opening", Windows.panel(m))
        m.pose(status: .opening, panel: .note("Your session is open, but voice mode didn’t start. Send or clear any unsent text in the message box, then press ⌃⌘I.")); await shoot("panel-note", Windows.panel(m))
        m.pose(status: .learning, mic: true, learned: ["WAKE": 3]); await shoot("setup-learning", Windows.setup(m))
        m.pose(status: .listening, mic: true, voice: true, keys: true); await shoot("setup-done", Windows.setup(m))
    }
}
