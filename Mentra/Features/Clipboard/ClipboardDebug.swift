#if DEBUG
import AppKit

@MainActor
struct ClipboardDebug {
    let service: ClipboardService

    private static let usage = "clipboard needs copy text TEXT|rich TEXT|link URL|image|files PATH[|PATH…]|secret TEXT|phone TEXT|wipe, "
        + "front BUNDLE_ID, paste|copy|pin|remove N, clear or delete, in a copy of Mentra with a bundle ID of its own"

    func run(_ argument: String) {
        let fields = argument.split(separator: " ", maxSplits: 2).map(String.init)
        guard ClipboardService.isPrivate, let command = fields.first else { return NSLog("Mentra debug: \(Self.usage)") }
        let value = fields.count > 1 ? fields[1] : ""
        switch command {
        case "copy" where clip(value) == nil: copyInAnotherApp(value, fields.count > 2 ? fields[2] : "")
        case "front": service.frontAppChanged(to: value)
        case "copy", "paste":
            guard let clip = clip(value) else { return NSLog("Mentra debug: \(Self.usage)") }
            Task { NSLog("Mentra debug: clipboard \(argument): \(await command == "copy" ? service.copy(clip.id) : service.paste(clip.id))") }
        case "pin":
            if let clip = clip(value) { service.setPinned(!service.history.pinned.contains { $0.id == clip.id }, clip.id) }
        case "remove": if let clip = clip(value) { service.remove(clip.id) }
        case "clear": service.clearRecent()
        case "delete": service.deleteAll()
        default: NSLog("Mentra debug: \(Self.usage)")
        }
    }

    var state: String {
        get async {
            let text = ClipboardService.isPrivate ? await service.board.text : nil
            return "clips=\(service.history.recent.count) pins=\(service.history.pinned.count) vault=\(service.isLocked ? "locked" : "open") "
                + "board=\(text?.debugDescription ?? "none")"
        }
    }

    private func clip(_ position: String) -> Clip? {
        guard let position = Int(position), service.history.clips.indices.contains(position - 1) else { return nil }
        return service.history.clips[position - 1]
    }

    private func copyInAnotherApp(_ kind: String, _ value: String) {
        let objects: [NSPasteboardWriting], mark: String?
        switch kind {
        case "text": (objects, mark) = ([value as NSString], nil)
        case "rich": (objects, mark) = ([NSAttributedString(string: value, attributes: [.font: NSFont.boldSystemFont(ofSize: 20)])], nil)
        case "link":
            let item = NSPasteboardItem()
            item.setString(value, forType: .string)
            item.setString(value, forType: .URL)
            (objects, mark) = ([item], nil)
        case "image": (objects, mark) = ([Self.picture], nil)
        case "files": (objects, mark) = (value.split(separator: "|").map { NSURL(fileURLWithPath: String($0)) }, nil)
        case "secret": (objects, mark) = ([value as NSString], "org.nspasteboard.ConcealedType")
        case "phone": (objects, mark) = ([value as NSString], "com.apple.is-remote-clipboard")
        case "wipe": (objects, mark) = ([], nil)
        default: return NSLog("Mentra debug: \(Self.usage)")
        }
        Task { await service.board.replace(with: objects, mark: mark) }
    }

    private static var picture: NSImage {
        let size = NSSize(width: 1920, height: 1080)
        let pixels = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1920, pixelsHigh: 1080, bitsPerSample: 8, samplesPerPixel: 4,
                                      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: pixels)
        NSGradient(starting: NSColor(SettingsPalette.burgundy), ending: NSColor(SettingsPalette.rosy))?
            .draw(in: NSRect(origin: .zero, size: size), angle: 60)
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: size)
        image.addRepresentation(pixels)
        return image
    }
}

private extension ClipboardBoard {
    var text: String? { board.string(forType: .string) }

    func replace(with objects: [NSPasteboardWriting], mark: String?) {
        board.clearContents()
        board.writeObjects(objects)
        if let mark { board.setString("", forType: NSPasteboard.PasteboardType(mark)) }
    }
}
#endif
