import AppKit
import Carbon.HIToolbox
import Synchronization

typealias Flavor = ClipContents.Flavor
typealias Event = ClipboardBoard.Event

enum Act: Codable {
    case copy([[Flavor]])
    case copyFiles([URL])
    case copyAndMarkLater(String, mark: String, pause: Double)
    case clearAndCopyLater(String, pause: Double)
    case copyForAMinute(String)
    case clear
    case paste

    static func copyText(_ text: String, marked mark: String? = nil, from source: String? = nil) -> Act {
        var item = [Flavor(text, NSPasteboard.PasteboardType.string.rawValue)]
        if let mark { item.append(Flavor("", mark)) }
        if let source { item.append(Flavor(source, "org.nspasteboard.source")) }
        return .copy([item])
    }

    static func copyStyled(_ text: String) -> Act {
        let styled = NSAttributedString(string: text, attributes: [.font: NSFont.boldSystemFont(ofSize: 20)])
        let rtf = styled.rtf(from: NSRange(location: 0, length: styled.length))!
        return .copy([[Flavor(type: NSPasteboard.PasteboardType.rtf.rawValue, data: rtf), Flavor(text, NSPasteboard.PasteboardType.string.rawValue)]])
    }

    static func copyImage(width: Int, height: Int) -> Act {
        .copy([[Flavor(type: NSPasteboard.PasteboardType.tiff.rawValue, data: picture(width, height).tiffRepresentation!)]])
    }

    func perform(on board: NSPasteboard) -> Pasted {
        switch self {
        case .copy(let items) where items.count == 1:
            board.clearContents()
            for flavor in items[0] { board.setData(flavor.data, forType: .init(flavor.type)) }
        case .copy(let items):
            let objects = items.map { flavors in
                let item = NSPasteboardItem()
                for flavor in flavors { item.setData(flavor.data, forType: .init(flavor.type)) }
                return item
            }
            board.clearContents()
            board.writeObjects(objects)
        case .copyFiles(let files):
            let objects = files as [NSURL]
            board.clearContents()
            board.writeObjects(objects)
        case .copyAndMarkLater(let text, let mark, let pause):
            board.clearContents()
            board.setString(text, forType: .string)
            Thread.sleep(forTimeInterval: pause)
            board.setString("", forType: .init(mark))
        case .clearAndCopyLater(let text, let pause):
            board.clearContents()
            Thread.sleep(forTimeInterval: pause)
            board.setString(text, forType: .string)
        case .copyForAMinute(let text):
            board.clearContents()
            board.perform(NSSelectorFromString("_setExpirationDate:"), with: Date(timeIntervalSinceNow: 60))
            board.setString(text, forType: .string)
        case .clear:
            board.clearContents()
        case .paste:
            return Pasted(from: board)
        }
        return Pasted()
    }
}

struct Pasted: Codable {
    var text: String?
    var rtf: Data?
    var image: [Int] = []
    var files: [URL] = []
    var source: String?
}

extension Pasted {
    init(from board: NSPasteboard) {
        let image = NSImage(pasteboard: board), pixels = image?.representations.first
        self.init(text: board.string(forType: .string), rtf: board.data(forType: .rtf),
                  image: image.map { [Int($0.size.width), Int($0.size.height), pixels?.pixelsWide ?? 0, pixels?.pixelsHigh ?? 0] } ?? [],
                  files: board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [],
                  source: board.string(forType: .init("org.nspasteboard.source")))
    }
}

extension Flavor {
    init(_ text: String, _ type: String) { self.init(type: type, data: Data(text.utf8)) }
}

func picture(_ width: Int, _ height: Int) -> NSImage {
    let pixels = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
                                  hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    pixels.size = NSSize(width: width / 2, height: height / 2)
    let image = NSImage(size: pixels.size)
    image.addRepresentation(pixels)
    return image
}

if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "other-app" {
    let act = try PropertyListDecoder().decode(Act.self, from: FileHandle.standardInput.readDataToEndOfFile())
    let pasted = act.perform(on: NSPasteboard(name: .init(CommandLine.arguments[2])))
    FileHandle.standardOutput.write(try PropertyListEncoder().encode(pasted))
    exit(0)
}

if CommandLine.arguments.count == 4, CommandLine.arguments[1] == "closed-file" {
    let file = URL(string: CommandLine.arguments[3])!
    if CommandLine.arguments[2] == "read" {
        _ = try Data(contentsOf: file)
    } else {
        let addresses = [file, file.deletingLastPathComponent()].map { [Flavor($0.absoluteString, NSPasteboard.PasteboardType.fileURL.rawValue)] }
        exit(Clip(ClipContents(items: addresses), from: nil, at: .now)?.title == file.lastPathComponent ? 0 : 1)
    }
    exit(0)
}

