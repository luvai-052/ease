import Foundation

/// UserDefaults keys. Settings views bind to these with @AppStorage; the scheduler reads them every tick,
/// so changes apply immediately.
enum K {
    static let shortInterval = "shortIntervalMinutes"
    static let shortDuration = "shortDurationSeconds"
    static let longEnabled = "longEnabled"
    static let longEvery = "longEveryNBreaks"
    static let longDuration = "longDurationMinutes"
    static let headsUp = "headsUpSeconds"
    static let idleCounts = "idleCountsAsBreak"
    static let menuCountdown = "showMenuCountdown"

    static let pauseCalls = "pauseCalls"
    static let pauseVideo = "pauseVideo"
    static let pauseFullscreen = "pauseFullscreen"
    static let pauseTyping = "pauseTyping"
    static let pauseFocusApps = "pauseFocusApps"
    static let focusApps = "focusApps"

    static let officeEnabled = "officeHoursEnabled"
    static let officeStart = "officeStartHour"
    static let officeEnd = "officeEndHour"
    static let officeDays = "officeDays"

    static let soundsOn = "soundsOn"
    static let startSound = "startSound"
    static let endSound = "endSound"
    static let soundTheme = "soundTheme"
    static let volume = "soundVolume"
    static let ambience = "ambience"
    static let sceneShort = "sceneShort"
    static let sceneLong = "sceneLong"
    static let eyeRoutine = "eyeRoutine"
    static let longRoutine = "longRoutine"
    static let strictBreaks = "strictBreaks"
}

enum Prefs {
    static let d = UserDefaults.standard

    static let systemSounds = ["Purr", "Glass", "Tink", "Pop", "Hero", "Submarine", "Blow", "Bottle", "Frog", "Morse", "Ping", "Sosumi"]

    static func register() {
        d.register(defaults: [
            K.shortInterval: 20,
            K.shortDuration: 20,
            K.longEnabled: true,
            K.longEvery: 3,
            K.longDuration: 5,
            K.headsUp: 20,
            K.idleCounts: true,
            K.menuCountdown: true,
            K.pauseCalls: true,
            K.pauseVideo: true,
            K.pauseFullscreen: false,
            K.pauseTyping: true,
            K.pauseFocusApps: true,
            K.focusApps: [String](),
            K.officeEnabled: false,
            K.officeStart: 9,
            K.officeEnd: 18,
            K.officeDays: "23456", // Calendar weekdays: 1 = Sunday … 7 = Saturday
            K.soundsOn: true,
            K.startSound: "Purr",
            K.endSound: "Glass",
            K.soundTheme: "ease",
            K.volume: 0.7,
            K.ambience: "rain",
            K.sceneShort: "midnight",
            K.sceneLong: "midnight",
            K.eyeRoutine: "look",
            K.strictBreaks: true,
            K.longRoutine: "desk",
        ])
    }

    /// EASE_FAST=1 turns minutes into seconds so the whole loop can be tried in under a minute.
    static let fast = ProcessInfo.processInfo.environment["EASE_FAST"] == "1"
    private static var minute: Int { fast ? 1 : 60 }

    static var shortIntervalSec: Int { max(1, d.integer(forKey: K.shortInterval)) * minute }
    static var shortDurationSec: Int { max(5, d.integer(forKey: K.shortDuration)) }
    static var longEnabled: Bool { d.bool(forKey: K.longEnabled) }
    static var longEvery: Int { max(2, d.integer(forKey: K.longEvery)) }
    static var longDurationSec: Int { max(1, d.integer(forKey: K.longDuration)) * minute }
    static var headsUpSec: Int { d.integer(forKey: K.headsUp) }
    static var idleCounts: Bool { d.bool(forKey: K.idleCounts) }
    static var menuCountdown: Bool { d.bool(forKey: K.menuCountdown) }

    static var pauseCalls: Bool { d.bool(forKey: K.pauseCalls) }
    static var pauseVideo: Bool { d.bool(forKey: K.pauseVideo) }
    static var pauseFullscreen: Bool { d.bool(forKey: K.pauseFullscreen) }
    static var pauseTyping: Bool { d.bool(forKey: K.pauseTyping) }
    static var pauseFocusApps: Bool { d.bool(forKey: K.pauseFocusApps) }
    static var focusApps: [String] {
        get { d.stringArray(forKey: K.focusApps) ?? [] }
        set { d.set(newValue, forKey: K.focusApps) }
    }

    static var officeEnabled: Bool { d.bool(forKey: K.officeEnabled) }
    static var officeStart: Int { d.integer(forKey: K.officeStart) }
    static var officeEnd: Int { d.integer(forKey: K.officeEnd) }
    static var officeDays: String { d.string(forKey: K.officeDays) ?? "" }

    static var soundsOn: Bool { d.bool(forKey: K.soundsOn) }
    static var startSound: String { d.string(forKey: K.startSound) ?? "" }
    static var endSound: String { d.string(forKey: K.endSound) ?? "" }
    static var soundTheme: String { d.string(forKey: K.soundTheme) ?? "ease" }
    static var volume: Double { d.double(forKey: K.volume) }
    static var ambience: String { d.string(forKey: K.ambience) ?? "off" }
    static var sceneShort: String { d.string(forKey: K.sceneShort) ?? "midnight" }
    static var sceneLong: String { d.string(forKey: K.sceneLong) ?? "midnight" }
    static var eyeRoutine: String { d.string(forKey: K.eyeRoutine) ?? "look" }
    static var strictBreaks: Bool { d.bool(forKey: K.strictBreaks) }
    static var longRoutine: String { d.string(forKey: K.longRoutine) ?? "desk" }

    static func isWithinOfficeHours(_ date: Date = Date()) -> Bool {
        let cal = Calendar.current
        guard officeDays.contains(String(cal.component(.weekday, from: date))) else { return false }
        let h = cal.component(.hour, from: date)
        return h >= officeStart && h < officeEnd
    }
}
