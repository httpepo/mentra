// Lists on-screen facts about windows for mentra-verify, without screen-recording access for the pixels.
// Usage: swift windows.swift pid <pid>      every window of one process
//        swift windows.swift owner <name>   on-screen windows of a named owner, such as SecurityAgent
// One line per window: id, role (island = Mentra's panel level), onscreen, display, frame in points
// (top-left origin of the main display), owner, pid and title.
import CoreGraphics
import Foundation

let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.count == 2, ["pid", "owner"].contains(arguments[0]) else {
    FileHandle.standardError.write(Data("usage: windows.swift pid <pid> | owner <name>\n".utf8))
    exit(2)
}
let (mode, value) = (arguments[0], arguments[1])

/// IslandPanel's level: mainMenu + 3, above the menu bar and below pop-up menus.
let islandLevel = Int(CGWindowLevelForKey(.mainMenuWindow)) + 3
let desktopLevel = Int(CGWindowLevelForKey(.desktopWindow))
let roles = [islandLevel: "island", 0: "window", desktopLevel - 2: "island", desktopLevel - 3: "window", desktopLevel - 4: "card"]

var displayCount: UInt32 = 0
CGGetActiveDisplayList(0, nil, &displayCount)
var displays = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
CGGetActiveDisplayList(displayCount, &displays, &displayCount)

/// The display that holds the window's top-center point.
func displayName(of frame: CGRect) -> String {
    let top = CGPoint(x: frame.midX, y: frame.minY + 1)
    guard let id = displays.first(where: { CGDisplayBounds($0).contains(top) }) else { return "none" }
    return CGDisplayIsBuiltin(id) != 0 ? "builtin" : "external-\(id)"
}

func frame(of window: [String: Any]) -> CGRect {
    (window[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } ?? .zero
}

let frontToBack = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []

func isCoveredByDesktopPicture(_ window: [String: Any]) -> Bool {
    let id = window[kCGWindowNumber as String] as? Int
    return frontToBack.prefix { $0[kCGWindowNumber as String] as? Int != id }.contains { front in
        ["WindowManager", "Dock"].contains(front[kCGWindowOwnerName as String] as? String ?? "")
            && (front[kCGWindowLayer as String] as? Int ?? 0) <= desktopLevel
            && front[kCGWindowAlpha as String] as? Double == 1
            && frame(of: front).contains(frame(of: window))
    }
}

let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)

func windowServer<T>(_ name: String, as type: T.Type) -> T? {
    dlsym(skyLight, name).map { unsafeBitCast($0, to: type) }
}

func desktops(holding window: Int) -> String {
    guard let connection = windowServer("SLSMainConnectionID", as: (@convention(c) () -> Int32).self)?(),
          let copyDisplays = windowServer("SLSCopyManagedDisplaySpaces", as: (@convention(c) (Int32) -> Unmanaged<CFArray>?).self),
          let copySpaces = windowServer("SLSCopySpacesForWindows", as: (@convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?).self),
          let displays = copyDisplays(connection)?.takeRetainedValue() as? [[String: Any]] else { return "unknown" }
    let desktops = displays.flatMap { $0["Spaces"] as? [[String: Any]] ?? [] }.compactMap { $0["id64"] as? NSNumber }
    let spaces = copySpaces(connection, 0xFFFF, [NSNumber(value: window)] as CFArray)?.takeRetainedValue() as? [NSNumber] ?? []
    return String(Set(spaces).intersection(desktops).count)
}

let windows = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
for window in windows {
    let owner = window[kCGWindowOwnerName as String] as? String ?? ""
    let pid = window[kCGWindowOwnerPID as String] as? Int ?? 0
    let onscreen = window[kCGWindowIsOnscreen as String] as? Bool ?? false
    switch mode {
    case "pid": guard String(pid) == value else { continue }
    default: guard owner == value, onscreen else { continue }
    }
    let frame = frame(of: window)
    let layer = window[kCGWindowLayer as String] as? Int ?? 0
    let isKeySink = roles[layer] == "island" && frame.width <= 1
    let role = isKeySink ? "keySink" : roles[layer] ?? "layer\(layer)"
    let id = window[kCGWindowNumber as String] as? Int ?? 0
    let title = window[kCGWindowName as String] as? String ?? ""
    print("id=\(id) role=\(role) onscreen=\(onscreen ? 1 : 0) display=\(displayName(of: frame)) "
        + "x=\(Int(frame.minX)) y=\(Int(frame.minY)) w=\(Int(frame.width)) h=\(Int(frame.height)) "
        + "hidden=\(isCoveredByDesktopPicture(window) ? 1 : 0) desktops=\(desktops(holding: id)) owner=\(owner) pid=\(pid) title=\(title)")
}
