import SwiftUI
import ServiceManagement
import UniformTypeIdentifiers

struct SettingsView: View {
    var body: some View {
        TabView {
            BreaksTab().tabItem { Label("Breaks", systemImage: "eye") }
            BreakScreenTab().tabItem { Label("Break Screen", systemImage: "sparkles.rectangle.stack") }
            SmartPauseTab().tabItem { Label("Smart Pause", systemImage: "pause.circle") }
            ScheduleTab().tabItem { Label("Schedule", systemImage: "calendar") }
            SoundsTab().tabItem { Label("Sounds", systemImage: "speaker.wave.2") }
            AboutTab().tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(width: 560, height: 520)
    }
}

private struct BreaksTab: View {
    @AppStorage(K.shortInterval) private var interval = 20
    @AppStorage(K.shortDuration) private var duration = 20
    @AppStorage(K.longEnabled) private var longEnabled = true
    @AppStorage(K.longEvery) private var longEvery = 3
    @AppStorage(K.longDuration) private var longDuration = 5
    @AppStorage(K.headsUp) private var headsUp = 20
    @AppStorage(K.idleCounts) private var idleCounts = true
    @AppStorage(K.menuCountdown) private var menuCountdown = true
    @StateObject private var login = Box(SMAppService.mainApp.status == .enabled)

    var body: some View {
        Form {
            Section("Eye breaks") {
                Stepper("Every \(interval) minutes", value: $interval, in: 5...90, step: 5)
                Stepper("Lasting \(duration) seconds", value: $duration, in: 10...120, step: 5)
            }
            Section("Long breaks") {
                Toggle("Take a longer break to move", isOn: $longEnabled)
                Stepper("Every \(ordinal(longEvery)) break", value: $longEvery, in: 2...8)
                    .disabled(!longEnabled)
                Stepper("Lasting \(longDuration) minutes", value: $longDuration, in: 1...20)
                    .disabled(!longEnabled)
            }
            Section {
                Stepper(headsUp == 0 ? "No heads-up" : "Heads-up \(headsUp) seconds before",
                        value: $headsUp, in: 0...60, step: 5)
                Toggle("Time away from the Mac counts as a break", isOn: $idleCounts)
                Toggle("Show time left in the menu bar", isOn: $menuCountdown)
                Toggle("Open Ease at login", isOn: $login.value)
                    .onChange(of: login.value) { on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            login.value = SMAppService.mainApp.status == .enabled
                        }
                    }
            }
        }
        .formStyle(.grouped)
    }

    private func ordinal(_ n: Int) -> String {
        switch n {
        case 2: return "2nd"
        case 3: return "3rd"
        default: return "\(n)th"
        }
    }
}

private struct BreakScreenTab: View {
    @AppStorage(K.sceneShort) private var sceneShort = "midnight"
    @AppStorage(K.sceneLong) private var sceneLong = "midnight"
    @AppStorage(K.eyeRoutine) private var eyeRoutine = "look"
    @AppStorage(K.longRoutine) private var longRoutine = "desk"
    @AppStorage(K.strictBreaks) private var strict = true

    var body: some View {
        Form {
            Section {
                Toggle("Pause the break while I'm using the Mac", isOn: $strict)
            } footer: {
                Text("A break only counts while you're away from the keyboard and mouse. After 45 seconds of use, Ease lets the break go.")
                    .foregroundStyle(.secondary)
            }
            Section("Eye breaks") {
                Picker("Guidance", selection: $eyeRoutine) {
                    ForEach(Routines.eyeRoutines) { Text($0.name).tag($0.id) }
                }
                Picker("Background", selection: $sceneShort) {
                    ForEach(BreakScene.allCases) { Text($0.title).tag($0.rawValue) }
                }
            }
            Section("Long breaks") {
                Picker("Routine", selection: $longRoutine) {
                    ForEach(Routines.longRoutines) { Text($0.name).tag($0.id) }
                }
                Picker("Background", selection: $sceneLong) {
                    ForEach(BreakScene.allCases) { Text($0.title).tag($0.rawValue) }
                }
            }
            Section {
                HStack {
                    Button("Preview eye break") { AppActions.previewBreak?(.short) }
                    Button("Preview long break") { AppActions.previewBreak?(.long) }
                }
                .buttonStyle(.glass)
            } footer: {
                Text("The screen explains each step, then goes dark so your eyes can rest elsewhere. Esc twice closes a preview.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

/// Lets settings reach the running scheduler without a global singleton.
@MainActor
enum AppActions {
    static var previewBreak: ((BreakKind) -> Void)?
}

private struct SmartPauseTab: View {
    @AppStorage(K.pauseCalls) private var calls = true
    @AppStorage(K.pauseVideo) private var video = true
    @AppStorage(K.pauseFullscreen) private var fullscreen = false
    @AppStorage(K.pauseTyping) private var typing = true
    @AppStorage(K.pauseFocusApps) private var focusEnabled = true
    @StateObject private var apps = Box(Prefs.focusApps)
    private var focusApps: [String] { apps.value }

    var body: some View {
        Form {
            Section {
                Toggle("Calls and meetings (camera or microphone in use)", isOn: $calls)
                Toggle("Video playing", isOn: $video)
                Toggle("Full-screen apps (presentations, games)", isOn: $fullscreen)
                Toggle("Wait up to 30 s for you to stop typing", isOn: $typing)
            } header: {
                Text("Hold breaks until a better moment")
            } footer: {
                Text("A held break starts soon after the call or video ends, with a short heads-up first.")
                    .foregroundStyle(.secondary)
            }

            Section("Focus apps") {
                Toggle("Hold breaks while these apps are in front", isOn: $focusEnabled)
                ForEach(focusApps, id: \.self) { id in
                    HStack {
                        AppIcon(bundleID: id)
                        Text(appName(id))
                        Spacer()
                        Button { remove(id) } label: { Image(systemName: "minus.circle.fill") }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                    }
                }
                Button("Add App…", action: addApp)
            }
            .disabled(false)
        }
        .formStyle(.grouped)
    }

    private func appName(_ id: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return id }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Add"
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if let id = Bundle(url: url)?.bundleIdentifier, !apps.value.contains(id) { apps.value.append(id) }
        }
        Prefs.focusApps = focusApps
    }

    private func remove(_ id: String) {
        apps.value.removeAll { $0 == id }
        Prefs.focusApps = focusApps
    }
}

private struct AppIcon: View {
    let bundleID: String
    var body: some View {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 20, height: 20)
        } else {
            Image(systemName: "app").frame(width: 20, height: 20)
        }
    }
}

private struct ScheduleTab: View {
    @AppStorage(K.officeEnabled) private var enabled = false
    @AppStorage(K.officeStart) private var start = 9
    @AppStorage(K.officeEnd) private var end = 18
    @AppStorage(K.officeDays) private var days = "23456"

