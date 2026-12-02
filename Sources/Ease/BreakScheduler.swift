import AppKit

enum BreakKind: Equatable {
    case short, long
}

enum Phase: Equatable {
    case working
    case headsUp
    case deferred(PauseReason)
    case onBreak(BreakKind)
    case paused(until: Date?)
    case offHours
}

/// The break loop. Ticks once a second; counts only active time; asks SmartPause before starting a break.
@MainActor
final class BreakScheduler: ObservableObject {
    @Published private(set) var phase: Phase = .working
    @Published private(set) var secondsUntilBreak = 0
    @Published private(set) var breakRemaining = 0
    @Published private(set) var breakTotal = 0
    @Published private(set) var nextKind: BreakKind = .short
    @Published private(set) var routine: Routine = Routines.lookAway
    private var stepIndex = 0
    /// True while you're using the Mac during a break: the timer waits and the screen asks you to look away.
    @Published private(set) var breakNudge = false
    /// Seconds since the current step started (drives how long the screen stays lit).
    @Published private(set) var stepAge = 0
    private var busyStreak = 0

    /// Called on every phase change with (old, new).
    var onPhaseChange: ((Phase, Phase) -> Void)?
    /// Called after every tick so the menu bar can redraw.
    var onTick: (() -> Void)?

    let smart = SmartPause()
    let stats: StatsStore

    private var elapsed = 0          // active seconds since the last break
    private var shortsSinceLong = 0  // short breaks since the last long one
    private var typingWait = 0       // seconds a due break has waited for typing to stop
    private var timer: Timer?

    init(stats: StatsStore) {
        self.stats = stats
    }

    var interval: Int { Prefs.shortIntervalSec }

    func start() {
        updateNextKind()
        secondsUntilBreak = interval
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer?.tolerance = 0.1
    }

    // MARK: Tick

    private func tick() {
        defer { onTick?() }

        switch phase {
        case .paused(let until):
            if let until, Date() >= until { resume() }
            return
        case .onBreak:
            breakTick()
            return
        default: break
        }

        if Prefs.officeEnabled && !Prefs.isWithinOfficeHours() {
            if phase != .offHours { elapsed = 0; setPhase(.offHours) }
            secondsUntilBreak = interval
            return
        } else if phase == .offHours {
            setPhase(.working)
        }

        // Time away from the keyboard is rest: long enough, and it counts as the break.
        // Not when the eyes are still on the screen, though (a video or a call without typing).
        let idle = smart.idleSeconds()
        let watching = idle >= 30 && smart.isWatchingScreen()
        if Prefs.idleCounts && !watching {
            if idle >= Double(Prefs.longDurationSec) { shortsSinceLong = 0; updateNextKind() }
            if idle >= Double(max(Prefs.shortDurationSec, 120)) {
                elapsed = 0
                if phase != .working { setPhase(.working) }
                secondsUntilBreak = interval
                return
            }
        }
        if idle < 30 || watching {
            elapsed = min(elapsed + 1, interval)
            stats.addActiveSecond()
        }

        let remaining = interval - elapsed
        secondsUntilBreak = max(0, remaining)

        if remaining > 0 {
            if remaining <= Prefs.headsUpSec {
                if phase == .working { setPhase(.headsUp) }
            } else if phase != .working {
                setPhase(.working) // e.g. after a snooze or a settings change
            }
            return
        }

        // A break is due.
        if let reason = smart.blockingReason(allowTypingDefer: typingWait < 30) {
            if reason == .typing { typingWait += 1 }
            if phase != .deferred(reason) { setPhase(.deferred(reason)) }
            return
        }
        typingWait = 0

        if case .deferred(let reason) = phase, reason != .typing, Prefs.headsUpSec > 0 {
            // The call or video just ended: warn first instead of jumping straight in.
            elapsed = interval - min(Prefs.headsUpSec, 10)
            secondsUntilBreak = interval - elapsed
            setPhase(.headsUp)
            return
        }
        startBreak(nextKind)
    }

    // MARK: Actions

