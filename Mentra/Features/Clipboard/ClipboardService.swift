import AppKit
import Observation
import Synchronization
import UniformTypeIdentifiers

extension Prefs {
    static let clipboardEnabled = PrefKey("clipboard.enabled", false)
    static let clipboardLimit = PrefKey("clipboard.limit", 50)
}

struct ClipboardConfig: Equatable {
    var isEnabled: Bool
    var limit: Int

    static var current: ClipboardConfig {
        ClipboardConfig(isEnabled: Prefs.get(Prefs.clipboardEnabled), limit: max(Prefs.get(Prefs.clipboardLimit), 1))
    }
}

enum PasteOutcome {
    case pasted, copied, gone, busy
}

@MainActor
@Observable
final class ClipboardService {
    private(set) var config = ClipboardConfig.current
    private(set) var history = ClipHistory()
    private(set) var isLocked = false

    @ObservationIgnored let board: ClipboardBoard
    @ObservationIgnored private let vault: ClipVault
    @ObservationIgnored private var isOpen = false
    @ObservationIgnored private var lastCopied: Clip.ID?
    @ObservationIgnored private var lastWrite: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let folder = support.appendingPathComponent(Self.bundleID == Self.mentra ? "Mentra/clipboard" : "\(Self.bundleID)/clipboard", isDirectory: true)
        if Self.isPrivate {
            board = ClipboardBoard(NSPasteboard.Name("\(Self.bundleID).clipboard"))
            vault = ClipVault(folder: folder, key: .inMemory())
        } else {
            board = ClipboardBoard(.general)
            vault = ClipVault(folder: folder, key: .inKeychain(KeychainItem(service: "clipboard", account: "key",
                                                                            label: "Mentra Clipboard Key")))
        }
    }

    private static let mentra = "app.mentra.Mentra"
    private static let bundleID = Bundle.main.bundleIdentifier ?? mentra

    #if DEBUG
    static let isPrivate = bundleID != mentra
    #else
    static let isPrivate = false
    #endif

    var hasPage: Bool { config.isEnabled && !history.clips.isEmpty }

    var canPaste: Bool { !Self.isPrivate && Permission.macControl.isAllowed }

    func start() {
        guard observers.isEmpty else { return }
        observe(.default, UserDefaults.didChangeNotification) { service, _ in service.apply(.current) }
        observe(.default, Permissions.didRefresh) { service, _ in service.askWhetherBoardIsRefused() }
        if !Self.isPrivate {
            observe(NSWorkspace.shared.notificationCenter, NSWorkspace.didActivateApplicationNotification) { service, note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                service.frontAppChanged(to: app?.bundleIdentifier)
            }
        }
        Task {
            history = await vault.open()
            isLocked = await vault.isLocked
            isOpen = true
            updateWatch()
            for await event in board.events { take(event) }
        }
    }

    func paste(_ id: Clip.ID) async -> PasteOutcome {
        let outcome = await copy(id)
        guard outcome == .copied, canPaste else { return outcome }
        PasteKey.press()
        return .pasted
    }

    func copy(_ id: Clip.ID) async -> PasteOutcome {
        let deadline = ContinuousClock.now + .seconds(1)
        await lastWrite?.value
        guard let clip = history[id], let contents = await vault.contents(of: id) else { return .gone }
        let (answers, answer) = AsyncStream<Bool>.makeStream()
        Task { answer.yield(await board.put(contents, from: clip.source, before: deadline)) }
        Task { try? await Task.sleep(until: deadline); answer.yield(false) }
        guard await answers.first(where: { _ in true }) == true else { return .busy }
        change { $0.use(id, at: .now) }
        return .copied
    }

    func setPinned(_ isPinned: Bool, _ id: Clip.ID) {
        change { if isPinned { $0.pin(id) } else { $0.unpin(id) } }
    }

    func remove(_ id: Clip.ID) { change { $0.remove(id) } }

    func clearRecent() { change { $0.clearRecent() } }

    func deleteAll() {
        history = ClipHistory()
        write { await $0.deleteAll() }
    }

    func dragProvider(for clip: Clip) -> NSItemProvider {
        switch clip.kind {
        case .files(let files):
            return NSItemProvider(contentsOf: files[0]) ?? NSItemProvider()
        case .link(let url):
            let provider = NSItemProvider(object: url as NSURL)
            provider.registerObject(url.absoluteString as NSString, visibility: .all)
            return provider
        case .text:
            return provider(of: .utf8PlainText, for: clip) { Data($0.text.utf8) }
        case .image:
            let provider = provider(of: .png, for: clip) { $0.picture }
            provider.suggestedName = clip.title
            return provider
        }
    }

    private func provider(of type: UTType, for clip: Clip, _ data: @escaping @Sendable (ClipContents) -> Data?) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: type.identifier, visibility: .all) { [vault] deliver in
            Task.detached { deliver(await vault.contents(of: clip.id).flatMap(data), nil) }
            return nil
        }
        return provider
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name,
                         _ handler: @escaping @MainActor (ClipboardService, Notification) -> Void) {
        observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated { if let self { handler(self, note) } }
        })
    }

    private func apply(_ new: ClipboardConfig) {
        guard new != config else { return }
        let isSwitched = new.isEnabled != config.isEnabled
        config = new
        guard isOpen else { return }
        if isSwitched { updateWatch() }
        if config.isEnabled { change { _ in } }
    }

    private func updateWatch() {
        let app = Self.isPrivate ? nil : NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        Task { if config.isEnabled { await board.watch(frontApp: app) } else { await board.rest() } }
        askWhetherBoardIsRefused()
    }

    func frontAppChanged(to app: String?) {
        Task { await board.frontAppChanged(to: app) }
    }

    private func take(_ event: ClipboardBoard.Event) {
        switch event {
        case .copied(let clip, let contents):
            guard config.isEnabled else { return }
            ClipboardAccess.isRefused = false
            var next = history
            lastCopied = next.add(clip, limit: config.limit)
            if let lastCopied { write { await $0.store(contents, for: lastCopied) } }
            change { $0 = next }
        case .wiped:
            if let lastCopied { change { $0.forget(lastCopied) } }
        case .refused:
            ClipboardAccess.isRefused = true
        }
    }

    private func askWhetherBoardIsRefused() {
        guard config.isEnabled else { return }
        Task { ClipboardAccess.isRefused = await !board.mayRead() }
    }

    private func change(_ edit: (inout ClipHistory) -> Void) {
        var next = history
        edit(&next)
        next.trim(to: config.limit)
        guard next != history else { return }
        history = next
        write { [next] in await $0.save(next) }
    }

    private func write(_ work: @escaping @Sendable (ClipVault) async -> Void) {
        let earlier = lastWrite
        lastWrite = Task { [vault] in
            await earlier?.value
            await work(vault)
            let isLocked = await vault.isLocked
            if isLocked != self.isLocked { self.isLocked = isLocked }
        }
    }
}

private extension VaultKey {
    static func inKeychain(_ item: KeychainItem) -> VaultKey {
        VaultKey(load: { try item.load() }, save: { try item.store($0) }, delete: { item.delete() })
    }

    static func inMemory() -> VaultKey {
        let key = MemoryKey()
        return VaultKey(load: { key.data.withLock { $0 } }, save: { data in key.data.withLock { $0 = data } },
                        delete: { key.data.withLock { $0 = nil } })
    }

    private final class MemoryKey: Sendable {
        let data = Mutex<Data?>(nil)
    }
}
