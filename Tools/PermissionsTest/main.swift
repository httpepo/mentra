import AppKit
import Observation

@MainActor
final class FakeMac {
    enum Dialog {
        case answered(PermissionStatus), missing, leftOpen
    }

    var status: PermissionStatus
    private(set) var events: [String] = []
    private let dialog: Dialog
    private let source: Permission.Source?
    private let page = "Privacy_Test\(UUID().uuidString)"

    init(_ status: PermissionStatus, dialog: Dialog = .missing, source: Permission.Source? = nil) {
        self.status = status
        self.dialog = dialog
        self.source = source
    }

    lazy var permission = Permission("Test", page: page, status: source ?? .quick { self.status }, ask: {
        self.events.append("asks")
        switch self.dialog {
        case .answered(let answer): self.status = answer
        case .missing: break
        case .leftOpen: await withUnsafeContinuation { (_: UnsafeContinuation<Void, Never>) in }
        }
    })

    func click(atOnce isDoubleClick: Bool = false) async {
        Permissions.shared.doubleClick = isDoubleClick ? .seconds(1) : .zero
        Permissions.shared.open = { self.events.append($0.absoluteString.hasSuffix("?\(self.page)") ? "opens its page" : "opens \($0)") }
        let click = Task { await Permissions.shared.allow(permission) }
        if case .leftOpen = dialog {
            for _ in 0..<20 { await Task.yield() }
        } else {
            await click.value
        }
    }
}

final class SlowService: @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [(status: PermissionStatus, seconds: Double)]
    private(set) var wasAskedOnMain = false
    private(set) var questions = 0

    init(_ answers: (status: PermissionStatus, seconds: Double)...) { self.answers = answers }

    func answer() -> PermissionStatus {
        let next = lock.withLock {
            questions += 1
            if Thread.isMainThread { wasAskedOnMain = true }
            return answers.count > 1 ? answers.removeFirst() : answers[0]
        }
        Thread.sleep(forTimeInterval: next.seconds)
        return next.status
    }
}

@MainActor
final class Screen {
    private(set) var updates = 0
    private(set) var shown: PermissionStatus
    private let permission: Permission

    init(_ permission: Permission) {
        self.permission = permission
        shown = permission.status
        draw()
    }

    private func draw() {
        shown = withObservationTracking { permission.status } onChange: {
            MainActor.assumeIsolated { self.updates += 1 }
            Task { @MainActor in self.draw() }
        }
    }

    func settle() async {
        for _ in 0..<20 { await Task.yield() }
    }
}

typealias Check = @MainActor () async -> [(what: String, holds: Bool)]