nonisolated func endWithoutTheRightToRead(_ file: URL, doing act: String) async throws -> String {
    let rule = "(version 1)(allow default)(deny file-read-data (with send-signal SIGKILL) (subpath \"\(file.deletingLastPathComponent().path)\"))"
    let program = Process()
    program.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
    program.arguments = ["-p", rule, Bundle.main.executablePath!, "closed-file", act, file.absoluteString]
    try program.run()
    program.waitUntilExit()
    return program.terminationReason == .uncaughtSignal ? "killed by signal \(program.terminationStatus)" : "exit \(program.terminationStatus)"
}

@discardableResult
nonisolated func otherApp(_ act: Act, on board: NSPasteboard.Name) async throws -> Pasted {
    let app = Process(), input = Pipe(), output = Pipe(), encoder = PropertyListEncoder()
    encoder.outputFormat = .binary
    app.executableURL = Bundle.main.executableURL
    app.arguments = ["other-app", board.rawValue]
    (app.standardInput, app.standardOutput, app.standardError) = (input, output, FileHandle.nullDevice)
    try app.run()
    input.fileHandleForWriting.write(try encoder.encode(act))
    try input.fileHandleForWriting.close()
    let pasted = try PropertyListDecoder().decode(Pasted.self, from: output.fileHandleForReading.readDataToEndOfFile())
    try await Task.sleep(for: .milliseconds(20))
    return pasted
}

@MainActor
final class Desk {
    let name = NSPasteboard.Name("clipboard-test-\(UUID().uuidString)")
    let board: ClipboardBoard
    private var app: String?
    private var events: [Event] = []
    private var following: Task<Void, Never>?

    init(front app: String? = "com.apple.Safari", sizeLimit: Int = 1_000_000) async {
        board = ClipboardBoard(name, sizeLimit: sizeLimit)
        self.app = app
        following = Task { [board, weak self] in
            for await event in board.events { self?.events.append(event) }
        }
        await board.watch(frontApp: app)
    }

    func does(_ act: Act) async throws {
        try await otherApp(act, on: name)
        await look()
        try await settles()
    }

    func settles() async throws {
        try await Task.sleep(for: .milliseconds(120))
        await look()
    }

    func look() async { await board.frontAppChanged(to: app) }

    func getsWiped() async throws {
        try await does(.clear)
        try await Task.sleep(for: .seconds(5.1))
        await look()
    }

    func keepsLooking(while act: Act) async throws {
        let looking = Task {
            while !Task.isCancelled {
                await look()
                try? await Task.sleep(for: .milliseconds(5))
            }
        }
        defer { looking.cancel() }
        try await does(act)
    }

    func switchApp(to next: String?) async {
        app = next
        await board.frontAppChanged(to: next)
    }

    func nextEvent() async -> Event? {
        let deadline = Date(timeIntervalSinceNow: 8)
        while events.isEmpty, .now < deadline { try? await Task.sleep(for: .milliseconds(5)) }
        return events.isEmpty ? nil : events.removeFirst()
    }

    func nextCopy() async throws -> (clip: Clip, contents: ClipContents) {
        let event = await nextEvent()
        guard case .copied(let clip, let contents) = event else { throw Surprise(got: event) }
        return (clip, contents)
    }

    func leave() async {
        await board.rest()
        following?.cancel()
        NSPasteboard(name: name).releaseGlobally()
    }
}

extension ClipboardBoard {
    func put(_ contents: ClipContents, from source: String?) {
        _ = put(contents, from: source, before: .now + .seconds(60))
    }
}

struct Surprise: Error, CustomStringConvertible {
    let got: Event?

    var description: String {
        switch got {
        case .copied(let clip, _): "got a copy titled \"\(clip.title)\""
        case .wiped: "got a wipe"
        case .refused: "got a refusal"
        case nil: "nothing was recorded"
        }
    }
}

final class MemoryKeychain: Sendable {
    struct Broken: Error {}
    private let state = Mutex<(data: Data?, isBroken: Bool, loads: Int)>((nil, false, 0))

    var key: VaultKey {
        VaultKey(load: {
                     try self.state.withLock { state in
                         state.loads += 1
                         if state.isBroken { throw Broken() }
                         return state.data
                     }
                 },
                 save: { data in self.state.withLock { $0.data = data } },
                 delete: { self.state.withLock { $0.data = nil } })
    }

    var saved: Data? { state.withLock { $0.data } }
    var loads: Int { state.withLock { $0.loads } }
    func forget() { state.withLock { $0.data = nil } }
    func setBroken(_ isBroken: Bool) { state.withLock { $0.isBroken = isBroken } }
}

@MainActor
final class Findings {
    private(set) var problems: [String] = []

    func check(_ isTrue: Bool, _ problem: String) {
        if !isTrue { problems.append(problem) }
    }

    func equal<Value: Equatable>(_ got: Value, _ wanted: Value, _ what: String) {
        check(got == wanted, "\(what): got \(got), expected \(wanted)")
    }
}

let temporary = try FileManager.default.temporaryDirectory.resourceValues(forKeys: [.canonicalPathKey]).canonicalPath!
let scratch = URL(fileURLWithPath: temporary).appending(path: "clipboard-test-\(UUID().uuidString)")
try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)

