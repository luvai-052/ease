import AppKit
import SwiftUI

/// A small floating card near the top of the screen: "Eye break in 15 s", with snooze and skip.
/// It never takes focus away from what you're doing.
@MainActor
final class HeadsUpPanel {
    private var panel: NSPanel?
    private let scheduler: BreakScheduler

    init(scheduler: BreakScheduler) {
        self.scheduler = scheduler
    }

    func show() {
        guard panel == nil else { return }
        let host = FirstClickHostingView(rootView: HeadsUpView(scheduler: scheduler))
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)

        let panel = NSPanel(contentRect: host.frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.contentView = host

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main!
        let visible = screen.visibleFrame
        let x = visible.midX - size.width / 2
        let finalY = visible.maxY - size.height + 4
        panel.setFrameOrigin(NSPoint(x: x, y: finalY + 18))
        panel.alphaValue = 0
        panel.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.35
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
            panel.animator().setFrameOrigin(NSPoint(x: x, y: finalY))
        }
        self.panel = panel
    }

    func hide() {
        guard let panel else { return }
        self.panel = nil
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.25
            panel.animator().alphaValue = 0
        }, completionHandler: { panel.orderOut(nil) })
    }
}

private struct HeadsUpView: View {
    @ObservedObject var scheduler: BreakScheduler

    var body: some View {
        let kind = scheduler.nextKind
        let accent = Theme.accent(kind)
        let total = max(1, Prefs.headsUpSec)
        let progress = 1 - Double(scheduler.secondsUntilBreak) / Double(total)

        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle().stroke(.primary.opacity(0.12), lineWidth: 2.5)
                        Circle()
                            .trim(from: 0, to: progress)
                            .stroke(accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.linear(duration: 1), value: progress)
                        Image(systemName: kind == .long ? "figure.walk" : "eye")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .frame(width: 32, height: 32)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(kind == .long ? "Time to move soon" : "Eye break soon")
                            .font(.system(size: 13, weight: .semibold))
                        Text("in \(scheduler.secondsUntilBreak) s")
                            .font(.system(size: 12))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .contentTransition(.numericText(countsDown: true))
                            .animation(.snappy, value: scheduler.secondsUntilBreak)
                    }
                    .frame(minWidth: 118, alignment: .leading)
                }
                .padding(.leading, 10)
                .padding(.trailing, 18)
                .padding(.vertical, 9)
                .glassEffect(.regular, in: .capsule)

                Button("+1 min") { scheduler.snooze(60) }
                Button("+5 min") { scheduler.snooze(5 * 60) }
                Button { scheduler.skipNext() } label: { Image(systemName: "xmark") }
                    .help("Skip this break")
            }
            .buttonStyle(.glass)
            .controlSize(.large)
        }
        .padding(16) // room for the glass shadow
    }
}