let expectations: [(claim: String, check: Check)] = [
    ("A permission that macOS gives unheard is allowed at the next look", {
        let mac = FakeMac(.notAsked)
        let before = mac.permission.status
        mac.status = .allowed
        return [("not asked at first", before == .notAsked), ("allowed afterwards", mac.permission.isAllowed)]
    }),
    ("A screen follows a change when Mentra becomes active", {
        let mac = FakeMac(.denied), screen = Screen(mac.permission)
        mac.status = .allowed
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        await screen.settle()
        return [("drawn again", screen.updates > 0), ("shows allowed", screen.shown == .allowed)]
    }),
    ("A click on a permission that macOS already gave asks nothing and updates the screen", {
        let mac = FakeMac(.notAsked), screen = Screen(mac.permission)
        mac.status = .allowed
        await mac.click()
        await screen.settle()
        return [("asks nothing, opens nothing", mac.events.isEmpty), ("shows allowed", screen.shown == .allowed)]
    }),
    ("The first click lets macOS ask, and the screen shows the answer", {
        let mac = FakeMac(.notAsked, dialog: .answered(.allowed)), screen = Screen(mac.permission)
        await mac.click()
        await screen.settle()
        return [("only asks", mac.events == ["asks"]), ("shows allowed", screen.shown == .allowed)]
    }),
    ("A refusal in the dialog opens no page on its own", {
        let mac = FakeMac(.notAsked, dialog: .answered(.denied)), screen = Screen(mac.permission)
        await mac.click()
        await screen.settle()
        return [("only asks", mac.events == ["asks"]), ("shows denied", screen.shown == .denied)]
    }),
    ("When macOS shows no dialog, the second click opens the page", {
        let mac = FakeMac(.notAsked, dialog: .missing)
        await mac.click()
        await mac.click()
        return [("asks once, then opens its page", mac.events == ["asks", "opens its page"])]
    }),
    ("A double-click asks once and opens nothing beside the dialog", {
        let mac = FakeMac(.notAsked, dialog: .leftOpen)
        await mac.click(atOnce: true)
        await mac.click(atOnce: true)
        return [("only asks", mac.events == ["asks"])]
    }),
    ("A dialog that nobody answers does not block the next click", {
        let mac = FakeMac(.notAsked, dialog: .leftOpen)
        await mac.click()
        await mac.click()
        return [("asks once, then opens its page", mac.events == ["asks", "opens its page"])]
    }),
    ("A refused permission asks first, because macOS lists who asked, and then opens its page", {
        let mac = FakeMac(.denied)
        await mac.click()
        return [("asks, then opens its page", mac.events == ["asks", "opens its page"])]
    }),
    ("A slow answer never holds up the screen, and shows when it arrives", {
        let service = SlowService((.allowed, 0.15)), mac = FakeMac(.notAsked, source: .slow { service.answer() })
        let start = ContinuousClock.now, screen = Screen(mac.permission), wait = start.duration(to: .now)
        let first = screen.shown
        try? await Task.sleep(for: .milliseconds(300))
        await screen.settle()
        return [("drawn at once", wait < .milliseconds(50)), ("not asked until it arrives", first == .notAsked),
                ("shows allowed", screen.shown == .allowed), ("asked off the main thread", !service.wasAskedOnMain)]
    }),
    ("A slow permission is asked again when Mentra becomes active", {
        let service = SlowService((.denied, 0), (.allowed, 0)), mac = FakeMac(.notAsked, source: .slow { service.answer() })
        let screen = Screen(mac.permission)
        try? await Task.sleep(for: .milliseconds(60))
        await screen.settle()
        let before = screen.shown
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        try? await Task.sleep(for: .milliseconds(60))
        await screen.settle()
        return [("denied before", before == .denied), ("allowed after", screen.shown == .allowed)]
    }),
    ("A slow permission is asked again when a screen opens, because the island never makes Mentra active", {
        let service = SlowService((.denied, 0), (.allowed, 0)), mac = FakeMac(.notAsked, source: .slow { service.answer() })
        let first = Screen(mac.permission)
        try? await Task.sleep(for: .milliseconds(1100))
        await first.settle()
        let before = first.shown, second = Screen(mac.permission)
        try? await Task.sleep(for: .milliseconds(60))
        await second.settle()
        return [("denied at first", before == .denied), ("allowed when opened again", second.shown == .allowed)]
    }),
    ("A screen that draws often asks a slow question once a second at most", {
        let service = SlowService((.denied, 0)), mac = FakeMac(.notAsked, source: .slow { service.answer() })
        for _ in 0..<30 {
            _ = mac.permission.status
            try? await Task.sleep(for: .milliseconds(10))
        }
        return [("one question", service.questions == 1)]
    }),
    ("A late answer does not replace a newer one", {
        let service = SlowService((.denied, 0.2), (.allowed, 0)), mac = FakeMac(.notAsked, source: .slow { service.answer() })
        let screen = Screen(mac.permission)
        try? await Task.sleep(for: .milliseconds(40))
        Permissions.shared.refresh()
        try? await Task.sleep(for: .milliseconds(300))
        await screen.settle()
        return [("asked twice", service.questions == 2), ("shows the newer answer", screen.shown == .allowed)]
    }),
    ("A click waits for the slow answer before it asks anything", {
        let service = SlowService((.allowed, 0.1)), mac = FakeMac(.notAsked, source: .slow { service.answer() })
        await mac.click()
        return [("asks nothing, opens nothing", mac.events.isEmpty), ("allowed", mac.permission.isAllowed)]
    }),
    ("Every click tells the services to look again", {
        let mac = FakeMac(.denied)
        var heard = 0
        let listener = NotificationCenter.default.addObserver(forName: Permissions.didRefresh, object: nil, queue: nil) { _ in heard += 1 }
        await mac.click()
        NotificationCenter.default.removeObserver(listener)
        return [("heard once", heard == 1)]
    }),
]

var failures = 0
for (index, expectation) in expectations.enumerated() {
    let problems = await expectation.check().filter { !$0.holds }
    print("\(problems.isEmpty ? "pass" : "FAIL")  \(index + 1). \(expectation.claim)")
    for problem in problems { print("        not true: \(problem.what)") }
    if !problems.isEmpty { failures += 1 }
}
print("\(expectations.count - failures) of \(expectations.count) expectations hold")
exit(failures == 0 ? 0 : 1)