    func startBreak(_ kind: BreakKind) {
        breakTotal = kind == .long ? Prefs.longDurationSec : Prefs.shortDurationSec
        breakRemaining = breakTotal
        routine = Routines.next(for: kind)
        stepIndex = 0
        stepAge = 0
        busyStreak = 0
        breakNudge = false
        SoundDesign.shared.play(.breakStart)
        setPhase(.onBreak(kind))
    }

    /// One second of a break. Time only counts while you're away from the keyboard and mouse.
    private func breakTick() {
        guard case .onBreak(let kind) = phase else { return }
        stepAge += 1
        let touching = Prefs.strictBreaks && stepAge > 3 && smart.idleSeconds() < 1.2
        if touching {
            busyStreak += 1
            if !breakNudge { breakNudge = true; SoundDesign.shared.play(.nudge) }
            // Clearly busy: let it go rather than nag.
            if busyStreak >= 45 { finishBreak(completed: false); return }
            return
        }
        busyStreak = 0
        if breakNudge { breakNudge = false }

        breakRemaining -= 1
        stats.record(eyesOff: 1)
        if breakRemaining <= 0 { finishBreak(completed: true); return }

        let progress = Double(breakTotal - breakRemaining) / Double(max(1, breakTotal))
        let step = routine.step(at: progress).index
        if step != stepIndex {
            stepIndex = step
            // Eye breaks change step by sound only; long breaks also light the screen briefly.
            if kind == .long { stepAge = 0 }
            SoundDesign.shared.play(.step)
        }
    }

    func finishBreak(completed: Bool) {
        guard case .onBreak(let kind) = phase else { return }
        breakNudge = false
        if completed {
            SoundDesign.shared.play(.breakEnd)
            stats.record { $0.taken += 1 }
        } else {
            SoundDesign.shared.play(.skip)
            stats.record { $0.skipped += 1 }
        }
        advanceCycle(after: kind)
        setPhase(.working)
    }

    /// Push the coming (or current) break back by `seconds`.
    func snooze(_ seconds: Int) {
        SoundDesign.shared.play(.snooze)
        stats.record { $0.snoozed += 1 }
        elapsed = max(0, interval - seconds)
        secondsUntilBreak = interval - elapsed
        typingWait = 0
        setPhase(.working)
    }

    func skipNext() {
        SoundDesign.shared.play(.skip)
        stats.record { $0.skipped += 1 }
        advanceCycle(after: nextKind)
        setPhase(.working)
    }

    func pause(for duration: TimeInterval?) {
        if case .onBreak = phase { finishBreak(completed: false) }
        setPhase(.paused(until: duration.map { Date().addingTimeInterval($0) }))
    }

    func pauseUntilTomorrow() {
        if case .onBreak = phase { finishBreak(completed: false) }
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date()))!
        setPhase(.paused(until: tomorrow))
    }

    func resume() {
        elapsed = 0
        secondsUntilBreak = interval
        setPhase(.working)
    }

    // MARK: Helpers

    private func advanceCycle(after kind: BreakKind) {
        if kind == .long { shortsSinceLong = 0 } else { shortsSinceLong += 1 }
        elapsed = 0
        typingWait = 0
        secondsUntilBreak = interval
        updateNextKind()
    }

    private func updateNextKind() {
        nextKind = Prefs.longEnabled && shortsSinceLong >= Prefs.longEvery - 1 ? .long : .short
    }

    private func setPhase(_ new: Phase) {
        let old = phase
        guard old != new else { return }
        if Prefs.fast { FileHandle.standardError.write(Data(("phase \(old) -> \(new) elapsed=\(elapsed) idle=\(Int(smart.idleSeconds()))" + "\n").utf8)) }
        updateNextKind()
        phase = new
        if new == .headsUp { SoundDesign.shared.play(.headsUp) }
        if case .onBreak = new { SoundDesign.shared.startAmbience() }
        if case .onBreak = old { SoundDesign.shared.stopAmbience() }
        onPhaseChange?(old, new)
    }
}
