import AppKit
import Carbon.HIToolbox
import Observation
import SwiftUI

@MainActor
final class IslandWindowController {
    let displayID: CGDirectDisplayID
    let model: IslandModel
    private let panel = IslandPanel()
    private let keySink = IslandPanel()
    private var screenFrame: CGRect = .zero
    private var monitors: [Any] = []
    private var moveMonitor: Any?
    private var observers: [NSObjectProtocol] = []
    private var keyLossObserver: NSObjectProtocol?
    private var swipe = SwipeTracker()

    init(screen: NSScreen, hub: Hub) {
        displayID = screen.displayID
        model = IslandModel(hub: hub, metrics: NotchMetrics(screen: screen))
        let host = IslandHostingView(model: model)
        host.sizingOptions = []
        keySink.acceptsKey = true
        host.onPointerEnteringWindow = { [weak self] in self?.pointerMoved() }
        panel.contentView = host
        place(on: screen)
        startTracking()
        updateFullscreen()
        followKeyFocus()
    }

    func place(on screen: NSScreen) {
        let metrics = NotchMetrics(screen: screen,
                                   widthAdjust: Prefs.get(Prefs.notchWidthAdjust),
                                   heightAdjust: Prefs.get(Prefs.notchHeightAdjust))
        if metrics != model.metrics { model.metrics = metrics }
        screenFrame = screen.frame
        let canvas = model.metrics.canvas
        panel.setFrame(NSRect(x: screen.frame.midX - canvas.width / 2, y: screen.frame.maxY - canvas.height,
                              width: canvas.width, height: canvas.height), display: true)
        keySink.setFrame(NSRect(x: screen.frame.midX, y: screen.frame.maxY - 1, width: 1, height: 1), display: false)
        panel.sharingType = Prefs.get(Prefs.hideFromScreenCapture) ? .none : .readOnly
        updateFullscreen()
        updateKeyFocus()
    }

