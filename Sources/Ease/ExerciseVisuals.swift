import SwiftUI

/// The guide in the middle of the break screen: one liquid-glass object (see GlassOrb.swift)
/// with a quiet glyph or label on top. It grows out of nothing on its own springs.
struct ExerciseStage: View {
    let visual: ExerciseVisual
    let accent: Color
    let reduceMotion: Bool

    static let size: CGFloat = 540

    var body: some View {
        ZStack {
            GlassOrb(choreography: OrbChoreography(visual), accent: accent, reduceMotion: reduceMotion)
            overlay
        }
        .frame(width: Self.size, height: Self.size)
    }

    @ViewBuilder
    private var overlay: some View {
        switch visual {
        case .farFocus:
            Image(systemName: "eye")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(.white.opacity(0.88))
                .modifier(SettleIn(delay: 0.9))
        case .blink:
            EmptyView()
        case .palming:
            Image(systemName: "hand.raised")
                .font(.system(size: 44, weight: .ultraLight))
                .foregroundStyle(.white.opacity(0.75))
                .modifier(SettleIn(delay: 0.9))
        case .breathe(let pattern):
            TimelineView(.periodic(from: .now, by: 0.25)) { context in
                let s = BreathState(pattern: pattern, t: context.date.timeIntervalSinceReferenceDate)
                VStack(spacing: 6) {
                    Text(s.label)
                        .font(.system(size: 19, weight: .medium))
                        .tracking(0.2)
                        .contentTransition(.opacity)
                        .animation(.easeInOut(duration: 0.9), value: s.label)
                    Text("\(s.secondsLeft)")
                        .font(.system(size: 13, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.55))
                        .contentTransition(.numericText(countsDown: true))
                        .animation(.smooth(duration: 0.4), value: s.secondsLeft)
                }
                .foregroundStyle(.white)
            }
            .modifier(SettleIn(delay: 0.9))
        case .figure(let symbols):
            TimelineView(.periodic(from: .now, by: 4)) { context in
                let i = Int(context.date.timeIntervalSinceReferenceDate / 4) % max(1, symbols.count)
                Image(systemName: symbols[i])
                    .font(.system(size: 92, weight: .thin))
                    .foregroundStyle(.white.opacity(0.92))
                    .contentTransition(.symbolEffect(.replace.downUp))
                    .animation(.smooth(duration: 0.9), value: i)
            }
            .modifier(SettleIn(delay: 0.9))
        }
    }
}

/// Fades a glyph in after the glass has formed around it.
private struct SettleIn: ViewModifier {
    let delay: Double
    @StateObject private var on = Box(false)

    func body(content: Content) -> some View {
        content
            .opacity(on.value ? 1 : 0)
            .blur(radius: on.value ? 0 : 6)
            .scaleEffect(on.value ? 1 : 0.96)
            .onAppear {
                withAnimation(Motion.out(1.2).delay(delay)) { on.value = true }
            }
    }
}

/// One motion language for the whole app: long, soft exponential ease-outs and springs without bounce.
enum Motion {
    /// Expo-style ease out: quick to start, a long gentle settle.
    static func out(_ duration: Double) -> Animation { .timingCurve(0.16, 1, 0.3, 1, duration: duration) }
    /// Symmetric, for fading between states.
    static func fade(_ duration: Double) -> Animation { .timingCurve(0.45, 0, 0.2, 1, duration: duration) }
    static let settle = Animation.spring(response: 0.9, dampingFraction: 0.9)
}

struct BreathState {
    let label: String
    let level: Double
    let secondsLeft: Int

    init(pattern: BreathPattern, t: Double) {
        let c = t.truncatingRemainder(dividingBy: pattern.cycle)
        var acc = 0.0
        var from = pattern.phases.last!.to
        for phase in pattern.phases {
            if c < acc + phase.seconds {
                let p = (c - acc) / phase.seconds
                let eased = 0.5 - cos(p * .pi) / 2
                label = phase.label
                level = from + (phase.to - from) * eased
                secondsLeft = Int(ceil(acc + phase.seconds - c))
                return
            }
            acc += phase.seconds
            from = phase.to
        }
        label = ""; level = 0; secondsLeft = 0
    }
}
