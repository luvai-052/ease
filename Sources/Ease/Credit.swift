import SwiftUI

/// Who made Ease, and where to find more.
enum Maker {
    static let name = "Luvai"
    static let site = URL(string: "https://luvai.dev")!
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }
}

/// A small glass "luvai.dev" tag that opens the site.
struct MakerTag: View {
    @StateObject private var hover = Box(false)

    var body: some View {
        Link(destination: Maker.site) {
            HStack(spacing: 5) {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                Text("luvai.dev")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(Theme.mist)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .glassEffect(.regular.tint(Theme.mist.opacity(hover.value ? 0.22 : 0.12)).interactive(), in: .capsule)
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.smooth(duration: 0.25)) { hover.value = h } }
        .help("More apps at luvai.dev")
    }
}

/// One line for the bottom of the menu: "Built by Luvai  [luvai.dev]".
struct MakerLine: View {
    var body: some View {
        HStack(spacing: 8) {
            Text("Built by \(Maker.name) · more apps at")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
            MakerTag()
        }
        .frame(maxWidth: .infinity)
    }
}

/// The About tab in Settings.
struct AboutTab: View {
    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 128, height: 128)
            VStack(spacing: 4) {
                Text("Ease").font(.system(size: 26, weight: .semibold))
                Text("Version \(Maker.version)")
                    .font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit()
            }
            Text("A calm break reminder that gets your eyes off the screen.")
                .font(.system(size: 13)).foregroundStyle(.secondary)
            Divider().frame(width: 220).padding(.vertical, 6)
            VStack(spacing: 10) {
                Text("Built by \(Maker.name)").font(.system(size: 13, weight: .medium))
                MakerTag()
                Text("Find more apps at luvai.dev").font(.system(size: 11)).foregroundStyle(.tertiary)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding()
    }
}
