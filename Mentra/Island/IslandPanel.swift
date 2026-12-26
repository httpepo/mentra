import AppKit
import SwiftUI

/// A borderless, non-activating panel that floats above the menu bar on every Space.
/// It never activates Mentra, so the app you are using stays in front.
final class IslandPanel: NSPanel {
    var acceptsKey = false

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        animationBehavior = .none
        ignoresMouseEvents = true
        allowsToolTipsWhenApplicationIsInactive = true
        #if DEBUG
        if HiddenCopy.isOn { HiddenCopy.hide(self, layersBelowDesktop: 2) }
        #endif
    }

    override var canBecomeKey: Bool { acceptsKey }
    override var canBecomeMain: Bool { false }
}

final class IslandHostingView: NSHostingView<IslandView> {
    private let model: IslandModel
    var onPointerEnteringWindow: () -> Void = {}
    private lazy var wholeWindow = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                                  owner: self)

    init(model: IslandModel) {
        self.model = model
        super.init(rootView: IslandView(model: model))
        registerForDraggedTypes([.fileURL])
    }

    @available(*, unavailable)
    required init(rootView: IslandView) { fatalError() }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if !trackingAreas.contains(wholeWindow) { addTrackingArea(wholeWindow) }
    }

    override func mouseEntered(with event: NSEvent) {
        if event.trackingArea === wholeWindow { onPointerEnteringWindow() } else { super.mouseEntered(with: event) }
    }

    override func mouseExited(with event: NSEvent) {
        if event.trackingArea !== wholeWindow { super.mouseExited(with: event) }
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        draggingUpdated(sender)
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard let zone = zone(for: sender) else {
            model.fileDragEnded()
            return []
        }
        model.fileDragMoved(over: zone)
        return .copy
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        model.fileDragEnded()
    }

    override func draggingEnded(_ sender: any NSDraggingInfo) {
        model.fileDragEnded()
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard let zone = zone(for: sender) else { return false }
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: Self.fileURLsOnly) as? [URL] ?? []
        model.filesDropped(urls, on: zone)
        return !urls.isEmpty
    }

    private static let fileURLsOnly: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]

    private func zone(for drag: any NSDraggingInfo) -> DropZone? {
        guard let window, let screen = window.screen else { return nil }
        let island = model.interactiveRect(on: screen.frame)
        let location = window.convertPoint(toScreen: drag.draggingLocation)
        let fromAnotherApp = drag.draggingSource == nil
        let carriesFiles = drag.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: Self.fileURLsOnly)
        guard Prefs.get(Prefs.shelfAcceptsDrops), fromAnotherApp, carriesFiles, island.contains(location) else { return nil }
        return DropZone.at(x: location.x - island.minX, width: island.width)
    }
}
