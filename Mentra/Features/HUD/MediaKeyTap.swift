import AppKit

final class MediaKeyTap {
    private let port: CFMachPort
    private let runLoop: CFRunLoop

    init?(handle: @escaping @Sendable (MediaKeyEvent) -> Bool) {
        let context = TapContext(handle: handle)
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: CGEventMask(1) << systemDefined, callback: tapCallback,
            userInfo: Unmanaged.passUnretained(context).toOpaque()
        ) else { return nil }
        context.port = port

        let started = DispatchSemaphore(value: 0)
        let thread = Thread {
            context.runLoop = CFRunLoopGetCurrent()
            CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
            started.signal()
            CFRunLoopRun()
        }
        thread.name = "Mentra media keys"
        thread.qualityOfService = .userInteractive
        thread.start()
        started.wait()
        self.port = port
        runLoop = context.runLoop!
    }

    deinit {
        CFMachPortInvalidate(port)
        CFRunLoopStop(runLoop)
    }
}

extension MediaKeyEvent {
    init?(cgEvent: CGEvent) {
        guard cgEvent.type.rawValue == systemDefined else { return nil }
        self.init(subtype: Int(cgEvent.getIntegerValueField(subtypeField)),
                  data1: Int(cgEvent.getIntegerValueField(data1Field)), flags: cgEvent.flags)
    }
}

private let systemDefined = UInt32(NSEvent.EventType.systemDefined.rawValue)

private let subtypeField = CGEventField(rawValue: 83)!
private let data1Field = CGEventField(rawValue: 149)!

private final class TapContext: @unchecked Sendable {
    let handle: @Sendable (MediaKeyEvent) -> Bool
    var port: CFMachPort?
    var runLoop: CFRunLoop?

    init(handle: @escaping @Sendable (MediaKeyEvent) -> Bool) {
        self.handle = handle
    }
}

private func tapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                         userInfo: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let context = Unmanaged<TapContext>.fromOpaque(userInfo).takeUnretainedValue()
    switch type {
    case .tapDisabledByTimeout, .tapDisabledByUserInput:
        if let port = context.port { CGEvent.tapEnable(tap: port, enable: true) }
    default:
        if let key = MediaKeyEvent(cgEvent: event), context.handle(key) { return nil }
    }
    return Unmanaged.passUnretained(event)
}
