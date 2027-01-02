import AppKit

actor ClipboardBoard {
    enum Event: Sendable {
        case copied(Clip, ClipContents)
        case wiped
        case refused
    }

    private enum State {
        case known(change: Int)
        case open(Sight)
    }

    private struct Sight {
        let change: Int
        let types: Set<String>
        var app: String?
        var since = ContinuousClock.now
        var isTaken = false
    }

    private static let plainText: Set<String> = ["public.utf8-plain-text", "NSStringPboardType"]
    private static let timeToFinishWriting = Duration.milliseconds(100)
    private static let timeToAddMarks = Duration.seconds(2)
    private static let timeToStartWriting = Duration.seconds(5)

    nonisolated let events: AsyncStream<Event>
    let board: NSPasteboard
    private let sizeLimit: Int
    private let news: AsyncStream<Event>.Continuation
    private let queue = DispatchSerialQueue(label: "app.mentra.clipboard", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var frontApp: String?
    private var state = State.known(change: 0)
    private var recorded: Int?
    private var isRefused = false

    init(_ name: NSPasteboard.Name, sizeLimit: Int = 50_000_000) {
        board = NSPasteboard(name: name)
        self.sizeLimit = sizeLimit
        (events, news) = AsyncStream.makeStream()
    }

    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    func watch(frontApp: String?) {
        guard timer == nil else { return }
        self.frontApp = frontApp
        start(from: board.changeCount)
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.setEventHandler { [weak self] in self?.assumeIsolated { $0.tick() } }
        self.timer = timer
        lookAgain(in: 0.5)
        timer.activate()
    }

    func rest() {
        timer?.cancel()
        timer = nil
    }

    func frontAppChanged(to app: String?) {
        look()
        frontApp = app
    }

    func put(_ contents: ClipContents, from source: String?, before deadline: ContinuousClock.Instant) -> Bool {
        look(isLastChance: true)
        guard .now < deadline else { return false }
        start(from: board.clearContents())
        board.writeObjects(contents.items.map(\.pasteboardObject))
        board.setString(source ?? "", forType: .source)
        return true
    }

    private func start(from change: Int) {
        state = .known(change: change)
        recorded = nil
    }

    private func lookAgain(in seconds: Double) {
        timer?.schedule(deadline: .now() + seconds, repeating: 0.5, leeway: .milliseconds(100))
    }

    private func tick() {
        guard !NSRunningApplication.current.isActive else { return }
        look()
    }

    private func look(isLastChance: Bool = false) {
        guard timer != nil else { return }
        let change = board.changeCount
        if case .known(change) = state { return }
        var sight = Sight(change: change, types: typesOnBoard, app: frontApp)
        if case .open(let last) = state, last.change == change {
            sight.app = last.app
            if last.types == sight.types { sight = last }
        }
        let age = sight.since.duration(to: .now), isCleared = sight.types.isEmpty
        if !sight.isTaken {
            if isCleared ? age >= Self.timeToStartWriting : isLastChance || age >= Self.timeToFinishWriting {
                sight.isTaken = take(sight)
            } else if !isCleared {
                lookAgain(in: 0.1)
            }
        }
        let isFinal = sight.isTaken && !isCleared && age >= Self.timeToAddMarks
        state = isFinal ? .known(change: change) : .open(sight)
    }

    private func take(_ sight: Sight) -> Bool {
        let copy = copy(at: sight)
        guard board.changeCount == sight.change, typesOnBoard == sight.types else { return false }
        if let copy {
            recorded = sight.change
            news.yield(.copied(copy.clip, copy.contents))
        } else {
            let isTakenBack = recorded == (isWiped(sight) ? sight.change - 1 : sight.change)
            recorded = nil
            if isTakenBack { news.yield(.wiped) }
        }
        return true
    }

    private func isWiped(_ sight: Sight) -> Bool {
        if sight.types.isEmpty { return true }
        guard !isRefused, sight.types.isSubset(of: Self.plainText) else { return false }
        return board.string(forType: .string)?.allSatisfy { $0 == "\0" } == true
    }

    private func copy(at sight: Sight) -> (clip: Clip, contents: ClipContents)? {
        guard !sight.types.isEmpty, !ClipPolicy.skips(types: sight.types, from: sight.app), mayRead() else { return nil }
        let source = board.string(forType: .source).map { $0.isEmpty ? nil : $0 } ?? sight.app
        guard !ClipPolicy.skips(types: sight.types, from: source, on: board.string(forType: .page)), let contents = read(),
              let clip = Clip(contents, from: source, at: .now) else { return nil }
        return (clip, contents)
    }

    private var typesOnBoard: Set<String> {
        let types = Set((board.types ?? []).map(\.rawValue))
        return !types.isEmpty && board.staysOutOfHistories ? types.union([ClipPolicy.concealed]) : types
    }

    private func mayRead() -> Bool {
        guard #available(macOS 15.4, *) else { return true }
        let isAllowed = [.default, .alwaysAllow].contains(board.accessBehavior)
        if !isAllowed, !isRefused { news.yield(.refused) }
        isRefused = !isAllowed
        return isAllowed
    }

    private func read() -> ClipContents? {
        var items: [[ClipContents.Flavor]] = [], size = 0
        for item in board.pasteboardItems ?? [] {
            var flavors: [ClipContents.Flavor] = []
            for type in item.typesToKeep {
                guard let flavor = item.flavor(type) else { continue }
                size += flavor.data.count
                guard size <= sizeLimit else { return nil }
                flavors.append(flavor)
            }
            if !flavors.isEmpty { items.append(flavors) }
        }
        return ClipContents(items: items)
    }
}

private extension NSPasteboard {
    var staysOutOfHistories: Bool {
        let question = NSSelectorFromString("_shouldExcludeFromHistory")
        guard responds(to: question) else { return false }
        typealias Answer = @convention(c) (NSPasteboard, Selector) -> Bool
        return unsafeBitCast(method(for: question), to: Answer.self)(self, question)
    }
}

private extension NSPasteboard.PasteboardType {
    static let source = Self("org.nspasteboard.source")
    static let page = Self("org.chromium.source-url")
    static let urlName = Self("public.url-name")
    static let texts: Set<Self> = [.string, .rtf, .rtfd, .html, .tabularText, .URL, urlName]
    static let pictures: [Self] = [.png, .tiff, Self("public.jpeg"), Self("public.heic")]
}

private extension NSPasteboardItem {
    var typesToKeep: [NSPasteboard.PasteboardType] {
        if types.contains(.fileURL) { return [.fileURL] }
        let picture = NSPasteboard.PasteboardType.pictures.first(where: types.contains)
        let isText = (types.contains(.rtf) || types.contains(.html)) && string(forType: .string)?.visiblePart != nil
        if let picture, !isText { return [picture] }
        return types.filter(NSPasteboard.PasteboardType.texts.contains)
    }

    func flavor(_ type: NSPasteboard.PasteboardType) -> ClipContents.Flavor? {
        guard let data = data(forType: type) else { return nil }
        if type == .fileURL {
            return NSURL(dataRepresentation: data, relativeTo: nil).filePathURL.map {
                ClipContents.Flavor(type: type.rawValue, data: Data($0.absoluteString.utf8))
            }
        }
        if NSPasteboard.PasteboardType.pictures.contains(type), type != .png {
            return data.convertedToPNG().map { ClipContents.Flavor(type: NSPasteboard.PasteboardType.png.rawValue, data: $0) }
        }
        return ClipContents.Flavor(type: type.rawValue, data: data)
    }
}

private extension [ClipContents.Flavor] {
    var pasteboardObject: NSPasteboardWriting {
        if let file = first(where: { $0.type == NSPasteboard.PasteboardType.fileURL.rawValue }) {
            return NSURL(dataRepresentation: file.data, relativeTo: nil)
        }
        let item = NSPasteboardItem()
        for flavor in self { item.setData(flavor.data, forType: NSPasteboard.PasteboardType(flavor.type)) }
        return item
    }
}
