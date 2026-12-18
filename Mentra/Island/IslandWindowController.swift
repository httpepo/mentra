import AppKit
import SwiftUI

/// Places one island window on one screen and decides, from the pointer position, whether the island
/// is hovered and whether the window should take mouse events at all. Outside the island's current
/// shape the window ignores the mouse, so clicks reach the menu bar and apps underneath.
@MainActor
final class IslandWindowController {
    let displayID: CGDirectDisplayID
    let model: IslandModel
    private let panel = IslandPanel()
    private var screenFrame: CGRect = .zero
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private var swipe = SwipeTracker()
    private var isHiddenForFullscreen = false

    init(screen: NSScreen, hub: Hub) {
        displayID = screen.displayID
        model = IslandModel(hub: hub, metrics: NotchMetrics(screen: screen))
        let host = IslandHostingView(rootView: IslandView(model: model))
        host.sizingOptions = []
        panel.contentView = host
        place(on: screen)
        panel.orderFrontRegardless()
        startTracking()
        updateFullscreen()
    }

    /// Re-reads geometry and window preferences. Safe to call any time.
    func place(on screen: NSScreen) {
        let metrics = NotchMetrics(screen: screen,
                                   widthAdjust: Prefs.get(Prefs.notchWidthAdjust),
                                   heightAdjust: Prefs.get(Prefs.notchHeightAdjust))
        if metrics != model.metrics { model.metrics = metrics }
        screenFrame = screen.frame
        let canvas = model.metrics.canvas
        panel.setFrame(NSRect(x: screen.frame.midX - canvas.width / 2, y: screen.frame.maxY - canvas.height,
                              width: canvas.width, height: canvas.height), display: true)
        panel.sharingType = Prefs.get(Prefs.hideFromScreenCapture) ? .none : .readOnly
        updateFullscreen()
    }

    func close() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers.removeAll()
        panel.orderOut(nil)
    }

    // MARK: Pointer

    /// The island's current shape in screen coordinates, extended above the screen edge so the very
    /// top row of pixels counts. The closed notch gets a forgiving margin.
    private var interactiveRect: CGRect {
        let body = model.metrics.size(for: model.islandSize)
        var rect = CGRect(x: screenFrame.midX - body.width / 2, y: screenFrame.maxY - body.height,
                          width: body.width, height: body.height + 8)
        if model.islandSize == .notch { rect = rect.insetBy(dx: -10, dy: -6) }
        return rect
    }

    private func startTracking() {
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        add(NSEvent.addGlobalMonitorForEvents(matching: moves) { [weak self] _ in
            MainActor.assumeIsolated { self?.pointerMoved() }
        })
        add(NSEvent.addLocalMonitorForEvents(matching: moves) { [weak self] event in
            MainActor.assumeIsolated { self?.pointerMoved() }
            return event
        })
        add(NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.clickedElsewhere() }
        })
        add(NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            MainActor.assumeIsolated { self?.scrolled(event) }
            return event
        })

        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateFullscreen()
                // The Space switch animates for about half a second; look again once it settles.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self?.updateFullscreen() }
            }
        })
    }

    private func add(_ monitor: Any?) {
        if let monitor { monitors.append(monitor) }
    }

    private func pointerMoved() {
        guard !isHiddenForFullscreen else { return }
        let inside = interactiveRect.contains(NSEvent.mouseLocation)
        if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }
        model.hoverChanged(inside)
    }

    private func clickedElsewhere() {
        guard model.isExpanded, !interactiveRect.contains(NSEvent.mouseLocation) else { return }
        model.collapse()
    }

    /// A sideways swipe changes page on the open island, and skips tracks on the compact music island.
    private func scrolled(_ event: NSEvent) {
        guard event.window === panel, let step = swipe.feed(event) else { return }
        switch model.presentation {
        case .expanded:
            model.flip(by: step)
        case .activity(.nowPlaying):
            if step > 0 { model.hub.nowPlaying.nextTrack() } else { model.hub.nowPlaying.previousTrack() }
        default:
            break
        }
    }

    // MARK: Full screen

    private func updateFullscreen() {
        let hide = Prefs.get(Prefs.hideInFullscreen) && FullscreenDetector.isShowingFullscreenSpace(displayID: displayID)
        guard hide != isHiddenForFullscreen else { return }
        isHiddenForFullscreen = hide
        if hide {
            model.collapse()
            panel.ignoresMouseEvents = true
            panel.orderOut(nil)
        } else {
            panel.orderFrontRegardless()
        }
    }
}

/// Turns a two-finger horizontal swipe into one page step: -1 (swipe right) or +1 (swipe left).
struct SwipeTracker {
    private var travel: CGFloat = 0
    private var fired = false

    mutating func feed(_ event: NSEvent) -> Int? {
        guard event.hasPreciseScrollingDeltas, event.momentumPhase.isEmpty else { return nil }
        if event.phase == .began {
            travel = 0
            fired = false
        }
        guard event.phase == .changed, !fired else { return nil }
        // Follow the fingers, whatever the natural scrolling setting is.
        let fingerDX = event.isDirectionInvertedFromDevice ? event.scrollingDeltaX : -event.scrollingDeltaX
        travel += fingerDX
        guard abs(travel) > 48, abs(event.scrollingDeltaX) >= abs(event.scrollingDeltaY) else { return nil }
        fired = true
        return travel < 0 ? 1 : -1
    }
}

/// Answers whether a display is showing a full-screen Space (an app or a video in full screen).
/// A maximized window is not full screen, yet on a notched display it has exactly the frame a full-screen
/// window has, so window bounds cannot tell them apart. The window server's Space type can.
enum FullscreenDetector {
    private typealias ConnectionFunction = @convention(c) () -> Int32
    private typealias CopySpacesFunction = @convention(c) (Int32) -> Unmanaged<CFArray>?

    private static let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static let connection = skyLight.flatMap { dlsym($0, "SLSMainConnectionID") }
        .map { unsafeBitCast($0, to: ConnectionFunction.self) }
    private static let copySpaces = skyLight.flatMap { dlsym($0, "SLSCopyManagedDisplaySpaces") }
        .map { unsafeBitCast($0, to: CopySpacesFunction.self) }
    private static let fullscreenSpaceType = 4

    static func isShowingFullscreenSpace(displayID: CGDirectDisplayID) -> Bool {
        guard let connection, let copySpaces,
              let displays = copySpaces(connection())?.takeRetainedValue() as? [[String: Any]] else { return false }
        let uuid = CGDisplayCreateUUIDFromDisplayID(displayID).map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String }
        // With "Displays have separate Spaces" off there is one entry, identified as "Main".
        let display = displays.first { $0["Display Identifier"] as? String == uuid } ?? (displays.count == 1 ? displays.first : nil)
        let currentSpace = display?["Current Space"] as? [String: Any]
        return currentSpace?["type"] as? Int == fullscreenSpaceType
    }
}
