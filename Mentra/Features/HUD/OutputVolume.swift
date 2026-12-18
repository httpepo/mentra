import AudioToolbox
import CoreAudio
import Foundation

/// The default output device's volume and mute, through CoreAudio. Safe to call from any thread.
enum OutputVolume {
    static func defaultDevice() -> AudioDeviceID? {
        var device = AudioDeviceID(kAudioObjectUnknown)
        guard read(AudioObjectID(kAudioObjectSystemObject), defaultDeviceAddress, into: &device),
              device != kAudioObjectUnknown else { return nil }
        return device
    }

    /// The device's level and mute, or nil when it has no volume to read. A device without a mute control reads as unmuted.
    static func state(of device: AudioDeviceID) -> VolumeState? {
        var level: Float32 = 0
        guard read(device, volumeAddress, into: &level) else { return nil }
        var muted: UInt32 = 0
        return VolumeState(level: level, isMuted: read(device, muteAddress, into: &muted) && muted != 0)
    }

    /// False for outputs whose volume only the other end controls, such as many HDMI and USB devices.
    static func canSetLevel(of device: AudioDeviceID) -> Bool { isSettable(device, volumeAddress) }

    static func canMute(_ device: AudioDeviceID) -> Bool { isSettable(device, muteAddress) }

    static func setLevel(_ level: Float, of device: AudioDeviceID) -> Bool {
        var value = Float32(min(max(level, 0), 1))
        return write(device, volumeAddress, &value)
    }

    static func setMuted(_ muted: Bool, on device: AudioDeviceID) -> Bool {
        var value: UInt32 = muted ? 1 : 0
        return write(device, muteAddress, &value)
    }

    static let defaultDeviceAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    static let volumeAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    static let muteAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)

    private static func read<Value: BitwiseCopyable>(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress, into value: inout Value) -> Bool {
        var address = address
        var size = UInt32(MemoryLayout<Value>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr
    }

    private static func write<Value: BitwiseCopyable>(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress, _ value: inout Value) -> Bool {
        var address = address
        return AudioObjectSetPropertyData(object, &address, 0, nil, UInt32(MemoryLayout<Value>.size), &value) == noErr
    }

    private static func isSettable(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress) -> Bool {
        var address = address
        var settable: DarwinBoolean = false
        return AudioObjectHasProperty(object, &address)
            && AudioObjectIsPropertySettable(object, &address, &settable) == noErr && settable.boolValue
    }
}

/// Reports, on the main queue, when the default output device changes and when its volume or mute changes.
/// Its volume listeners follow the default device.
@MainActor
final class OutputVolumeObserver {
    enum Change {
        case device, volume
    }

    private let onChange: (Change) -> Void
    private var device: AudioDeviceID?
    // CoreAudio removes a listener by block identity, so each block is created once and kept.
    private lazy var deviceListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
        MainActor.assumeIsolated { self?.followDefaultDevice() }
    }
    private lazy var volumeListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
        MainActor.assumeIsolated { self?.onChange(.volume) }
    }

    init(onChange: @escaping (Change) -> Void) {
        self.onChange = onChange
        var address = OutputVolume.defaultDeviceAddress
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, deviceListener)
        attach(to: OutputVolume.defaultDevice())
    }

    private func followDefaultDevice() {
        let current = OutputVolume.defaultDevice()
        guard current != device else { return }
        attach(to: current)
        onChange(.device)
    }

    private func attach(to newDevice: AudioDeviceID?) {
        for var address in [OutputVolume.volumeAddress, OutputVolume.muteAddress] {
            if let device { AudioObjectRemovePropertyListenerBlock(device, &address, .main, volumeListener) }
            if let newDevice { AudioObjectAddPropertyListenerBlock(newDevice, &address, .main, volumeListener) }
        }
        device = newDevice
    }
}