    var body: some View {
        Form {
            Section {
                Toggle("Only remind me during working hours", isOn: $enabled)
                Picker("From", selection: $start) {
                    ForEach(0..<24, id: \.self) { Text(hour($0)).tag($0) }
                }
                Picker("Until", selection: $end) {
                    ForEach(1..<25, id: \.self) { Text(hour($0 % 24)).tag($0) }
                }
                HStack(spacing: 6) {
                    ForEach(weekdayOrder, id: \.self) { day in
                        let on = days.contains(String(day))
                        Button {
                            days = on ? days.replacingOccurrences(of: String(day), with: "") : days + String(day)
                        } label: {
                            Text(Calendar.current.veryShortWeekdaySymbols[day - 1])
                                .font(.system(size: 13, weight: .medium))
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(on ? Theme.mist.opacity(0.85) : .primary.opacity(0.07)))
                                .foregroundStyle(on ? .black : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .disabled(!enabled)
            .opacity(enabled ? 1 : 0.9)
        }
        .formStyle(.grouped)
    }

    private var weekdayOrder: [Int] {
        let first = Calendar.current.firstWeekday
        return (0..<7).map { (first - 1 + $0) % 7 + 1 }
    }

    private func hour(_ h: Int) -> String {
        var c = DateComponents()
        c.hour = h
        let date = Calendar.current.date(from: c) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }
}

private struct SoundsTab: View {
    @AppStorage(K.soundsOn) private var on = true
    @AppStorage(K.soundTheme) private var theme = "ease"
    @AppStorage(K.volume) private var volume = 0.7
    @AppStorage(K.ambience) private var ambience = "rain"
    @AppStorage(K.startSound) private var startSound = "Purr"
    @AppStorage(K.endSound) private var endSound = "Glass"
    @StateObject private var previewing = Box(false)

    var body: some View {
        Form {
            Section {
                Toggle("Play sounds", isOn: $on)
                Picker("Sound set", selection: $theme) {
                    Text("Ease chimes").tag("ease")
                    Text("macOS system sounds").tag("system")
                }
                LabeledContent("Volume") {
                    HStack {
                        Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                        Slider(value: $volume, in: 0.1...1)
                        Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
                    }
                }
            }
            .disabled(!on)

            if theme == "ease" {
                Section("Preview") {
                    HStack(spacing: 8) {
                        ForEach(SoundDesign.Cue.allCases, id: \.self) { cue in
                            Button(cue.title) { SoundDesign.shared.play(cue, force: true) }
                        }
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                }
                .disabled(!on)
            } else {
                Section {
                    soundPicker("When a break starts", $startSound)
                    soundPicker("When a break ends", $endSound)
                }
                .disabled(!on)
            }

            Section {
                Picker("Background sound", selection: $ambience) {
                    ForEach(SoundDesign.Ambience.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
                }
                Button(previewing.value ? "Stop preview" : "Preview for 8 seconds") {
                    if previewing.value {
                        SoundDesign.shared.stopAmbience(); previewing.value = false
                    } else {
                        previewing.value = true
                        SoundDesign.shared.startAmbience()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
                            guard previewing.value else { return }
                            SoundDesign.shared.stopAmbience(); previewing.value = false
                        }
                    }
                }
                .disabled(ambience == "off")
            } header: {
                Text("During breaks")
            } footer: {
                Text("Fades in when a break starts and out when it ends.").foregroundStyle(.secondary)
            }
            .disabled(!on)
        }
        .formStyle(.grouped)
    }

    private func soundPicker(_ title: String, _ binding: Binding<String>) -> some View {
        HStack {
            Picker(title, selection: binding) {
                Text("None").tag("")
                ForEach(Prefs.systemSounds, id: \.self) { Text($0).tag($0) }
            }
            Button { NSSound(named: binding.wrappedValue)?.play() } label: { Image(systemName: "play.fill") }
                .buttonStyle(.borderless)
                .disabled(binding.wrappedValue.isEmpty)
        }
    }
}