func clip(_ text: String, size: Int = 1) -> Clip {
    Clip(kind: .text(lines: 1), title: text, thumbnail: nil, digest: Data(text.utf8), size: size, source: nil, copiedAt: .now)
}

func contents(_ text: String) -> ClipContents {
    ClipContents(items: [[Flavor(text, NSPasteboard.PasteboardType.string.rawValue)]])
}

func files(in folder: URL) -> [String: Data] {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    return Dictionary(uniqueKeysWithValues: names.map { ($0, (try? Data(contentsOf: folder.appending(path: $0))) ?? Data()) })
}

@MainActor
func textIsRecordedOnce(_ findings: Findings) async throws {
    let desk = await Desk()
    try await otherApp(.copyText("\n  Rua das   Flores, 120\tapto 302 \nsegunda linha\n"), on: desk.name)
    let address = try await desk.nextCopy().clip
    findings.equal(address.title, "Rua das Flores, 120 apto 302", "title")
    findings.equal(address.kind, .text(lines: 2), "kind")
    findings.equal(address.source, "com.apple.Safari", "source")
    try await Task.sleep(for: .seconds(1.2))
    for blank in ["  \n\t ", "\u{FFFC}"] { try await desk.does(.copyText(blank)) }
    try await desk.does(.copyText("after the blanks"))
    findings.equal(try await desk.nextCopy().clip.title, "after the blanks", "the next copy")
    await desk.leave()
}

@MainActor
func styledTextKeepsItsStyle(_ findings: Findings) async throws {
    let desk = await Desk()
    try await desk.does(.copyStyled("Bold words"))
    let original = try await otherApp(.paste, on: desk.name)
    let copy = try await desk.nextCopy()
    try await desk.does(.copyText("something else"))
    await desk.board.put(copy.contents, from: "com.apple.TextEdit")
    let pasted = try await otherApp(.paste, on: desk.name)
    findings.check(original.rtf?.isEmpty == false, "the other app copied no RTF")
    findings.check(pasted.rtf == original.rtf, "the RTF came back different")
    findings.equal(pasted.text, "Bold words", "the text")
    findings.equal(pasted.source, "com.apple.TextEdit", "the source on the board")
    await desk.leave()
}

@MainActor
func addressesAreLinks(_ findings: Findings) async throws {
    let desk = await Desk()
    let onlyAnAddress = Act.copy([[Flavor("https://example.com/only", NSPasteboard.PasteboardType.URL.rawValue)]])
    let cases: [(Act, Clip.Kind, String)] = [
        (.copyText("https://www.example.com/releases/"), .link(URL(string: "https://www.example.com/releases/")!), "example.com/releases"),
        (.copyText(" HTTP://example.com\n"), .link(URL(string: "HTTP://example.com")!), "example.com"),
        (.copyText("mailto:ana@example.com"), .link(URL(string: "mailto:ana@example.com")!), "ana@example.com"),
        (onlyAnAddress, .link(URL(string: "https://example.com/only")!), "example.com/only"),
        (.copyText("See https://example.com"), .text(lines: 1), "See https://example.com"),
        (.copyText("https://example.com/status is down"), .text(lines: 1), "https://example.com/status is down"),
    ]
    for (act, kind, title) in cases {
        try await desk.does(act)
        let copy = try await desk.nextCopy().clip
        findings.equal(copy.kind, kind, "kind of \(title)")
        findings.equal(copy.title, title, "title")
    }
    await desk.leave()
}

@MainActor
func picturesBecomePNG(_ findings: Findings) async throws {
    let desk = await Desk(), png = NSPasteboard.PasteboardType.png.rawValue
    try await desk.does(.copyImage(width: 400, height: 200))
    let copy = try await desk.nextCopy()
    findings.equal(copy.clip.kind, .image(width: 400, height: 200), "kind")
    findings.equal(copy.clip.title, "Image", "title")
    findings.equal(copy.contents.items.map { $0.map(\.type) }, [[png]], "types")
    let thumbnail = copy.clip.thumbnail.flatMap(NSBitmapImageRep.init(data:))
    findings.equal([thumbnail?.pixelsWide, thumbnail?.pixelsHigh], [120, 60], "thumbnail")
    try await desk.does(.copyText("something else"))
    await desk.board.put(copy.contents, from: nil)
    findings.equal(try await otherApp(.paste, on: desk.name).image, [200, 100, 400, 200], "points and pixels of the pasted picture")

    _ = try await desk.nextCopy()
    let tiff = Flavor(type: NSPasteboard.PasteboardType.tiff.rawValue, data: picture(40, 20).tiffRepresentation!)
    let words = Flavor("A1\tB1", NSPasteboard.PasteboardType.string.rawValue), html = Flavor("<b>A1</b>", NSPasteboard.PasteboardType.html.rawValue)
    let noWords = Flavor("\u{FFFC}", NSPasteboard.PasteboardType.string.rawValue)
    for (item, expected) in [([tiff, html], Clip.Kind.image(width: 40, height: 20)), ([words, tiff], .image(width: 40, height: 20)),
                             ([noWords, html, tiff], .image(width: 40, height: 20)), ([words, html, tiff], .text(lines: 1))] {
        try await desk.does(.copy([item]))
        findings.equal(try await desk.nextCopy().clip.kind, expected, "kind of \(item.map(\.type))")
    }
    await desk.leave()
}

