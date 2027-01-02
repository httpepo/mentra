import AppKit
import Observation

enum PermissionStatus {
    case notAsked, allowed, denied
}

@MainActor
struct Permission: Identifiable {
    enum Source {
        case quick(@MainActor () -> PermissionStatus)
        case slow(@Sendable () -> PermissionStatus)
    }

    let name: String
    let page: String
    let steps: String
    fileprivate let source: Source
    fileprivate let ask: @MainActor () async -> Void

    init(_ name: String, page: String, steps: String = "In System Settings, turn on Mentra.",
         status source: Source, ask: @escaping @MainActor () async -> Void) {
        self.name = name
        self.page = page
        self.steps = steps
        self.source = source
        self.ask = ask
    }

    nonisolated var id: String { page }
    var status: PermissionStatus { Permissions.shared.status(of: self) }
    var isAllowed: Bool { status == .allowed }

    func allow() {
        Task { await Permissions.shared.allow(self) }
    }
}

@MainActor
@Observable
final class Permissions {
    static let shared = Permissions()
    static let didRefresh = Notification.Name("app.mentra.permissionsDidRefresh")

    @ObservationIgnored var open: (URL) -> Void = { NSWorkspace.shared.open($0) }
    @ObservationIgnored var doubleClick = Duration.seconds(1)
    @ObservationIgnored private var clicks: [Permission.ID: ContinuousClock.Instant] = [:]
    @ObservationIgnored private var asked: Set<Permission.ID> = []
    @ObservationIgnored private var slow: [Permission.ID: SlowAnswer] = [:]
    @ObservationIgnored private var controlList: ControlListObserver?
    private var refreshes = 0

    private struct SlowAnswer {
        let permission: Permission
        var status = PermissionStatus.notAsked
        var lastLook = 0
        var answeredLook = 0
        var lookedAt = ContinuousClock.now

        var isFresh: Bool { lookedAt.duration(to: .now) < .seconds(1) }
    }

    private init() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        controlList = ControlListObserver { [weak self] in self?.refresh() }
    }

    func status(of permission: Permission) -> PermissionStatus {
        _ = refreshes
        #if DEBUG
        if let pretended = pretended[permission.id] { return pretended }
        #endif
        switch permission.source {
        case .quick(let read):
            return read()
        case .slow:
            let known = slow[permission.id]
            if known?.isFresh != true {
                slow[permission.id, default: SlowAnswer(permission: permission)].lookedAt = .now
                Task { await look(at: permission) }
            }
            return known?.status ?? .notAsked
        }
    }

    func refresh() {
        tellEveryone()
        for answer in slow.values { Task { await look(at: answer.permission) } }
    }

    private func tellEveryone() {
        refreshes += 1
        NotificationCenter.default.post(name: Self.didRefresh, object: nil)
    }

    @discardableResult private func look(at permission: Permission) async -> PermissionStatus {
        guard case .slow(let read) = permission.source else { return status(of: permission) }
        var answer = slow[permission.id] ?? SlowAnswer(permission: permission)
        answer.lastLook += 1
        answer.lookedAt = .now
        slow[permission.id] = answer
        let look = answer.lastLook
        let status = await Task.detached(priority: .userInitiated) { read() }.value
        guard let known = slow[permission.id], known.answeredLook < look else { return status }
        slow[permission.id]?.answeredLook = look
        slow[permission.id]?.status = status
        if known.status != status { tellEveryone() }
        return status
    }

    func allow(_ permission: Permission) async {
        #if DEBUG
        if let pretended = pretended[permission.id] { return allowPretended(permission, pretended) }
        #endif
        let now = ContinuousClock.now
        if let last = clicks.updateValue(now, forKey: permission.id), last.duration(to: now) < doubleClick { return }
        switch await look(at: permission) {
        case .allowed:
            break
        case .notAsked where asked.insert(permission.id).inserted:
            await permission.ask()
        case .notAsked:
            openPage(of: permission)
        case .denied:
            await permission.ask()
            openPage(of: permission)
        }
        refresh()
    }

    private func openPage(of permission: Permission) {
        open(URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?\(permission.page)")!)
    }

    #if DEBUG
    @ObservationIgnored private var pretended: [Permission.ID: PermissionStatus] = [:]

    func isPretending(_ permission: Permission) -> Bool { pretended[permission.id] != nil }

    func pretend(_ status: PermissionStatus?, page: String) {
        pretended[page] = status
        refresh()
    }

    private func allowPretended(_ permission: Permission, _ status: PermissionStatus) {
        if status == .denied { return NSLog("Mentra debug: opens \(permission.page) in System Settings") }
        pretend(.allowed, page: permission.page)
    }
    #endif
}

private final class ControlListObserver: NSObject {
    private let action: @MainActor () -> Void

    init(action: @escaping @MainActor () -> Void) {
        self.action = action
        super.init()
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(listChanged), name: Notification.Name("com.apple.accessibility.api"),
            object: nil, suspensionBehavior: .deliverImmediately)
    }

    deinit {
        DistributedNotificationCenter.default().removeObserver(self)
    }

    @objc private func listChanged() {
        DispatchQueue.main.async { MainActor.assumeIsolated { self.action() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { MainActor.assumeIsolated { self.action() } }
    }
}
