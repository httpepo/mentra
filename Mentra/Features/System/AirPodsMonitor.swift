import CoreAudio
import Foundation
import IOBluetooth

@MainActor
final class AirPodsMonitor: NSObject {
    private let overlays: OverlayCenter
    private var connectNotification: IOBluetoothUserNotification?
    private var connectNotificationsLiveAt = Date.distantFuture
    private var lastShown: [String: Date] = [:]

    init(overlays: OverlayCenter) {
        self.overlays = overlays
    }

    func start() {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.defaultOutputChanged() }
        }
    }

    private func defaultOutputChanged() {
        guard let output = AudioOutput.current(), output.isBluetooth else { return }
        listenForConnections()
        show(address: BluetoothAddress(in: output.uid), name: output.name)
    }

    private func listenForConnections() {
        guard connectNotification == nil else { return }
        connectNotificationsLiveAt = Date().addingTimeInterval(2)
        connectNotification = IOBluetoothDevice.register(forConnectNotifications: self,
                                                         selector: #selector(deviceConnected(_:device:)))
    }

    @objc private func deviceConnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        guard Date() >= connectNotificationsLiveAt,
              device.deviceClassMajor == BluetoothDeviceClassMajor(kBluetoothDeviceClassMajorAudio),
              let name = device.name else { return }
        show(address: device.addressString.flatMap { BluetoothAddress(in: $0) }, name: name)
    }

    private func show(address: BluetoothAddress?, name: String) {
        let key = address?.hex ?? name
        if let last = lastShown[key], Date().timeIntervalSince(last) < 10 { return }
        lastShown[key] = Date()
        Task { await present(address: address, name: name) }
    }

    private func present(address: BluetoothAddress?, name: String) async {
        let start = ContinuousClock.now
        var event = headphones(address: address, name: name)
        while !event.battery.isKnown, ContinuousClock.now - start < .seconds(1) {
            try? await Task.sleep(for: .milliseconds(250))
            event = headphones(address: address, name: name)
        }
        let shown = event
        overlays.post(.airPods(shown))
        while !event.battery.isKnown, ContinuousClock.now - start < .seconds(6) {
            try? await Task.sleep(for: .milliseconds(500))
            event = headphones(address: address, name: name)
            if event.battery.isKnown, overlays.current == .airPods(shown) {
                overlays.post(.airPods(event))
            }
        }
    }

    private func headphones(address: BluetoothAddress?, name: String) -> AirPodsEvent {
        let device = pairedDevice(address: address, name: name)
        return AirPodsEvent(
            name: name,
            model: HeadphoneModel(vendorID: device?.integer("vendorID"), productID: device?.integer("productID"), name: name),
            battery: HeadphoneBattery(left: device?.integer("batteryPercentLeft"),
                                      right: device?.integer("batteryPercentRight"),
                                      chargingCase: device?.integer("batteryPercentCase"),
                                      single: device?.integer("batteryPercentSingle"))
        )
    }

    private func pairedDevice(address: BluetoothAddress?, name: String) -> IOBluetoothDevice? {
        let devices = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
        if let address,
           let device = devices.first(where: { $0.addressString.flatMap { BluetoothAddress(in: $0) } == address }) {
            return device
        }
        return devices.first { $0.name == name }
    }
}

private extension IOBluetoothDevice {
    func integer(_ key: String) -> Int? {
        guard responds(to: NSSelectorFromString(key)) else { return nil }
        return (value(forKey: key) as? NSNumber)?.intValue
    }
}

private struct AudioOutput {
    var name: String
    var uid: String
    var isBluetooth: Bool

    static func current() -> AudioOutput? {
        guard let device = uint32(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice),
              let transport = uint32(device, kAudioDevicePropertyTransportType),
              let name = string(device, kAudioObjectPropertyName),
              let uid = string(device, kAudioDevicePropertyDeviceUID) else { return nil }
        return AudioOutput(name: name, uid: uid,
                           isBluetooth: [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE].contains(transport))
    }

    private static func uint32(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0) }
        return status == noErr ? value?.takeRetainedValue() as String? : nil
    }
}