@MainActor
func filesComeBack(_ findings: Findings) async throws {
    let desk = await Desk(), names = ["Relatório final.txt", "notes.txt"]
    let files = names.map { scratch.appending(path: $0) }
    for file in files { try Data("text".utf8).write(to: file) }
    try await desk.does(.copyFiles(files))
    let copy = try await desk.nextCopy()
    findings.equal(copy.clip.kind, .files(files), "kind")
    findings.equal(copy.clip.title, names[0], "title")
    try await desk.does(.copyText("something else"))
    await desk.board.put(copy.contents, from: "com.apple.finder")
    findings.equal(try await otherApp(.paste, on: desk.name).files, files, "the pasted files")

    _ = try await desk.nextCopy()
    let reference = (files[0] as NSURL).perform(NSSelectorFromString("fileReferenceURL"))?.takeUnretainedValue() as? NSURL
    let address = reference?.perform(NSSelectorFromString("absoluteString"))?.takeUnretainedValue() as? String ?? ""
    findings.check(address.contains("/.file/id="), "no reference address to test with: \(address)")
    try await desk.does(.copy([[Flavor(address, NSPasteboard.PasteboardType.fileURL.rawValue)]]))
    let named = try await desk.nextCopy()
    findings.equal(named.clip.kind, .files([files[0]]), "kind of a file that Finder names by reference")
    findings.equal(named.contents, ClipContents(items: [[Flavor(files[0].absoluteString, NSPasteboard.PasteboardType.fileURL.rawValue)]]),
                   "the address that is kept")
    await desk.leave()
}

@MainActor
func sameWordsAreOneClip(_ findings: Findings) async throws {
    let desk = await Desk()
    var history = ClipHistory()
    for act in [Act.copyText("first"), .copyText("second"), .copyStyled("first")] {
        try await desk.does(act)
        _ = history.add(try await desk.nextCopy().clip, limit: 50)
    }
    findings.equal(history.recent.map(\.title), ["first", "second"], "recent copies")
    for copy in history.recent { history.pin(copy.id) }
    let pins = history
    await desk.switchApp(to: "com.apple.Notes")
    try await desk.does(.copyText("first"))
    findings.check(history.add(try await desk.nextCopy().clip, limit: 50) == nil, "a plain copy of the same words asks to replace a pinned one")
    findings.equal(history, pins, "the history after the same words were copied again")
    await desk.leave()
}

@MainActor
func passwordsAreSkipped(_ findings: Findings) async throws {
    async let marked: Void = markedCopiesAreSkipped(findings)
    async let apps: Void = copiesOfPasswordAppsAreSkipped(findings)
    async let browser: Void = privateWindowsAndExtensionsAreSkipped(findings)
    async let late: Void = aLateMarkTakesTheCopyBack(findings)
    _ = try await (marked, apps, browser, late)
}

@MainActor
func privateWindowsAndExtensionsAreSkipped(_ findings: Findings) async throws {
    let desk = await Desk(front: "com.google.Chrome")
    func copied(_ text: String, on page: String) -> Act {
        .copy([[Flavor(text, NSPasteboard.PasteboardType.string.rawValue), Flavor(page, "org.chromium.source-url")]])
    }
    try await desk.does(.copyForAMinute("copied in a private window"))
    try await desk.does(copied("a password", on: "chrome-extension://nngceckbapebfimnlniiiahkandclblb/popup/index.html"))
    try await desk.does(copied("words on a page", on: "https://example.com/"))
    findings.equal(try await desk.nextCopy().clip.title, "words on a page", "the first recorded copy")
    await desk.leave()
}

@MainActor
func markedCopiesAreSkipped(_ findings: Findings) async throws {
    let desk = await Desk()
    for mark in ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "org.nspasteboard.AutoGeneratedType",
                 "de.petermaurer.TransientPasteboardType", "com.typeit4me.clipping", "Pasteboard generator type",
                 "com.agilebits.onepassword", "com.apple.is-remote-clipboard"] {
        findings.check(ClipPolicy.skips(types: [mark], from: nil), "a macOS that does not know \(mark) itself has it recorded")
        try await desk.does(.copyText("marked with \(mark)", marked: mark))
    }
    try await desk.does(.copyText("no mark"))
    findings.equal(try await desk.nextCopy().clip.title, "no mark", "the first recorded copy")
    await desk.leave()
}

