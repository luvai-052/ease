import SwiftUI
import Charts

struct MenuPopover: View {
    @ObservedObject var scheduler: BreakScheduler
    @ObservedObject var stats: StatsStore
    let openSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            actions
            Divider().opacity(0.5)
            today
            week
            Divider().opacity(0.5)
            footer
            MakerLine()
        }
        .padding(18)
        .frame(width: 320, alignment: .top)
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().stroke(.primary.opacity(0.08), lineWidth: 4)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeInOut(duration: 0.4), value: progress)
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(accent)
            }
            .frame(width: 52, height: 52)
            .padding(6)
            .glassEffect(.regular.tint(accent.opacity(0.12)), in: .circle)

            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 17, weight: .semibold))
                Text(subtitle).font(.system(size: 13)).foregroundStyle(.secondary).monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.snappy, value: scheduler.secondsUntilBreak)
            }
            Spacer()
        }
    }

    private var accent: Color { scheduler.nextKind == .long ? Theme.dusk : Theme.mist }

    private var progress: Double {
        switch scheduler.phase {
        case .working, .headsUp, .deferred:
            let i = Double(scheduler.interval)
            return i > 0 ? 1 - Double(scheduler.secondsUntilBreak) / i : 0
        case .onBreak:
            return scheduler.breakTotal > 0
                ? 1 - Double(scheduler.breakRemaining) / Double(scheduler.breakTotal) : 0
        default:
            return 0
        }
    }

    private var icon: String {
        switch scheduler.phase {
        case .paused: return "pause.fill"
        case .offHours: return "moon.zzz.fill"
        case .deferred: return "hourglass"
        case .onBreak(let k): return k == .long ? "figure.walk" : "eye"
        default: return scheduler.nextKind == .long ? "figure.walk" : "eye"
        }
    }

    private var title: String {
        switch scheduler.phase {
        case .working, .headsUp:
            return scheduler.nextKind == .long ? "Long break next" : "Next eye break"
        case .deferred(let reason): return reason.label
        case .onBreak: return "On a break"
        case .paused: return "Paused"
        case .offHours: return "Outside your hours"
        }
    }

    private var subtitle: String {
        switch scheduler.phase {
        case .working, .headsUp: return "in \(Theme.clock(scheduler.secondsUntilBreak))"
        case .deferred: return "Your break will start right after"
        case .onBreak: return "\(Theme.clock(scheduler.breakRemaining)) left"
        case .paused(let until):
            guard let until else { return "Until you resume" }
            return "Until \(until.formatted(date: .omitted, time: .shortened))"
        case .offHours: return "Breaks resume at \(Prefs.officeStart):00"
        }
    }

    // MARK: Actions

    @ViewBuilder
    private var actions: some View {
        if case .paused = scheduler.phase {
            Button { scheduler.resume() } label: {
                Label("Resume breaks", systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .tint(Theme.mist)
            .controlSize(.large)
        } else {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Button { scheduler.startBreak(.short) } label: {
                        Label("Eye break", systemImage: "eye").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Theme.mist.opacity(0.85))
                    Button { scheduler.startBreak(.long) } label: {
                        Label("Move", systemImage: "figure.walk").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                    Menu {
                        Button("Skip next break") { scheduler.skipNext() }
                        Divider()
                        Button("Pause for 30 minutes") { scheduler.pause(for: 30 * 60) }
                        Button("Pause for 1 hour") { scheduler.pause(for: 60 * 60) }
                        Button("Pause for 2 hours") { scheduler.pause(for: 2 * 60 * 60) }
                        Button("Pause until tomorrow") { scheduler.pauseUntilTomorrow() }
                        Button("Pause until I resume") { scheduler.pause(for: nil) }
                    } label: {
                        Image(systemName: "pause.fill")
                    }
                    .menuIndicator(.hidden)
                    .buttonStyle(.glass)
                    .fixedSize()
                }
                .controlSize(.large)
            }
        }
    }

    // MARK: Stats

    private var today: some View {
        let s = stats.today
        return HStack(spacing: 0) {
            stat("\(s.taken)", s.skipped > 0 ? "taken · \(s.skipped) skipped" : "breaks taken")
            stat(activeTime(s.eyesOffSeconds), "eyes off screen")
            stat(activeTime(s.activeSeconds), "screen time")
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(Font.system(size: 22, weight: .semibold)).monospacedDigit()
            Text(label).font(Font.system(size: 11)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func activeTime(_ seconds: Int) -> String {
        let h = seconds / 3600, m = (seconds % 3600) / 60
        if h == 0 && m == 0 && seconds > 0 { return "\(seconds)s" }
        return h > 0 ? "\(h)h \(m)m" : "\(m)m"
    }

    private var week: some View {
        let days = stats.recent(7)
        return VStack(alignment: .leading, spacing: 6) {
            Text("Last 7 days").font(Font.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            Chart {
                ForEach(days, id: \.date) { day in
                    BarMark(x: .value("Day", day.date, unit: .day), y: .value("Taken", day.stat.taken), width: .ratio(0.55))
                        .foregroundStyle(Theme.mist.gradient)
                        .cornerRadius(3)
                }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
                }
            }
            .chartYAxis(.hidden)
            .frame(height: 64)
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack {
            Button("Settings…", action: openSettings)
            Spacer()
            Button("Quit Ease") { NSApp.terminate(nil) }
        }
        .buttonStyle(.plain)
        .font(Font.system(size: 13))
        .foregroundStyle(.secondary)
    }
}
