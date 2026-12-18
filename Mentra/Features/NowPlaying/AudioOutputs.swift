import CoreAudio
import Observation

struct OutputDevice: Identifiable, Equatable {
    let id: AudioDeviceID
    let name: String
    let transport: UInt32

    var symbolName: String {
        switch transport {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: "headphones"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: "tv"
        case kAudioDeviceTransportTypeUSB, kAudioDeviceTransportTypeThunderbolt, kAudioDeviceTransportTypeFireWire: "hifispeaker"
        default: "speaker.wave.2"
        }
    }
}

/// The output devices the system can play through, and which one it uses. AirPlay devices are left out.
@MainActor
@Observable
final class AudioOutputs {
    private(set) var devices: [OutputDevice] = []
    private(set) var currentID: AudioDeviceID?

    var current: OutputDevice? { devices.first { $0.id == currentID } }

    func start() {
        for selector in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice] {
            var address = AudioObjectPropertyAddress(selector)
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
        refresh()
    }

    func select(_ id: AudioDeviceID) {
        var id = id
        var address = AudioObjectPropertyAddress(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                   UInt32(MemoryLayout<AudioDeviceID>.size), &id)
    }

    private func refresh() {
        let system = AudioObjectID(kAudioObjectSystemObject)
        let devices = system.deviceIDs.compactMap { id -> OutputDevice? in
            let transport = id.uint32(kAudioDevicePropertyTransportType) ?? 0
            guard transport != kAudioDeviceTransportTypeAirPlay,
                  id.uint32(kAudioDevicePropertyDeviceCanBeDefaultDevice, scope: kAudioObjectPropertyScopeOutput) == 1,
                  id.uint32(kAudioDevicePropertyIsHidden) != 1,
                  let name = id.name else { return nil }
            return OutputDevice(id: id, name: name, transport: transport)
        }
        let currentID = system.uint32(kAudioHardwarePropertyDefaultOutputDevice)
        if devices != self.devices { self.devices = devices }
        if currentID != self.currentID { self.currentID = currentID }
    }
}

private extension AudioObjectID {
    func uint32(_ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32? {
        var address = AudioObjectPropertyAddress(selector, scope: scope)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(self, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    var deviceIDs: [AudioDeviceID] {
        var address = AudioObjectPropertyAddress(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(self, &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(self, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return Array(ids.prefix(Int(size) / MemoryLayout<AudioDeviceID>.size))
    }

    var name: String? {
        var address = AudioObjectPropertyAddress(kAudioObjectPropertyName)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &name) { AudioObjectGetPropertyData(self, &address, 0, nil, &size, $0) }
        guard status == noErr else { return nil }
        return name?.takeRetainedValue() as String?
    }
}

private extension AudioObjectPropertyAddress {
    init(_ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) {
        self.init(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
}
