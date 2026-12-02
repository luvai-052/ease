import AppKit
import SwiftUI

/// Drives the bloom-in / iris-out transition.
@MainActor
final class BreakPresence: ObservableObject {
    @Published var shown = false
    let origin: CGPoint
    init(origin: CGPoint) { self.origin = origin }
}

/// Full-screen break windows, one per display.
@MainActor
final class BreakOverlay {
    private var windows: [NSWindow] = []
    private var presences: [BreakPresence] = []
    private var keyMonitor: Any?
    private var lastEscape: Date?
    private var previousApp: NSRunningApplication?
    private let scheduler: BreakScheduler

    init(scheduler: BreakScheduler) {
        self.scheduler = scheduler
    }

    func show(_ kind: BreakKind) {
        hide(animated: false)
        previousApp = NSWorkspace.shared.frontmostApplication

        let mouse = NSEvent.mouseLocation
        let primary = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        let scene = BreakScene(rawValue: kind == .long ? Prefs.sceneLong : Prefs.sceneShort) ?? .aurora

        for screen in NSScreen.screens {
            let window = OverlayWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.isReleasedWhenClosed = false
            window.animationBehavior = .none

            // The bloom starts at the pointer on its screen, at the centre elsewhere.
            let f = screen.frame
            let origin = screen == primary
                ? CGPoint(x: mouse.x - f.minX, y: f.maxY - mouse.y)
                : CGPoint(x: f.width / 2, y: f.height / 2)
            let presence = BreakPresence(origin: origin)

            let content = FirstClickHostingView(rootView: BreakView(
                scheduler: scheduler, presence: presence, kind: kind, scene: scene, isPrimary: screen == primary))
            content.frame = NSRect(origin: .zero, size: f.size)
            content.autoresizingMask = [.width, .height]
            window.contentView = content
            window.setFrame(f, display: true)
            window.orderFrontRegardless()
            if screen == primary { window.makeKey() }
            windows.append(window)
            presences.append(presence)
        }

        let primaryWindow = windows.first { $0.screen == primary } ?? windows.first
        Snapshot.windowNumberProvider = { [weak primaryWindow] in primaryWindow?.windowNumber }
        Snapshot.schedule(label: kind == .long ? "long" : "short", at: [0.8, 1.6, 2.6, 5, 9, 14])

        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async { [presences] in
            withAnimation(.smooth(duration: 2.2)) { presences.forEach { $0.shown = true } }
        }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.keyCode == 53 else { return event } // Esc
            if let last = self.lastEscape, Date().timeIntervalSince(last) < 1 {
                self.scheduler.finishBreak(completed: false)
            } else {
                self.lastEscape = Date()
            }
            return nil
        }
    }

    func hide(animated: Bool = true) {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        lastEscape = nil
        let closing = windows, fading = presences
        windows = []
        presences = []
        guard !closing.isEmpty else { return }

        if animated {
            withAnimation(.smooth(duration: 1.6)) { fading.forEach { $0.shown = false } }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.7) { closing.forEach { $0.orderOut(nil) } }
        } else {
            closing.forEach { $0.orderOut(nil) }
        }
        previousApp?.activate()
        previousApp = nil
    }
}

private final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

// MARK: - Break screen

/// The break screen's job is to send your eyes AWAY from it.
/// It explains the step for a few seconds, then fades to near-black. Sound carries the rest:
/// a tone for each step and a chime when it's time to come back.
/// If you touch the Mac, the timer waits and the screen asks you to look away.
struct BreakView: View {
    @ObservedObject var scheduler: BreakScheduler
    @ObservedObject var presence: BreakPresence
    let kind: BreakKind
    let scene: BreakScene
    let isPrimary: Bool
    @Namespace private var glass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var accent: Color { Theme.accent(kind) }
    private var routine: Routine { scheduler.routine }
    private var progress: Double {
        scheduler.breakTotal > 0 ? Double(scheduler.breakTotal - scheduler.breakRemaining) / Double(scheduler.breakTotal) : 0
    }
    private var shown: Bool { presence.shown }
    private var darkHint: String {
        if kind == .long {
            return "Step away  ·  a soft chime marks each step"
        }
        return "Look away  ·  a chime will call you back"
    }
    /// How long each step stays lit before the screen goes dark.
    private var litSeconds: Int { kind == .long ? 10 : 5 }
    private var nudging: Bool { scheduler.breakNudge }
    private var lit: Bool { shown && (scheduler.stepAge < litSeconds || nudging) }