@MainActor
func copiesOfPasswordAppsAreSkipped(_ findings: Findings) async throws {
    let desk = await Desk()
    for app in ["com.apple.Passwords", "com.apple.Passwords.MenuBarExtra", "com.apple.keychainaccess", "com.1password.1password",
                "com.agilebits.onepassword7", "com.bitwarden.desktop", "org.keepassxc.keepassxc", "me.proton.pass.electron",
                "in.sinew.Enpass-Desktop", "com.lastpass.LastPass", "com.lastpass.lastpassmacdesktop", "com.keepersecurity.passwordmanager",
                "com.nordsec.nordpass", "com.hicknhacksoftware.MacPass", "net.antelle.keeweb", "com.sibersystems.RoboFormMac"] {
        await desk.switchApp(to: app)
        try await desk.does(.copyText("copied in \(app)"))
    }
    await desk.switchApp(to: "com.apple.Safari")
    try await desk.does(.copyText("named a password app as its source", from: "com.1password.1password"))
    try await desk.does(.copyText("named another app", from: "com.apple.Notes"))
    let recorded = try await desk.nextCopy().clip
    findings.equal(recorded.title, "named another app", "the first recorded copy")
    findings.equal(recorded.source, "com.apple.Notes", "its source")
    await desk.leave()
}

private extension ClipboardBoard {
    func copy(_ text: String, thenMark mark: String) {
        board.clearContents()
        board.setString(text, forType: .string)
        frontAppChanged(to: nil)
        board.setString("", forType: NSPasteboard.PasteboardType(mark))
    }
}

@MainActor
func aLateMarkTakesTheCopyBack(_ findings: Findings) async throws {
    let desk = await Desk(), mark = "org.nspasteboard.ConcealedType"
    await desk.board.copy("marked right after a look", thenMark: mark)
    try await desk.settles()
    try await desk.keepsLooking(while: .copyAndMarkLater("marked late", mark: mark, pause: 1))
    try await desk.does(.copyText("no mark"))
    var recorded: [String] = [], kept: [String] = []
    while recorded.last != "no mark", let event = await desk.nextEvent() {
        switch event {
        case .copied(let clip, _):
            recorded.append(clip.title)
            kept.append(clip.title)
        case .wiped: _ = kept.popLast()
        case .refused: break
        }
    }
    findings.equal(recorded, ["marked late", "no mark"], "the copies that were read")
    findings.equal(kept, ["no mark"], "the copies that are left once the marks arrived")
    await desk.leave()
}

@MainActor
func quickSwitchKeepsThePasswordOut(_ findings: Findings) async throws {
    let desk = await Desk()
    for attempt in 1...3 {
        await desk.switchApp(to: "com.apple.Passwords")
        try await otherApp(.copyText("secret \(attempt)"), on: desk.name)
        await desk.switchApp(to: "com.apple.Safari")
        try await desk.settles()
    }
    try await desk.does(.copyText("not secret"))
    findings.equal(try await desk.nextCopy().clip.title, "not secret", "the first recorded copy")
    await desk.leave()
}

@MainActor
func wipedCopiesAreForgotten(_ findings: Findings) async throws {
    async let wiped: Void = aWipeTakesTheLastCopy(findings)
    async let late: Void = aLateCopyTakesNothing(findings)
    async let skipped: Void = aWipeOfASkippedCopyTakesNothing(findings)
    async let unseen: Void = aWipeOfAnUnseenCopyTakesNothing(findings)
    async let own: Void = aWipeOfMentrasCopyTakesNothing(findings)
    async let blank: Void = emptyTextIsAWipe(findings)
    _ = try await (wiped, late, skipped, unseen, own, blank)
}

private extension ClipboardBoard {
    func copyAndClear(_ text: String, mark: String) {
        board.clearContents()
        board.setString(text, forType: .string)
        board.setString("", forType: NSPasteboard.PasteboardType(mark))
        board.clearContents()
    }
}

@MainActor
func aWipeOfAnUnseenCopyTakesNothing(_ findings: Findings) async throws {
    let desk = await Desk()
    try await desk.does(.copyText("kept"))
    _ = try await desk.nextCopy()
    await desk.board.copyAndClear("a secret that came and went", mark: "org.nspasteboard.ConcealedType")
    await desk.look()
    try await Task.sleep(for: .seconds(5.1))
    await desk.look()
    try await desk.does(.copyText("control"))
    findings.equal(try await desk.nextCopy().clip.title, "control", "the event after the wipe of a copy that nobody saw")
    await desk.leave()
}

@MainActor
func emptyTextIsAWipe(_ findings: Findings) async throws {
    let desk = await Desk()
    for empty in ["", "\0"] {
        try await desk.does(.copyText("secret"))
        _ = try await desk.nextCopy()
        try await desk.does(.copyText(empty))
        let event = await desk.nextEvent()
        if case .wiped = event {} else { findings.check(false, "\(empty.debugDescription) is no wipe: \(Surprise(got: event))") }
    }
    let shape = [Flavor("", NSPasteboard.PasteboardType.string.rawValue), Flavor("shape", "com.example.shape")]
    for (act, what) in [(Act.copyText(" "), "a space"), (.copy([shape]), "a shape with empty text")] {
        try await desk.does(.copyText("kept"))
        _ = try await desk.nextCopy()
        try await desk.does(act)
        try await desk.does(.copyText("control"))
        findings.equal(try await desk.nextCopy().clip.title, "control", "the event after \(what)")
    }
    await desk.leave()
}

