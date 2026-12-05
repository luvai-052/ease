import AppKit
import SwiftUI

@main
@MainActor
enum EaseMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var settingsWindow: NSWindow?
    private var lastSymbol = ""

    private let stats = StatsStore()
    private lazy var scheduler = BreakScheduler(stats: stats)
    private lazy var overlay = BreakOverlay(scheduler: scheduler)
    private lazy var headsUp = HeadsUpPanel(scheduler: scheduler)

    func applicationDidFinishLaunching(_ notification: Notification) {
        Prefs.register()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePopover)
        statusItem.button?.imagePosition = .imageLeading

        popover.behavior = .transient
        popover.animates = true
        let host = NSHostingController(rootView: MenuPopover(
            scheduler: scheduler, stats: stats, openSettings: { [weak self] in self?.openSettings() }))
        // We size the popover ourselves (see fitPopover) so it never overflows its own frame.
        host.sizingOptions = []
        popover.contentViewController = host

        scheduler.onPhaseChange = { [weak self] old, new in self?.phaseChanged(from: old, to: new) }
        scheduler.onTick = { [weak self] in self?.updateStatusItem() }
        scheduler.start()
        if let demo = ProcessInfo.processInfo.environment["EASE_DEMO"] {
            // EASE_DEMO=short|long starts a break a second after launch (handy for checking the design).
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                guard let self else { return }
                if demo == "menu" {
                    // EASE_DEMO=menu opens the menu popover (and snapshots it with EASE_SNAPSHOT).
                    self.togglePopover()
                    Snapshot.windowNumberProvider = { [weak self] in self?.popover.contentViewController?.view.window?.windowNumber }
                    Snapshot.schedule(label: "menu", at: [1.0])
                    return
                }
                if demo == "about" {
                    let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 470),
                                     styleMask: [.titled, .closable], backing: .buffered, defer: false)
                    w.contentView = NSHostingView(rootView: AboutTab())
                    w.title = "About Ease"; w.center(); w.makeKeyAndOrderFront(nil)
                    NSApp.activate(ignoringOtherApps: true)
                    Snapshot.windowNumberProvider = { w.windowNumber }
                    Snapshot.schedule(label: "about", at: [1.0])
                    return
                }
                self.scheduler.startBreak(demo == "long" ? .long : .short)
                if let err = SceneRenderer.compileError { FileHandle.standardError.write(Data("shader: \(err)\n".utf8)) }
            }
        }
        AppActions.previewBreak = { [weak self] kind in self?.settingsWindow?.orderOut(nil); self?.scheduler.startBreak(kind) }
        updateStatusItem()

        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [stats] _ in
            MainActor.assumeIsolated { stats.save() }
        }
    }

    private func phaseChanged(from old: Phase, to new: Phase) {
        if new == .headsUp { headsUp.show() } else { headsUp.hide() }

        if case .onBreak(let kind) = new {
            popover.performClose(nil)
            overlay.show(kind)
        } else if case .onBreak = old {
            overlay.hide()
        }
        updateStatusItem()
    }

    private func updateStatusItem() {
        guard let button = statusItem.button else { return }
        let symbol: String
        var text = ""
        switch scheduler.phase {
        case .working, .headsUp:
            symbol = "eye"
            if Prefs.menuCountdown { text = Theme.short(scheduler.secondsUntilBreak) }
        case .deferred:
            symbol = "eye.slash"
        case .onBreak:
            symbol = "eye.fill"
            text = Theme.clock(scheduler.breakRemaining)
        case .paused:
            symbol = "pause.circle"
        case .offHours:
            symbol = "moon.zzz"
        }

        if symbol != lastSymbol {
            let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Ease")
            image?.isTemplate = true
            button.image = image
            lastSymbol = symbol
        }

        let title = text.isEmpty ? "" : " " + text
        if button.title != title {
            button.attributedTitle = NSAttributedString(string: title, attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
            ])
        }
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            fitPopover()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    /// Measures the menu's SwiftUI content and makes the popover exactly that size.
    private func fitPopover() {
        guard let host = popover.contentViewController as? NSHostingController<MenuPopover> else { return }
        let size = host.sizeThatFits(in: NSSize(width: 320, height: 2000))
        if ProcessInfo.processInfo.environment["EASE_SNAPSHOT"] != nil {
            FileHandle.standardError.write(Data("popover size: \(size)\n".utf8))
        }
        if size.width > 0, size.height > 0 { popover.contentSize = NSSize(width: 320, height: ceil(size.height)) }
    }

    private func openSettings() {
        popover.performClose(nil)
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            window.title = "Ease Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