    var body: some View {
        let (index, _) = routine.step(at: progress)
        let step = routine.steps[index]
        let darkLevel = kind == .long ? 0.86 : 0.95

        GeometryReader { geo in
            ZStack {
                SceneBackground(scene: scene, kind: kind, dim: lit ? 0.3 : darkLevel)
                Color.black.opacity(0.15)

                if isPrimary {
                    primary(step: step, index: index)
                }
            }
            .mask {
                // Bloom: a soft circle that grows from the pointer until it covers the screen.
                let cover = hypot(geo.size.width, geo.size.height) * 2.3
                Circle()
                    .frame(width: cover, height: cover)
                    .scaleEffect(shown ? 1 : 0.001)
                    .blur(radius: shown ? 0 : 80)
                    .position(presence.origin)
            }
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private func primary(step: ExerciseStep, index: Int) -> some View {
        ZStack {
            if nudging {
                nudge
                    .transition(.blurReplace)
            } else if lit {
                intro(step: step, index: index)
                    .transition(.blurReplace)
            } else {
                // Dark phase: a whisper at the bottom, nothing to look at.
                VStack {
                    Spacer()
                    Text(darkHint)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.22))
                        .padding(.bottom, 34)
                }
                .transition(.opacity)
            }
        }
        .animation(Motion.fade(2.4), value: lit)
        .animation(Motion.fade(0.9), value: nudging)
        .animation(Motion.fade(1.2), value: index)
    }

    private func intro(step: ExerciseStep, index: Int) -> some View {
        VStack(spacing: 0) {
            topBar
            Spacer(minLength: 10)

            // The glass grows itself on springs; the view only fades.
            ExerciseStage(visual: step.visual, accent: accent, reduceMotion: reduceMotion)
                .id("stage-\(index)")
                .transition(.opacity.animation(Motion.fade(1.2)))
                .opacity(shown ? 1 : 0)
                .animation(Motion.fade(1.0).delay(shown ? 0.35 : 0), value: shown)
                .padding(.vertical, -40)

            VStack(spacing: 14) {
                RevealText(text: step.title, shown: shown, delay: 1.05)
                    .font(.system(size: 54, weight: .semibold))
                    .tracking(-1.2)
                    .foregroundStyle(.white)
                Text(step.instruction)
                    .font(.system(size: 19))
                    .lineSpacing(6)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.66))
                    .frame(maxWidth: 660)
                    .opacity(shown ? 1 : 0)
                    .blur(radius: shown ? 0 : 6)
                    .offset(y: shown ? 0 : 8)
                    .animation(Motion.out(1.6).delay(shown ? 1.35 : 0), value: shown)
            }
            .id("text-\(index)")
            .transition(.opacity.combined(with: .offset(y: 6)).animation(Motion.out(1.0)))
            .padding(.top, 8)