@MainActor
func aWipeTakesTheLastCopy(_ findings: Findings) async throws {
    let desk = await Desk()
    var history = ClipHistory()
    var last = Clip.ID()
    for text in ["older", "secret"] {
        try await desk.does(.copyText(text))
        last = history.add(try await desk.nextCopy().clip, limit: 50)!
    }
    try await desk.getsWiped()
    try await desk.does(.copyText("after the wipe"))
    let event = await desk.nextEvent()
    if case .wiped = event {} else { findings.check(false, "no wipe was reported: \(Surprise(got: event))") }
    findings.equal(try await desk.nextCopy().clip.title, "after the wipe", "one wipe, and then the next copy")
    var withPin = history
    withPin.pin(last)
    withPin.forget(last)
    history.forget(last)
    findings.equal(history.clips.map(\.title), ["older"], "copies after the wipe")
    findings.equal(withPin.clips.map(\.title), ["secret", "older"], "copies after the wipe of a pinned one")
    await desk.leave()
}

@MainActor
func aLateCopyTakesNothing(_ findings: Findings) async throws {
    let desk = await Desk()
    try await desk.does(.copyText("kept"))
    _ = try await desk.nextCopy()
    try await desk.keepsLooking(while: .clearAndCopyLater("written late", pause: 3))
    findings.equal(try await desk.nextCopy().clip.title, "written late", "the event after a clear and a late copy")
    await desk.leave()
}

@MainActor
func aWipeOfASkippedCopyTakesNothing(_ findings: Findings) async throws {
    let desk = await Desk()
    try await desk.does(.copyText("kept"))
    _ = try await desk.nextCopy()
    try await desk.does(.copyText("skipped secret", marked: "org.nspasteboard.ConcealedType"))
    try await desk.getsWiped()
    try await desk.does(.copyText("control"))
    findings.equal(try await desk.nextCopy().clip.title, "control", "the event after the wipe of a skipped copy")
    await desk.leave()
}

@MainActor
func aWipeOfMentrasCopyTakesNothing(_ findings: Findings) async throws {
    let desk = await Desk()
    try await desk.does(.copyText("kept"))
    await desk.board.put(try await desk.nextCopy().contents, from: nil)
    try await desk.getsWiped()
    try await desk.does(.copyText("control"))
    findings.equal(try await desk.nextCopy().clip.title, "control", "the event after the wipe of what Mentra put there")
    await desk.leave()
}

@MainActor
func limitsSpareThePins(_ findings: Findings) async throws {
    var history = ClipHistory()
    let pins = [clip("pin 1"), clip("pin 2")]
    for pin in pins { history.pin(history.add(pin, limit: 3)!) }
    for number in 1...5 { _ = history.add(clip("\(number)"), limit: 3) }
    findings.equal(history.recent.map(\.title), ["5", "4", "3"], "the newest three")
    findings.equal(history.pinned.map(\.title), ["pin 1", "pin 2"], "pins")
    history.unpin(pins[0].id)
    findings.equal(history.recent.map(\.title), ["pin 1", "5", "4", "3"], "an unpinned copy goes to the front")
    history.trim(to: 2)
    findings.equal(history.clips.map(\.title), ["pin 2", "pin 1", "5"], "copies after a lower limit")

    var heavy = ClipHistory()
    heavy.pin(heavy.add(clip("big pin", size: 400_000_000), limit: 50)!)
    for number in 1...4 { _ = heavy.add(clip("big \(number)", size: 200_000_000), limit: 50) }
    findings.equal(heavy.clips.map(\.title), ["big pin", "big 4", "big 3"], "copies of 200 MB each")
}

@MainActor
func vaultRemembersAndHides(_ findings: Findings) async throws {
    let folder = scratch.appending(path: "remembers"), keychain = MemoryKeychain()
    let empty = await ClipVault(folder: folder, key: keychain.key).open()
    findings.check(empty.clips.isEmpty && keychain.loads == 0, "a Mac without a vault touched the keychain")

    let vault = ClipVault(folder: folder, key: keychain.key), secrets = ["Rua das Flores, 120", "brew upgrade --cask mentra"]
    var history = ClipHistory()
    let ids = secrets.map { history.add(Clip(contents($0), from: "com.apple.Notes", at: .now)!, limit: 50)! }
    for (secret, id) in zip(secrets, ids) { await vault.store(contents(secret), for: id) }
    history.pin(ids[0])
    await vault.save(history)

    let next = ClipVault(folder: folder, key: keychain.key)
    findings.equal(await next.open(), history, "the history after a restart")
    for (secret, id) in zip(secrets, ids) { findings.equal(await next.contents(of: id), contents(secret), "the contents after a restart") }
    let written = files(in: folder)
    findings.equal(written.count, 3, "files")
    for (name, data) in written {
        for plain in secrets + ["com.apple.Notes"] where data.range(of: Data(plain.utf8)) != nil {
            findings.check(false, "\(name) holds \"\(plain)\" in plain text")
        }
        if let key = keychain.saved { findings.check(data.range(of: key) == nil, "\(name) holds the key") }
    }
}

