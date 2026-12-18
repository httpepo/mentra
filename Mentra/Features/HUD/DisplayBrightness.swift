import CoreGraphics
import Foundation

/// Display brightness through the private DisplayServices framework, loaded at runtime.
/// Every call fails softly, returning nil or false, when the framework or its functions are missing or
/// the display has no brightness control, as with most external displays. Safe to call from any thread.
enum DisplayBrightness {
    /// The display the brightness keys control: the built-in one, else the main display.
    static var keyDisplay: CGDirectDisplayID {
        var displays = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        CGGetActiveDisplayList(UInt32(displays.count), &displays, &count)
        return displays.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 } ?? CGMainDisplayID()
    }

    static func level(of display: CGDirectDisplayID) -> Float? {
        guard let functions else { return nil }
        var level: Float = 0
        return functions.get(display, &level) == 0 ? level : nil
    }

    @discardableResult
    static func setLevel(_ level: Float, of display: CGDirectDisplayID) -> Bool {
        functions?.set(display, min(max(level, 0), 1)) == 0
    }

    private typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightness = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let functions: (get: GetBrightness, set: SetBrightness)? = {
        guard let framework = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY),
              let get = dlsym(framework, "DisplayServicesGetBrightness"),
              let set = dlsym(framework, "DisplayServicesSetBrightness") else { return nil }
        return (unsafeBitCast(get, to: GetBrightness.self), unsafeBitCast(set, to: SetBrightness.self))
    }()
}
