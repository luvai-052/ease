import Foundation

/// What the centre of the break screen shows (briefly) for a step.
/// Visuals are glanceable on purpose: they explain the step, then the screen goes dark.
enum ExerciseVisual: Equatable {
    case farFocus                 // look into the distance
    case blink                    // blink slowly
    case palming                  // cup your hands over closed eyes
    case breathe(BreathPattern)
    case figure([String])         // SF Symbol poses
}

enum BreathPattern: Equatable {
    case calm   // in 4, out 6
    case box    // in 4, hold 4, out 4, hold 4

    var phases: [(label: String, seconds: Double, to: Double)] {
        switch self {
        case .calm: return [("Breathe in", 4, 1), ("Breathe out", 6, 0)]
        case .box: return [("Breathe in", 4, 1), ("Hold", 4, 1), ("Breathe out", 4, 0), ("Hold", 4, 0)]
        }
    }
    var cycle: Double { phases.reduce(0) { $0 + $1.seconds } }
}

struct ExerciseStep: Equatable {
    let title: String
    let instruction: String
    let visual: ExerciseVisual
    /// Share of the break this step gets, relative to the other steps.
    let weight: Double
}

struct Routine: Equatable, Identifiable {
    let id: String
    let name: String
    let steps: [ExerciseStep]

    /// The current step and how far through it we are (0…1), given how far through the break we are.
    func step(at progress: Double) -> (index: Int, local: Double) {
        let total = steps.reduce(0) { $0 + $1.weight }
        var acc = 0.0
        for (i, s) in steps.enumerated() {
            let share = s.weight / total
            if progress < acc + share || i == steps.count - 1 {
                return (i, min(1, max(0, (progress - acc) / share)))
            }
            acc += share
        }
        return (0, 0)
    }
}

enum Routines {
    // MARK: Eye breaks: the point is to look AWAY from the screen.

    static let lookAway = Routine(id: "look", name: "Look away", steps: [
        ExerciseStep(title: "Look far away",
                     instruction: "Rest your eyes on something at least 6 metres (20 feet) away.\nA chime will tell you when to come back.",
                     visual: .farFocus, weight: 1),
    ])

    static let lookAwayBlink = Routine(id: "lookblink", name: "Look away and blink", steps: [
        ExerciseStep(title: "Look far away",
                     instruction: "Rest your eyes on something at least 6 metres (20 feet) away.\nA chime will tell you when to come back.",
                     visual: .farFocus, weight: 1.3),
        ExerciseStep(title: "Blink slowly",
                     instruction: "Keep looking far away and blink slowly a few times.",
                     visual: .blink, weight: 1),
    ])

    static let eyeRoutines = [lookAway, lookAwayBlink]

    // MARK: Long breaks: away from the desk, led by sound.

    static let deskReset = Routine(id: "desk", name: "Desk reset", steps: [
        ExerciseStep(title: "Arrive",
                     instruction: "Sit back and close your eyes. Let your breath slow down.",
                     visual: .breathe(.calm), weight: 1.1),
        ExerciseStep(title: "Neck release",
                     instruction: "Tilt your ear toward your shoulder. Hold, breathe, then switch sides.",
                     visual: .figure(["figure.mind.and.body", "figure.cooldown"]), weight: 1),
        ExerciseStep(title: "Shoulder rolls",
                     instruction: "Roll your shoulders up, back and down. Slowly, five times.",
                     visual: .figure(["figure.stand", "figure.arms.open"]), weight: 1),
        ExerciseStep(title: "Wrists and hands",
                     instruction: "Arm out, palm up. Gently pull your fingers back. Switch hands.",
                     visual: .figure(["hand.raised.fingers.spread.fill", "hand.raised.fill"]), weight: 1),
        ExerciseStep(title: "Open your chest",
                     instruction: "Clasp your hands behind you, lift your chest and look up a little.",
                     visual: .figure(["figure.arms.open", "figure.flexibility"]), weight: 1),
        ExerciseStep(title: "Stand and reach",
                     instruction: "Stand up. Reach both arms overhead and lean gently to each side.",
                     visual: .figure(["figure.stand", "figure.yoga"]), weight: 1),
        ExerciseStep(title: "Rest your eyes",
                     instruction: "Rub your palms warm and cup them over your closed eyes.",
                     visual: .palming, weight: 1),
        ExerciseStep(title: "Take a walk",
                     instruction: "Refill your water, look out of a window. Walk until the chime.",
                     visual: .figure(["figure.walk", "figure.walk.motion"]), weight: 1.6),
    ])

    static let justBreathe = Routine(id: "breathe", name: "Just breathe", steps: [
        ExerciseStep(title: "Box breathing",
                     instruction: "Close your eyes. In for four, hold for four, out for four, hold for four.",
                     visual: .breathe(.box), weight: 2),
        ExerciseStep(title: "Let it settle",
                     instruction: "Breathe naturally. Let your shoulders and jaw soften.",
                     visual: .breathe(.calm), weight: 1),
    ])

    static let walkAway = Routine(id: "walk", name: "Walk away", steps: [
        ExerciseStep(title: "Step away",
                     instruction: "Stand up and leave the screen. A chime will call you back.",
                     visual: .figure(["figure.walk", "figure.walk.motion"]), weight: 1),
    ])

    static let longRoutines = [deskReset, justBreathe, walkAway]

    static func next(for kind: BreakKind) -> Routine {
        if kind == .long {
            return longRoutines.first { $0.id == Prefs.longRoutine } ?? deskReset
        }
        return eyeRoutines.first { $0.id == Prefs.eyeRoutine } ?? lookAway
    }
}