@MainActor
func vaultSurvivesItsKeychain(_ findings: Findings) async throws {
    func filled(_ name: String) async -> (URL, MemoryKeychain, ClipHistory) {
        let folder = scratch.appending(path: name), keychain = MemoryKeychain(), vault = ClipVault(folder: folder, key: keychain.key)
        var history = ClipHistory()
        await vault.store(contents("old"), for: history.add(Clip(contents("old"), from: nil, at: .now)!, limit: 50)!)
        await vault.save(history)
        return (folder, keychain, history)
    }
    func keepsOne(_ vault: ClipVault, _ text: String) async -> (Clip.ID, ClipHistory) {
        var history = ClipHistory()
        let id = history.add(Clip(contents(text), from: nil, at: .now)!, limit: 50)!
        await vault.store(contents(text), for: id)
        await vault.save(history)
        return (id, history)
    }

    let (lost, lostKeychain, _) = await filled("lost key")
    lostKeychain.forget()
    let reborn = ClipVault(folder: lost, key: lostKeychain.key), leftBehind = files(in: lost)
    findings.check(await reborn.open().clips.isEmpty, "a vault without its key opened with copies")
    findings.check(files(in: lost) == leftBehind, "opening a vault without its key changed the files")
    findings.check(await !reborn.isLocked, "a vault without its key is locked")
    let (_, saved) = await keepsOne(reborn, "new")
    findings.equal(await ClipVault(folder: lost, key: lostKeychain.key).open(), saved, "what a vault without its key saved afterwards")

    for (name, damage) in [("failing keychain", false), ("damaged index", true)] {
        let (folder, keychain, history) = await filled(name)
        if damage { try Data("not a vault".utf8).write(to: folder.appending(path: "index")) } else { keychain.setBroken(true) }
        let before = files(in: folder), vault = ClipVault(folder: folder, key: keychain.key)
        findings.check(await vault.open().clips.isEmpty, "\(name): opened with copies")
        findings.check(await vault.isLocked, "\(name): not locked")
        let (id, _) = await keepsOne(vault, "this session")
        findings.equal(await vault.contents(of: id), contents("this session"), "\(name): contents of this session")
        findings.check(files(in: folder) == before, "\(name): the files changed")
        keychain.setBroken(false)
        if !damage { findings.equal(await ClipVault(folder: folder, key: keychain.key).open(), history, "\(name): the history once the keychain works") }
        await vault.deleteAll()
        findings.check(await !vault.isLocked, "\(name): still locked after deleting everything")
        findings.check(files(in: folder).isEmpty && keychain.saved == nil, "\(name): something is left after deleting everything")
        let (_, fresh) = await keepsOne(vault, "fresh")
        findings.equal(await ClipVault(folder: folder, key: keychain.key).open(), fresh, "\(name): what it saved after deleting everything")
    }
}

@MainActor
func strayFilesGo(_ findings: Findings) async throws {
    let folder = scratch.appending(path: "stray"), vault = ClipVault(folder: folder, key: MemoryKeychain().key)
    var history = ClipHistory()
    let gone = history.add(clip("gone"), limit: 50)!, stays = history.add(clip("stays"), limit: 50)!
    for id in [gone, stays, UUID()] { await vault.store(contents("text"), for: id) }
    try Data("half a write".utf8).write(to: folder.appending(path: ".index.half"))
    await vault.save(history)
    findings.equal(Set(files(in: folder).keys), ["index", gone.uuidString, stays.uuidString], "files after a save")
    history.remove(gone)
    await vault.save(history)
    findings.equal(Set(files(in: folder).keys), ["index", stays.uuidString], "files after a removal")
}

@MainActor
func aCopyWaitsForRoom(_ findings: Findings) async throws {
    let folder = scratch.appending(path: "no room"), keychain = MemoryKeychain(), vault = ClipVault(folder: folder, key: keychain.key)
    var history = ClipHistory()
    let saved = history.add(clip("saved"), limit: 50)!, waiting = history.add(clip("waiting"), limit: 50)!
    await vault.store(contents("saved"), for: saved)
    let obstacle = folder.appending(path: waiting.uuidString)
    try FileManager.default.createDirectory(at: obstacle.appending(path: "in the way"), withIntermediateDirectories: true)
    await vault.store(contents("waiting"), for: waiting)
    await vault.save(history)
    findings.equal(await vault.contents(of: waiting), contents("waiting"), "the contents while there is no room")
    findings.equal(await ClipVault(folder: folder, key: keychain.key).open().clips.map(\.title), ["saved"], "the saved history while there is no room")
    try FileManager.default.removeItem(at: obstacle)
    await vault.save(history)
    let next = ClipVault(folder: folder, key: keychain.key)
    findings.equal(await next.open(), history, "the saved history once there is room")
    findings.equal(await next.contents(of: waiting), contents("waiting"), "the saved contents once there is room")
}