            Spacer(minLength: 10)
            controls(index: index)
            Text("The screen will go dark. Press Esc twice to skip.")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.3))
                .padding(.top, 12)
                .padding(.bottom, 30)
        }
    }

    /// Shown while you're using the Mac during a break.
    private var nudge: some View {
        VStack(spacing: 0) {
            topBar
            Spacer()
            VStack(spacing: 16) {
                Image(systemName: kind == .long ? "figure.walk" : "eye.slash")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(accent)
                    .symbolEffect(.breathe, options: .repeating, isActive: !reduceMotion)
                Text(kind == .long ? "Step away from the Mac" : "Look away from the screen")
                    .font(.system(size: 40, weight: .semibold))
                    .tracking(-0.8)
                    .foregroundStyle(.white)
                Text("Paused with \(Theme.clock(scheduler.breakRemaining)) left. It carries on when you let go.")
                    .font(.system(size: 17))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.62))
            }
            Spacer()
            controls(index: routine.step(at: progress).index)
                .padding(.bottom, 52)
        }
    }

    private var topBar: some View {
        HStack {
            Label {
                Text(kind == .long ? "Long break  ·  \(routine.name)" : "Eye break")
            } icon: {
                Image(systemName: kind == .long ? "figure.walk" : "eye")
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .glassEffect(.clear, in: .capsule)

            Spacer()

            TimePill(remaining: scheduler.breakRemaining, progress: progress, accent: accent)
        }
        .padding(.horizontal, 36)
        .padding(.top, 32)
        .offset(y: shown ? 0 : -14)
        .opacity(shown ? 1 : 0)
        .animation(Motion.out(1.6).delay(shown ? 0.8 : 0), value: shown)
    }

    /// The controls start as one drop of glass and flow apart; at the end they melt back together.
    private func controls(index: Int) -> some View {
        GlassEffectContainer(spacing: 18) {
            HStack(spacing: shown ? 26 : -96) {
                if routine.steps.count > 1 {
                    StepDots(count: routine.steps.count, current: index, accent: accent)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 17)
                        .glassEffect(.clear, in: .capsule)
                        .glassEffectID("dots", in: glass)
                }
                GlassPillButton(title: "5 more min", symbol: "clock.arrow.circlepath") { scheduler.snooze(5 * 60) }
                    .glassEffectID("snooze", in: glass)
                GlassPillButton(title: "End break", symbol: "xmark") { scheduler.finishBreak(completed: false) }
                    .glassEffectID("end", in: glass)
            }
        }
        .opacity(shown ? 1 : 0)
        .animation(.spring(response: 1.3, dampingFraction: 0.86).delay(shown ? 1.6 : 0), value: shown)
    }
}

/// A clear-glass capsule button that responds to the pointer.
private struct GlassPillButton: View {
    let title: String
    let symbol: String
    let action: () -> Void
    @StateObject private var hover = Box(false)

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 22)
                .padding(.vertical, 14)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(.clear.tint(.white.opacity(hover.value ? 0.10 : 0)).interactive(), in: .capsule)
        .scaleEffect(hover.value ? 1.025 : 1)
        .animation(.spring(response: 0.45, dampingFraction: 0.8), value: hover.value)
        .onHover { hover.value = $0 }
    }
}

/// Words that rise out of a blur one after another.
private struct RevealText: View {
    let text: String
    let shown: Bool
    let delay: Double

    var body: some View {
        let words = text.split(separator: " ").map(String.init)
        HStack(spacing: 13) {
            ForEach(words.indices, id: \.self) { i in
                Text(words[i])
                    .opacity(shown ? 1 : 0)
                    .blur(radius: shown ? 0 : 8)
                    .offset(y: shown ? 0 : 10)
                    .animation(Motion.out(1.5).delay(shown ? delay + Double(i) * 0.08 : 0), value: shown)
            }
        }
        .shadow(color: .black.opacity(0.35), radius: 30, y: 10)
    }
}

/// Clear-glass capsule: time left with a ring of progress.
private struct TimePill: View {
    let remaining: Int
    let progress: Double
    let accent: Color

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().stroke(.white.opacity(0.2), lineWidth: 2.5)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 1), value: progress)
            }
            .frame(width: 18, height: 18)
            Text(Theme.clock(remaining))
                .font(.system(size: 17, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .contentTransition(.numericText(countsDown: true))
                .animation(.snappy, value: remaining)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .glassEffect(.clear, in: .capsule)
    }
}

/// One capsule per step; the current one is long and lit.
private struct StepDots: View {
    let count: Int
    let current: Int
    let accent: Color

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { i in
                Capsule()
                    .fill(i == current ? accent : .white.opacity(i < current ? 0.7 : 0.25))
                    .frame(width: i == current ? 28 : 7, height: 7)
            }
        }
        .animation(.spring(duration: 0.9, bounce: 0.3), value: current)
    }
}