    func close() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        stopFollowingMoves()
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers.removeAll()
        keyLossObserver.map(NotificationCenter.default.removeObserver)
        keySink.orderOut(nil)
        panel.orderOut(nil)
    }

    private func startTracking() {
        add(NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [weak self] _ in
            MainActor.assumeIsolated { self?.pointerMoved() }
        })
        add(NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, !self.isDraggingFromIsland(event) else { return }
                self.pointerMoved()
            }
            return event
        })
        add(NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.clickedElsewhere() }
        })
        add(NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            MainActor.assumeIsolated { self?.scrolled(event) }
            return event
        })
        add(NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let consumed = MainActor.assumeIsolated { self?.keyPressed(event) ?? false }
            return consumed ? nil : event
        })

        keyLossObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification,
                                                                 object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                if let self, self.model.isTakingText { self.model.collapse() }
            }
        }

        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateFullscreen()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self?.updateFullscreen() }
            }
        })
    }

    private func isDraggingFromIsland(_ event: NSEvent) -> Bool {
        event.type == .leftMouseDragged && event.window === panel
    }

    private func add(_ monitor: Any?) {
        if let monitor { monitors.append(monitor) }
    }

    private var isPointerOverPanel: Bool {
        #if DEBUG
        if HiddenCopy.isOn { return false }
        #endif
        return NSMouseInRect(NSEvent.mouseLocation, panel.frame, false)
    }

    private func followMoves() {
        guard moveMonitor == nil, panel.isVisible else { return }
        moveMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            MainActor.assumeIsolated { self?.pointerMoved() }
        }
    }

    private func stopFollowingMoves() {
        moveMonitor.map(NSEvent.removeMonitor)
        moveMonitor = nil
    }

    private func pointerMoved() {
        #if DEBUG
        if HiddenCopy.isOn { return }
        #endif
        guard panel.isVisible else { return }
        let inside = model.interactiveRect(on: screenFrame).contains(NSEvent.mouseLocation)
        if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }
        model.hoverChanged(inside)
        if inside || isPointerOverPanel { followMoves() } else { stopFollowingMoves() }
    }

    private func clickedElsewhere() {
        #if DEBUG
        if HiddenCopy.isOn { return }
        #endif
        guard model.isExpanded, !model.interactiveRect(on: screenFrame).contains(NSEvent.mouseLocation) else { return }
        model.collapse()
    }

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

    private var takesKeys: Bool {
        model.presentation == .expanded(.nowPlaying) && Prefs.get(Prefs.playerShortcutsEnabled)
    }

    private func followKeyFocus() {
        withObservationTracking {
            _ = (model.presentation, model.isTakingText)
        } onChange: { [weak self] in
            Task { @MainActor in self?.followKeyFocus() }
        }
        updateKeyFocus()
    }

    private func updateKeyFocus() {
        panel.acceptsKey = model.isTakingText
        if model.isTakingText {
            if !panel.isKeyWindow { panel.makeKey() }
        } else if takesKeys {
            if !keySink.isVisible { keySink.makeKeyAndOrderFront(nil) }
        } else {
            if panel.isKeyWindow { keySink.makeKeyAndOrderFront(nil) }
            if keySink.isVisible { keySink.orderOut(nil) }
        }
    }

    private func keyPressed(_ event: NSEvent) -> Bool {
        guard event.window === keySink || event.window === panel else { return false }
        if model.isTakingText { return typed(event) }
        if takesKeys, let action = PlayerAction.bound(to: event), action.repeatsWhenHeld || !event.isARepeat {
            action.perform(on: model)
        }
        return true
    }

    private func typed(_ event: NSEvent) -> Bool {
        let textField = panel.firstResponder as? NSTextView
        if event.keyCode == UInt16(kVK_Escape), textField?.hasMarkedText() != true {
            model.endNewEvent()
            return true
        }
        guard textField != nil else { return !Self.navigationKeys.contains(event.charactersIgnoringModifiers ?? "") }
        guard event.modifierFlags.contains(.command) else { return false }
        return !Self.editingShortcuts.contains(event.characters?.lowercased() ?? "")
    }

    private static let navigationKeys: Set<String> = ["\t", "\u{19}", " ", "\r"]

    private static let editingShortcuts: Set<String> = {
        let leftArrow = "\u{F702}", rightArrow = "\u{F703}", delete = "\u{7F}"
        return ["a", "c", "v", "x", "z", leftArrow, rightArrow, delete]
    }()

    private func updateFullscreen() {
        defer { if isPointerOverPanel { followMoves() } }
        let hide = Prefs.get(Prefs.hideInFullscreen) && FullscreenDetector.isShowingFullscreenSpace(displayID: displayID)
        guard hide == panel.isVisible else { return }
        if hide {
            model.collapse()
            model.hoverChanged(false)
            stopFollowingMoves()
            panel.ignoresMouseEvents = true
            panel.orderOut(nil)
        } else {
            panel.orderFrontRegardless()
            PrivateSpace.island.attach(panel)
        }
    }
}

#if DEBUG
extension IslandWindowController {
    var hasKeyFocus: Bool { keySink.isKeyWindow }
    var window: NSWindow { panel }
    var isTextFieldFocused: Bool { panel.isKeyWindow && panel.firstResponder is NSTextView }
}
#endif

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
        let fingerDX = event.isDirectionInvertedFromDevice ? event.scrollingDeltaX : -event.scrollingDeltaX
        travel += fingerDX
        guard abs(travel) > 48, abs(event.scrollingDeltaX) >= abs(event.scrollingDeltaY) else { return nil }
        fired = true
        return travel < 0 ? 1 : -1
    }
}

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
        let display = displays.first { $0["Display Identifier"] as? String == uuid } ?? (displays.count == 1 ? displays.first : nil)
        let currentSpace = display?["Current Space"] as? [String: Any]
        return currentSpace?["type"] as? Int == fullscreenSpaceType
    }
}
