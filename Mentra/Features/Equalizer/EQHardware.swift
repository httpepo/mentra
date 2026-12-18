import AppKit
import CoreAudio
import Darwin

/// Reads Core Audio's hardware objects. Every read returns nil or empty when the property is missing.
enum HAL {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    static func address(_ selector: AudioObjectPropertySelector,
                        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func uint32(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                       _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32? {
        var address = address(selector, scope)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    static func double(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> Double? {
        var address = address(selector)
        var value: Double = 0
        var size = UInt32(MemoryLayout<Double>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0) }
        return status == noErr ? value?.takeRetainedValue() as String? : nil
    }

    static func objects(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [AudioObjectID] {
        var address = address(selector, scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &objects) == noErr else { return [] }
        return Array(objects.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    /// The channel count of each buffer the device's IO proc sees in `scope`, in order.
    static func bufferChannels(_ device: AudioObjectID, _ scope: AudioObjectPropertyScope) -> [Int] {
        var address = address(kAudioDevicePropertyStreamConfiguration, scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        let list = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { list.deallocate() }
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, list) == noErr else { return [] }
        return UnsafeMutableAudioBufferListPointer(list.assumingMemoryBound(to: AudioBufferList.self))
            .map { Int($0.mNumberChannels) }
    }

    /// The stream format of a stream, or the current format of a tap.
    static func format(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> AudioStreamBasicDescription? {
        var address = address(selector)
        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &format) == noErr ? format : nil
    }

    static func pid(ofProcess object: AudioObjectID) -> pid_t? {
        var address = address(kAudioProcessPropertyPID)
        var pid: pid_t = 0
        var size = UInt32(MemoryLayout<pid_t>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &pid) == noErr ? pid : nil
    }

    /// `status` as Core Audio's four-character code when it is one, else as a number.
    static func describe(_ status: OSStatus) -> String {
        let bytes = withUnsafeBytes(of: UInt32(bitPattern: status).bigEndian, Array.init)
        guard bytes.allSatisfy({ (0x20...0x7e).contains($0) }) else { return "error \(status)" }
        return "'\(String(decoding: bytes, as: UTF8.self))'"
    }
}

/// Calls `handler` on the main queue whenever a Core Audio property changes, until cancelled or released.
final class HALListener {
    private let object: AudioObjectID
    private var address: AudioObjectPropertyAddress
    private let block: AudioObjectPropertyListenerBlock
    private var isListening: Bool

    init(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, handler: @escaping @MainActor () -> Void) {
        self.object = object
        address = HAL.address(selector)
        block = { _, _ in MainActor.assumeIsolated { handler() } }
        isListening = AudioObjectAddPropertyListenerBlock(object, &address, .main, block) == noErr
    }

    func cancel() {
        guard isListening else { return }
        isListening = false
        AudioObjectRemovePropertyListenerBlock(object, &address, .main, block)
    }

    deinit {
        cancel()
    }
}

extension EQOutput {
    /// The system's default output device, or nil when there is none.
    static func current() -> EQOutput? {
        guard let id = HAL.uint32(HAL.system, kAudioHardwarePropertyDefaultOutputDevice), id != kAudioObjectUnknown,
              let uid = HAL.string(id, kAudioDevicePropertyDeviceUID),
              let sampleRate = HAL.double(id, kAudioDevicePropertyNominalSampleRate), sampleRate > 0 else { return nil }
        let outputChannels = HAL.bufferChannels(id, kAudioObjectPropertyScopeOutput).reduce(0, +)
        guard outputChannels > 0 else { return nil }
        let transport = HAL.uint32(id, kAudioDevicePropertyTransportType) ?? 0
        let isAggregate = transport == kAudioDeviceTransportTypeAggregate
            || transport == kAudioDeviceTransportTypeAutoAggregate
            || HAL.uint32(id, kAudioObjectPropertyClass) == kAudioAggregateDeviceClassID
        let (left, right) = stereoPair(of: id, outputChannels: outputChannels)
        return EQOutput(id: id, uid: uid, name: HAL.string(id, kAudioObjectPropertyName) ?? uid, transport: transport,
                        isAggregate: isAggregate, sampleRate: sampleRate, left: left, right: right,
                        inputBufferCount: HAL.bufferChannels(id, kAudioObjectPropertyScopeInput).count)
    }

    /// The device's preferred stereo pair as 0-based channels: 1 and 2 unless the device says otherwise.
    private static func stereoPair(of device: AudioDeviceID, outputChannels: Int) -> (Int, Int) {
        guard outputChannels > 1 else { return (0, 0) }
        var address = HAL.address(kAudioDevicePropertyPreferredChannelsForStereo, kAudioObjectPropertyScopeOutput)
        var pair: (UInt32, UInt32) = (1, 2)
        var size = UInt32(MemoryLayout<(UInt32, UInt32)>.size)
        _ = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &pair)
        let channels = 1...UInt32(outputChannels)
        guard channels.contains(pair.0), channels.contains(pair.1), pair.0 != pair.1 else { return (0, 1) }
        return (Int(pair.0) - 1, Int(pair.1) - 1)
    }
}

/// Which audio processes belong to an app.
enum AppAudio {
    /// The process objects that play an app's sound: its own processes, their descendants (browsers and
    /// Electron apps play through child helpers), and services the app is responsible for (Safari plays through
    /// com.apple.WebKit.GPU, a child of launchd). Mentra's own process never counts.
    static func processes(ofApp bundleID: String) -> [AudioObjectID] {
        let roots = Set(NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).map(\.processIdentifier))
        guard !roots.isEmpty else { return [] }
        let own = getpid()
        return HAL.objects(HAL.system, kAudioHardwarePropertyProcessObjectList)
            .filter { object in
                guard let pid = HAL.pid(ofProcess: object), pid != own else { return false }
                return belongs(pid, to: roots)
            }
            .sorted()
    }

    private static func belongs(_ pid: pid_t, to roots: Set<pid_t>) -> Bool {
        var current = pid
        for _ in 0..<16 {
            if roots.contains(current) { return true }
            guard let parent = parent(of: current), parent > 1, parent != current else { break }
            current = parent
        }
        return responsible(for: pid).map(roots.contains) ?? false
    }

    private static func parent(of pid: pid_t) -> pid_t? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size ? pid_t(info.pbi_ppid) : nil
    }

    private typealias ResponsiblePID = @convention(c) (pid_t) -> pid_t

    /// The process macOS holds responsible for `pid`, through a libSystem call that has no public header.
    /// Nil when the call is missing or has no answer.
    private static let responsiblePID: ResponsiblePID? = dlopen(nil, RTLD_LAZY)
        .flatMap { dlsym($0, "responsibility_get_pid_responsible_for_pid") }
        .map { unsafeBitCast($0, to: ResponsiblePID.self) }

    private static func responsible(for pid: pid_t) -> pid_t? {
        guard let responsiblePID else { return nil }
        let owner = responsiblePID(pid)
        return owner > 0 && owner != pid ? owner : nil
    }
}

extension CapturePermission {
    private typealias Preflight = @convention(c) (CFString, CFDictionary?) -> Int32

    /// TCC's private preflight call, which answers without showing a prompt.
    private static let preflight: Preflight? = dlopen("/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC", RTLD_LAZY)
        .flatMap { dlsym($0, "TCCAccessPreflight") }
        .map { unsafeBitCast($0, to: Preflight.self) }

    /// Whether Mentra may capture app audio, read without prompting.
    static func current() -> CapturePermission {
        switch preflight?("kTCCServiceAudioCapture" as CFString, nil) {
        case 0: .authorized
        case 1: .denied
        case 2: .undetermined
        default: .unknown
        }
    }

    /// System Settings at Privacy & Security, System Audio Recording.
    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AudioCapture")!
}
