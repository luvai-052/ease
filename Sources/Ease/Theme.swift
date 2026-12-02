import SwiftUI
import AppKit

enum Theme {
    /// Sea-glass teal: eye breaks.
    static let mist = Color(red: 0.42, green: 0.86, blue: 0.84)
    /// Warm dusk peach: long breaks.
    static let dusk = Color(red: 1.0, green: 0.66, blue: 0.50)

    static func accent(_ kind: BreakKind) -> Color { kind == .long ? dusk : mist }

    /// Colour fields for the break backdrop (3×3 mesh, row by row).
    static func mesh(_ kind: BreakKind) -> [Color] {
        switch kind {
        case .short:
            return [
                Color(red: 0.05, green: 0.20, blue: 0.30), Color(red: 0.07, green: 0.33, blue: 0.40), Color(red: 0.12, green: 0.16, blue: 0.38),
                Color(red: 0.06, green: 0.40, blue: 0.44), Color(red: 0.20, green: 0.62, blue: 0.62), Color(red: 0.16, green: 0.24, blue: 0.52),
                Color(red: 0.03, green: 0.10, blue: 0.20), Color(red: 0.10, green: 0.26, blue: 0.40), Color(red: 0.05, green: 0.08, blue: 0.22),
            ]
        case .long:
            return [
                Color(red: 0.32, green: 0.12, blue: 0.30), Color(red: 0.56, green: 0.24, blue: 0.30), Color(red: 0.24, green: 0.12, blue: 0.36),
                Color(red: 0.70, green: 0.34, blue: 0.30), Color(red: 0.96, green: 0.58, blue: 0.42), Color(red: 0.52, green: 0.26, blue: 0.44),
                Color(red: 0.14, green: 0.06, blue: 0.20), Color(red: 0.36, green: 0.14, blue: 0.28), Color(red: 0.10, green: 0.05, blue: 0.18),
            ]
        }
    }

    static func clock(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return s >= 3600
            ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
            : String(format: "%d:%02d", s / 60, s % 60)
    }

    /// "12 min", "45 s": calmer than a ticking clock.
    static func short(_ seconds: Int) -> String {
        seconds >= 60 ? "\(Int((Double(seconds) / 60).rounded(.up))) min" : "\(max(0, seconds)) s"
    }
}

/// Stand-in for @State: in the macOS 27 SDK @State is a macro whose plugin only ships with full Xcode,
/// so this lets Ease build with just the Command Line Tools.
final class Box<Value>: ObservableObject {
    @Published var value: Value
    init(_ value: Value) { self.value = value }
}

/// Hosting view that takes the first click even when its window isn't key,
/// so buttons in floating panels respond on the first click.
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
