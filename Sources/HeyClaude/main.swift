import AppKit
import SwiftUI

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let model = AppModel()
    private var item: NSStatusItem!
    private var panel: NSPanel!, setup: NSWindow?

    func applicationDidFinishLaunching(_ n: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu

        panel = Windows.panel(model)

        model.onStatus = { [weak self] in self?.showStatus() }
        model.onPanel = { [weak self] in DispatchQueue.main.async { self?.placePanel() } }
        showStatus()
        model.start()
        if !model.setupDone { openSetup() }
    }

    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows: Bool) -> Bool { openSetup(); return false }

    private func showStatus() {
        item.button?.image = NSImage(systemSymbolName: model.status.icon, accessibilityDescription: "Hey Claude: \(model.status.text)")
    }

    /// Drops in just under the menu bar, and fades away when done.
    private func placePanel() {
        guard model.panel != nil, let screen = NSScreen.main else {
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.18; panel.animator().alphaValue = 0 }) { [weak self] in
                MainActor.assumeIsolated { if self?.model.panel == nil { self?.panel.orderOut(nil) } }
            }
            return
        }
        let size = panel.contentView!.fittingSize, area = screen.visibleFrame
        let place = NSRect(x: area.midX - size.width / 2, y: area.maxY - size.height + 8, width: size.width, height: size.height)
        if !panel.isVisible {
            panel.alphaValue = 0
            panel.setFrame(place.offsetBy(dx: 0, dy: 18), display: true)
            panel.orderFrontRegardless()
        }
        NSAnimationContext.runAnimationGroup {
            $0.duration = 0.28
            $0.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
            panel.animator().alphaValue = 1
            panel.animator().setFrame(place, display: true)
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(withTitle: model.status.text, action: nil, keyEquivalent: "")
        if !model.lastHeard.isEmpty { menu.addItem(withTitle: model.lastHeard, action: nil, keyEquivalent: "") }
        menu.addItem(.separator())
        add(menu, model.isPaused ? "Resume Listening" : "Pause Listening", #selector(pause))
        add(menu, "Set Up…", #selector(openSetup))
        menu.addItem(.separator())
        add(menu, "Quit Hey Claude", #selector(quit))
    }

    private func add(_ menu: NSMenu, _ title: String, _ action: Selector) {
        menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
    }

    @objc private func pause() { model.togglePause() }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc func openSetup() {
        if setup == nil {
            let w = Windows.setup(model)
            w.center()
            setup = w
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.model.stopLearning() }
            }
        }
        model.checkLoginItem()
        NSApp.activate()
        setup?.makeKeyAndOrderFront(nil)
    }
}

@MainActor enum Windows {
    static func panel(_ model: AppModel) -> NSPanel {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = NSHostingView(rootView: PanelView(model: model))
        return p
    }

    static func setup(_ model: AppModel) -> NSWindow {
        let host = NSHostingController(rootView: SetupView(model: model).clearGlass(.rect(cornerRadius: 22), shade: 0.2))
        host.safeAreaRegions = []        // the title bar floats over the glass, so it must not affect the size
        host.sizingOptions = .preferredContentSize
        let w = NSWindow(contentViewController: host)
        w.title = "Hey Claude"
        w.styleMask = [.titled, .closable, .fullSizeContentView]
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.isOpaque = false
        w.backgroundColor = .clear
        w.appearance = NSAppearance(named: .darkAqua)
        w.standardWindowButton(.miniaturizeButton)?.isHidden = true
        w.standardWindowButton(.zoomButton)?.isHidden = true
        w.isMovableByWindowBackground = true
        w.isReleasedWhenClosed = false
        return w
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    #if REHEARSAL
    app.setActivationPolicy(.prohibited)
    Task { await Rehearsal.run() }
    app.run()
    #endif
    if let i = CommandLine.arguments.firstIndex(of: "--pictures"), CommandLine.arguments.count > i + 1 {
        app.setActivationPolicy(.accessory)
        Task { await Pictures.take(into: URL(fileURLWithPath: CommandLine.arguments[i + 1]), scenic: CommandLine.arguments.contains("scenic")); exit(0) }
        app.run()
    }
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
