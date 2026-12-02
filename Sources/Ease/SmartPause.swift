import AppKit
import CoreAudio
import CoreMediaIO
import IOKit.pwr_mgt

enum PauseReason: Equatable {
    case call(String?)
    case video
    case fullscreen
    case focusApp(String)
    case typing

    var label: String {
        switch self {
        case .call(let app): return app.map { "In a call · \($0)" } ?? "In a call"
        case .video: return "Video playing"
        case .fullscreen: return "Full-screen app"
        case .focusApp(let name): return "Focusing in \(name)"
        case .typing: return "Waiting for you to stop typing"
        }
    }
}

/// Detects when now is a bad moment for a break. Everything here reads public system state;
/// none of it needs extra permissions.
@MainActor
final class SmartPause {
    private let ownPID = ProcessInfo.processInfo.processIdentifier

    /// Seconds since any keyboard or mouse input.
    func idleSeconds() -> Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    func secondsSinceKeyDown() -> Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
    }

    func blockingReason(allowTypingDefer: Bool) -> PauseReason? {
        if Prefs.pauseCalls {
            if let app = microphoneUser() { return .call(app) }
            if cameraInUse() { return .call(nil) }
        }
        if Prefs.pauseVideo, videoPlaying() { return .video }
        if Prefs.pauseFocusApps, let front = NSWorkspace.shared.frontmostApplication,
           let id = front.bundleIdentifier, Prefs.focusApps.contains(id) {
            return .focusApp(front.localizedName ?? "a focus app")
        }
        if Prefs.pauseFullscreen, frontmostIsFullscreen() { return .fullscreen }
        if Prefs.pauseTyping, allowTypingDefer, secondsSinceKeyDown() < 2 { return .typing }
        return nil
    }

    /// Eyes probably on the screen even without input: a video or a call.
    func isWatchingScreen() -> Bool {
        videoPlaying() || cameraInUse() || microphoneUser() != nil
    }

    // MARK: Microphone

    /// Name of the app recording from a microphone, "" if one is but it can't be named, nil if none.
    func microphoneUser() -> String? {
        if #available(macOS 14.2, *) {
            for process in audioObjects(kAudioHardwarePropertyProcessObjectList) {
                guard uint32(process, kAudioProcessPropertyIsRunningInput) == 1 else { continue }
                let pid = pid_t(bitPattern: uint32(process, kAudioProcessPropertyPID) ?? 0)
                if pid == ownPID { continue }
                return NSRunningApplication(processIdentifier: pid)?.localizedName ?? ""
            }
            return nil
        }
        // Older macOS: fall back to "is any input device running".
        for device in audioObjects(kAudioHardwarePropertyDevices) {
            var streams = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                                                     mScope: kAudioDevicePropertyScopeInput,
                                                     mElement: kAudioObjectPropertyElementMain)
            var size: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(device, &streams, 0, nil, &size) == noErr, size > 0 else { continue }
            if uint32(device, kAudioDevicePropertyDeviceIsRunningSomewhere) == 1 { return "" }
        }
        return nil
    }

    private func audioObjects(_ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
        var addr = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    private func uint32(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        var addr = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(object, &addr, 0, nil, &size, &value) == noErr ? value : nil
    }

    // MARK: Camera

    func cameraInUse() -> Bool {
        var addr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr, size > 0 else { return false }
        var devices = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(system, &addr, 0, nil, size, &used, &devices) == noErr else { return false }

        for device in devices {
            var running = CMIOObjectPropertyAddress(
                mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
            var value: UInt32 = 0
            var got: UInt32 = 0
            if CMIOObjectGetPropertyData(device, &running, 0, nil, UInt32(MemoryLayout<UInt32>.size), &got, &value) == noErr,
               value != 0 {
                return true
            }
        }
        return false
    }

    // MARK: Video

    /// Processes that keep the display awake on purpose without playing video.
    private let keepAwakeTools: Set<String> = [
        "caffeinate", "Amphetamine", "Amphetamine Enhancer", "KeepingYouAwake", "Lungo", "Theine",
        "powerd", "coreaudiod", "Ease",
    ]

    /// Video players (browsers, QuickTime, IINA, Netflix…) hold a "keep the display awake" power assertion while playing.
    func videoPlaying() -> Bool {
        var unmanaged: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&unmanaged) == kIOReturnSuccess,
              let byPID = unmanaged?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return false }
        for (pid, assertions) in byPID where pid.int32Value != ownPID {
            let keepsDisplayOn = assertions.contains {
                let type = $0["AssertType"] as? String
                return type == "PreventUserIdleDisplaySleep" || type == "NoDisplaySleepAssertion"
            }
            guard keepsDisplayOn else { continue }
            if keepAwakeTools.contains(processName(pid.int32Value)) { continue }
            return true
        }
        return false
    }

    private func processName(_ pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: 256)
        proc_name(pid, &buffer, UInt32(buffer.count))
        return String(cString: buffer)
    }

    // MARK: Full screen

    func frontmostIsFullscreen() -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return false }
        let screenSizes = NSScreen.screens.map(\.frame.size)
        for window in windows {
            guard (window[kCGWindowOwnerPID as String] as? Int32) == front.processIdentifier,
                  (window[kCGWindowLayer as String] as? Int) == 0,
                  let boundsDict = window[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict) else { continue }
            if screenSizes.contains(bounds.size) { return true }
        }
        return false
    }
}
