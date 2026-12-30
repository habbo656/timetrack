import CoreAudio
import Foundation
import TimetrackCore

/// Polls whether Microsoft Teams uses the microphone and passes it to the core (docs/adr/0014). Core Audio tells this for
/// every process, without any permission and also in App Sandbox; no sound is read.
@MainActor
final class CallMonitor {
    /// The gap between two meetings can be short.
    static let pollInterval: TimeInterval = 5

    private let isMicrophoneInUse: () -> Bool?
    private let send: ((ProjectBook) -> Void) -> Void
    private var timer: Timer?
    /// During a call, macOS must not slow down the polling of an app in the background (App Nap).
    private var activity: NSObjectProtocol?

    /// `isMicrophoneInUse` returns `nil` when it cannot tell; `send` passes an event to the core and handles its outcome.
    init(isMicrophoneInUse: @escaping () -> Bool? = TeamsMicrophone.isInUse, send: @escaping ((ProjectBook) -> Void) -> Void) {
        self.isMicrophoneInUse = isMicrophoneInUse
        self.send = send
    }

    /// Switched off, a meeting being tracked ends now.
    func setRunning(_ isRunning: Bool) {
        guard isRunning != (timer != nil) else { return }
        if isRunning {
            timer = Timer.scheduledTimer(withTimeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.poll() }
            }
            poll()
        } else {
            timer?.invalidate()
            timer = nil
            report(isActive: false)
        }
    }

    func poll() {
        guard let isActive = isMicrophoneInUse() else { return }
        report(isActive: isActive)
    }

    private func report(isActive: Bool) {
        if isActive, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Tracking a meeting")
        } else if !isActive, let activity {
            ProcessInfo.processInfo.endActivity(activity)
            self.activity = nil
        }
        send { $0.callObserved(isActive: isActive, placeholder: MeetingQuestion.placeholder) }
    }
}

enum TeamsMicrophone {
    /// The audio is recorded by a helper, `com.microsoft.teams2.modulehost`.
    private static let bundleID = "com.microsoft.teams2"

    /// `nil` when Core Audio does not answer.
    static func isInUse() -> Bool? {
        guard let processes = audioProcesses() else { return nil }
        return processes.contains { bundleID(of: $0)?.hasPrefix(bundleID) == true && isRecording($0) }
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    private static func audioProcesses() -> [AudioObjectID]? {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = address(kAudioHardwarePropertyProcessObjectList), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return nil }
        guard size > 0 else { return [] }
        var processes = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &processes) == noErr else { return nil }
        // Processes may have ended in between.
        return Array(processes.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    private static func bundleID(of process: AudioObjectID) -> String? {
        var address = address(kAudioProcessPropertyBundleID), size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var value: Unmanaged<CFString>?
        guard AudioObjectGetPropertyData(process, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    private static func isRecording(_ process: AudioObjectID) -> Bool {
        var address = address(kAudioProcessPropertyIsRunningInput), size = UInt32(MemoryLayout<UInt32>.size), value: UInt32 = 0
        return AudioObjectGetPropertyData(process, &address, 0, nil, &size, &value) == noErr && value != 0
    }
}
