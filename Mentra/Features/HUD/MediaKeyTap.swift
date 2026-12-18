import AppKit

/// Intercepts the media keys with a session event tap that runs on a thread of its own.
/// Every mouse click also reaches the tap as a system-defined event, so a tap serviced by a busy main
/// thread would stall clicks across the whole system. The thread does nothing else, and nothing on it
/// may call AppKit, which expects the main thread. Releasing the tap stops it.
final class MediaKeyTap {
    private let port: CFMachPort
    private let runLoop: CFRunLoop

    /// Starts the tap, or returns nil when macOS refuses it, as it does without Accessibility access.
    /// `handle` runs on the tap's thread for every media key press, repeat and release. It must return
    /// quickly: true swallows the event, so macOS neither acts on it nor shows its own HUD.
    init?(handle: @escaping @Sendable (MediaKeyEvent) -> Bool) {
        let context = TapContext(handle: handle)
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: CGEventMask(1) << systemDefined, callback: tapCallback,
            userInfo: Unmanaged.passUnretained(context).toOpaque()
        ) else { return nil }
        context.port = port

        // The thread's closure keeps the context alive for as long as callbacks can arrive.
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
    /// Decodes a media key from a tapped event by reading its fields, not through NSEvent. On the tap's
    /// thread, NSEvent runs a Caps Lock release through input-source code that stops the app when it is
    /// off the main thread.
    init?(cgEvent: CGEvent) {
        guard cgEvent.type.rawValue == systemDefined else { return nil }
        self.init(subtype: Int(cgEvent.getIntegerValueField(subtypeField)),
                  data1: Int(cgEvent.getIntegerValueField(data1Field)), flags: cgEvent.flags)
    }
}

/// NX_SYSDEFINED, the event type of media keys. `CGEventType` has no case for it.
private let systemDefined = UInt32(NSEvent.EventType.systemDefined.rawValue)

/// Where a system-defined event keeps the subtype and data1 that NSEvent reports. Apple documents
/// neither field. If a later macOS moves them, no event decodes as a media key, and macOS handles the
/// keys itself again.
private let subtypeField = CGEventField(rawValue: 83)!
private let data1Field = CGEventField(rawValue: 149)!

/// What the C callback needs, shared with the tap's thread. `port` is set before the thread starts and
/// `runLoop` before the thread signals that it has started. Both are only read after that.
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