@MainActor
func hugeCopiesAreSkipped(_ findings: Findings) async throws {
    let desk = await Desk(sizeLimit: 1000)
    try await desk.does(.copyText(String(repeating: "x", count: 1001)))
    try await desk.does(.copyText(String(repeating: "y", count: 1000)))
    let recorded = try await desk.nextCopy().clip
    findings.equal(recorded.title, String(repeating: "y", count: 300), "the title of the first recorded copy")
    findings.equal(recorded.size, 1000, "its size")
    await desk.leave()
}

@MainActor
func ownCopiesAreNotNew(_ findings: Findings) async throws {
    let desk = await Desk()
    try await otherApp(.copyText("copied right before"), on: desk.name)
    await desk.board.put(contents("from Mentra"), from: "com.apple.Notes")
    findings.equal(try await otherApp(.paste, on: desk.name).text, "from Mentra", "the text on the board")
    let isPut = await desk.board.put(contents("too late"), from: nil, before: .now)
    findings.check(!isPut, "a copy counts as put after its deadline")
    findings.equal(try await otherApp(.paste, on: desk.name).text, "from Mentra", "the text on the board after a late click")
    await desk.look()
    try await Task.sleep(for: .seconds(0.8))
    try await desk.does(.copyText("from another app"))
    findings.equal(try await desk.nextCopy().clip.title, "copied right before", "the copy that Mentra replaced")
    findings.equal(try await desk.nextCopy().clip.title, "from another app", "the copy after Mentra's own")
    await desk.leave()
}

@MainActor
func copiedFilesStayClosed(_ findings: Findings) async throws {
    let folder = scratch.appending(path: "closed"), file = folder.appending(path: "Diário.txt")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data("private".utf8).write(to: file)
    findings.equal(try await endWithoutTheRightToRead(file, doing: "record"), "exit 0", "recording a file and its folder")
    findings.equal(try await endWithoutTheRightToRead(file, doing: "read"), "killed by signal \(SIGKILL)", "the control that reads the file")
}

@MainActor
func pasteKeyFollowsTheLayout(_ findings: Findings) async throws {
    for (layout, key) in [("US", 9), ("French", 9), ("Dvorak", 47), ("DVORAK-QWERTYCMD", 9)] as [(String, CGKeyCode)] {
        let filter = [kTISPropertyInputSourceID: "com.apple.keylayout.\(layout)"] as CFDictionary
        let found: Unmanaged<CFArray>? = TISCreateInputSourceList(filter, true)
        guard let source = (found?.takeRetainedValue() as? [TISInputSource])?.first else {
            findings.check(false, "macOS has no layout \(layout)")
            continue
        }
        findings.equal(PasteKey.keyCode(typing: "v", in: source), key, layout)
    }
}

let expectations: [(claim: String, holds: @MainActor (Findings) async throws -> Void)] = [
    ("Text is recorded once under its first line, and blank text is not", textIsRecordedOnce),
    ("Styled text comes back with the same RTF", styledTextKeepsItsStyle),
    ("An address is a link, and a sentence with an address is text", addressesAreLinks),
    ("A picture is recorded as PNG and comes back at its size", picturesBecomePNG),
    ("Files come back as the same files", filesComeBack),
    ("The same words are one clip, in front or in place among the pins", sameWordsAreOneClip),
    ("What a password app, a private window or an extension copies is skipped", passwordsAreSkipped),
    ("A password stays out when the next app comes to the front at once", quickSwitchKeepsThePasswordOut),
    ("What an app wipes is forgotten, and nothing else", wipedCopiesAreForgotten),
    ("The limits keep the newest and spare the pins", limitsSpareThePins),
    ("A second vault gives back everything, and no file holds plain text", vaultRemembersAndHides),
    ("The vault survives a lost key, a failing keychain and a damaged index", vaultSurvivesItsKeychain),
    ("Files that the history does not name go with the next save", strayFilesGo),
    ("A copy above the size limit is skipped", hugeCopiesAreSkipped),
    ("What Mentra puts on the clipboard is not a new copy", ownCopiesAreNotNew),
    ("The paste key follows the keyboard layout", pasteKeyFollowsTheLayout),
    ("A copied file is not opened", copiedFilesStayClosed),
    ("A copy that cannot be saved waits outside the saved history", aCopyWaitsForRoom),
]

let checks = expectations.map { expectation in
    Task { @MainActor in
        let findings = Findings()
        do { try await expectation.holds(findings) } catch { findings.check(false, "\(error)") }
        return findings.problems
    }
}
setbuf(stdout, nil)
var failures = 0
for (index, check) in checks.enumerated() {
    let problems = await check.value
    print("\(problems.isEmpty ? "pass" : "FAIL")  \(index + 1). \(expectations[index].claim)")
    for problem in problems { print("        \(problem)") }
    if !problems.isEmpty { failures += 1 }
}
try? FileManager.default.removeItem(at: scratch)
print("\(expectations.count - failures) of \(expectations.count) expectations hold")
exit(failures == 0 ? 0 : 1)
