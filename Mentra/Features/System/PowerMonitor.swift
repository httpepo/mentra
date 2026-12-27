import Foundation
import IOKit.ps

@MainActor
final class PowerMonitor {
    private let overlays: OverlayCenter
    private var battery: BatterySnapshot?
    private var source: CFRunLoopSource?

    init(overlays: OverlayCenter) {
        self.overlays = overlays
    }

    func start() {
        guard source == nil, let battery = BatterySnapshot.readInternal() else { return }
        self.battery = battery
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let monitor = Unmanaged<PowerMonitor>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { monitor.powerSourcesChanged() }
        }, context)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        self.source = source
    }

    private func powerSourcesChanged() {
        guard let current = BatterySnapshot.readInternal() else { return }
        if let event = powerOverlay(previous: battery, current: current) {
            overlays.post(.power(event))
        }
        battery = current
    }
}
