import AppKit
import AVFoundation
import CoreAudio
import CoreLocation
import EventKit
import MusicKit

extension Permission {
    static let macControl = Permission(
        MacControl.hasDialog ? "Accessibility" : "System & App Protection Override", page: "Privacy_Accessibility",
        steps: "In System Settings, click +, choose Mentra, then click Override System Protections. "
            + "The Choose Apps option is not enough.",
        status: .quick { MacControl.isAllowed ? .allowed : MacControl.hasDialog ? .notAsked : .denied },
        ask: { AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary) })

    static let camera = Permission("Camera", page: "Privacy_Camera", status: .quick {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: .allowed
        case .notDetermined: .notAsked
        case .denied, .restricted: .denied
        @unknown default: .denied
        }
    }, ask: { _ = await AVCaptureDevice.requestAccess(for: .video) })

    static let location = Permission(
        "Location Services", page: "Privacy_LocationServices",
        steps: "In System Settings, turn on Location Services and Mentra.",
        status: .quick { LocationAccess.shared.status }, ask: { await LocationAccess.shared.ask() })

    static let calendars = Permission(
        "Calendars", page: "Privacy_Calendars", steps: "In System Settings, give Mentra Full Calendar access.",
        status: .slow { PermissionStatus(EKEventStore.authorizationStatus(for: .event)) },
        ask: { _ = try? await EKEventStore().requestFullAccessToEvents() })

    static let reminders = Permission(
        "Reminders", page: "Privacy_Reminders",
        status: .slow { PermissionStatus(EKEventStore.authorizationStatus(for: .reminder)) },
        ask: { _ = try? await EKEventStore().requestFullAccessToReminders() })

    static let appleMusic = Permission("Media & Apple Music", page: "Privacy_Media", status: .quick {
        switch MusicAuthorization.currentStatus {
        case .authorized: .allowed
        case .notDetermined: .notAsked
        case .denied, .restricted: .denied
        @unknown default: .denied
        }
    }, ask: { _ = await MusicAuthorization.request() })

    static let systemAudio = Permission(
        "System Audio Recording", page: "Privacy_AudioCapture",
        steps: "In System Settings, turn on Mentra under System Audio Recording Only.",
        status: .quick { SystemAudioAccess.status }, ask: { await SystemAudioAccess.ask() })

    static let clipboard = Permission(
        "Paste from Other Apps", page: "Privacy_Pasteboard", steps: "In System Settings, choose Allow for Mentra.",
        status: .quick { ClipboardAccess.isRefused ? .denied : .allowed }, ask: {})
}

private extension PermissionStatus {
    init(_ status: EKAuthorizationStatus) {
        switch status {
        case .fullAccess: self = .allowed
        case .notDetermined, .writeOnly: self = .notAsked
        case .denied, .restricted: self = .denied
        @unknown default: self = .denied
        }
    }
}

private enum MacControl {
    static var hasDialog: Bool {
        if #available(macOS 27.3, *) { false } else { true }
    }

    static var isAllowed: Bool {
        guard #available(macOS 27.3, *) else { return AXIsProcessTrusted() }
        return AXIsProcessTrustedWithOptions(
            [kAXTrustedCheckOptionTargetBundleIdentifier: kAXTrustedCheckTargetAllApplications] as CFDictionary)
    }
}

@MainActor
private final class LocationAccess: NSObject, CLLocationManagerDelegate {
    static let shared = LocationAccess()

    private let manager = CLLocationManager()
    private var hasAnswered = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    override init() {
        super.init()
        manager.delegate = self
    }

    var status: PermissionStatus {
        guard hasAnswered else { return .notAsked }
        return switch manager.authorizationStatus {
        case .authorizedAlways: .allowed
        case .notDetermined: .notAsked
        case .denied, .restricted: .denied
        @unknown default: .denied
        }
    }

    func ask() async {
        guard status == .notAsked else { return }
        await withCheckedContinuation { continuation in
            waiting.append(continuation)
            manager.requestWhenInUseAuthorization()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            hasAnswered = true
            if status != .notAsked {
                let answered = waiting
                waiting = []
                answered.forEach { $0.resume() }
            }
            Permissions.shared.refresh()
        }
    }
}

private enum SystemAudioAccess {
    private typealias Preflight = @convention(c) (CFString, CFDictionary?) -> Int32

    private static let preflight: Preflight? = dlopen("/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC", RTLD_LAZY)
        .flatMap { dlsym($0, "TCCAccessPreflight") }
        .map { unsafeBitCast($0, to: Preflight.self) }

    static var status: PermissionStatus {
        switch preflight?("kTCCServiceAudioCapture" as CFString, nil) {
        case 1: .denied
        case 2: .notAsked
        default: .allowed
        }
    }

    static func ask() async {
        guard status == .notAsked else { return }
        await Task.detached(priority: .userInitiated) {
            let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
            description.isPrivate = true
            var tap = AudioObjectID(kAudioObjectUnknown)
            if AudioHardwareCreateProcessTap(description, &tap) == noErr { AudioHardwareDestroyProcessTap(tap) }
        }.value
        let deadline = ContinuousClock.now + .seconds(300)
        while status == .notAsked, .now < deadline { try? await Task.sleep(for: .seconds(1)) }
    }
}

@MainActor
enum ClipboardAccess {
    static var isRefused = false {
        didSet { if isRefused != oldValue { Permissions.shared.refresh() } }
    }
}
