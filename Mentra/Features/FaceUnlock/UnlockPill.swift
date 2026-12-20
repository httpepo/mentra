import AppKit
import SwiftUI

/// What the lock-screen pill shows.
enum PillState: Equatable {
    case ready
    case scanning(LivenessCheck)
    case success
    case failure(ScanFailure, LivenessCheck)
    case lockedOut

    /// Nil when there should be no pill: never while unlocked, and otherwise only while Face Unlock may
    /// work or has just been locked out.
    init?(phase: ScanPhase, verdict: UnlockVerdict, liveness: LivenessCheck) {
        guard verdict != .blocked(.notLocked) else { return nil }
        switch phase {
        case .scanning: self = .scanning(liveness)
        case .matched, .typing, .done: self = .success
        case .failed(let failure): self = .failure(failure, liveness)
        case .idle:
            switch verdict {
            case .allowed: self = .ready
            case .blocked(.lockedOut): self = .lockedOut
            case .blocked: return nil
            }
        }
    }

    var acceptsClick: Bool {
        switch self {
        case .ready, .failure: true
        case .scanning, .success, .lockedOut: false
        }
    }

    var title: String {
        switch self {
        case .ready:
            "Unlock with Face"
        case .scanning(.blink):
            "Look at the camera and blink"
        case .scanning(.headTurn):
            "Look at the camera, turn your head a little"
        case .scanning(.blinkAndHeadTurn):
            "Blink, then turn your head a little"
        case .success:
            "Unlocking…"
        case .failure(let failure, let liveness):
            switch failure {
            case .noFace: "No face found"
            case .notLive where liveness == .headTurn: "No head turn seen. Try again."
            case .notLive: "No blink seen. Try again."
            case .noMatch: "Face not recognized"
            case .cameraUnavailable: "Camera unavailable"
            case .passwordUnavailable: "Couldn't read your saved password"
            case .interrupted: "Face Unlock stopped"
            case .passwordRejected: "Saved password didn't work"
            }
        case .lockedOut:
            "Too many tries. Use your password."
        }
    }
}

/// The pill on the lock screen: a small panel below the notch, above the lock screen's shield.
@MainActor
final class UnlockPillController {
    private static let size = CGSize(width: 380, height: 48)
    private let model = PillModel()
    private let onClick: () -> Void
    private var panel: NSPanel?

    init(onClick: @escaping () -> Void) {
        self.onClick = onClick
    }

    /// Shows `state` and returns whether the panel sits on the lock screen. Attaches the panel on every
    /// call, because the window server forgets the arrangement across some lock and wake cycles.
    func show(_ state: PillState) -> Bool {
        model.state = state
        let panel = panel ?? makePanel()
        self.panel = panel
        if let screen = NSScreen.screens.first(where: \.isBuiltIn) ?? NSScreen.screens.first {
            let notch = NotchMetrics(screen: screen).notch.height
            panel.setFrameOrigin(NSPoint(x: screen.frame.midX - Self.size.width / 2,
                                         y: screen.frame.maxY - notch - 6 - Self.size.height))
        }
        panel.orderFrontRegardless()
        return LockScreenSpace.attach(panel, levelOffset: 6)
    }

    func hide() {
        panel?.orderOut(nil)
    }

    private func makePanel() -> NSPanel {
        let panel = PillPanel(contentRect: NSRect(origin: .zero, size: Self.size),
                              styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        let host = PillHostingView(rootView: PillRoot(model: model, onClick: onClick))
        host.sizingOptions = []
        panel.contentView = host
        return panel
    }
}

/// Borderless and non-activating, and it never becomes key, so the password field keeps the keyboard.
private final class PillPanel: NSPanel {
    override init(contentRect: NSRect, styleMask: NSWindow.StyleMask, backing: NSWindow.BackingStoreType, defer flag: Bool) {
        super.init(contentRect: contentRect, styleMask: styleMask, backing: backing, defer: flag)
        isFloatingPanel = true
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class PillHostingView: NSHostingView<PillRoot> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
@Observable
private final class PillModel {
    var state = PillState.ready
}

private struct PillRoot: View {
    let model: PillModel
    let onClick: () -> Void

    var body: some View {
        UnlockPillView(state: model.state, onClick: onClick)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct UnlockPillView: View {
    let state: PillState
    var onClick: () -> Void = {}
    @State private var shakes = 0

    var body: some View {
        Button(action: onClick) {
            HStack(spacing: 8) {
                PillIcon(state: state)
                    .frame(width: 20, height: 20)
                Text(state.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
            }
            .padding(.leading, 10)
            .padding(.trailing, 15)
            .frame(height: 36)
            .foregroundStyle(.white)
            .background(Capsule(style: .circular).fill(.black.opacity(0.85)))
            .overlay(Capsule(style: .circular).strokeBorder(.white.opacity(0.15), lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(state.acceptsClick)
        .modifier(Shake(phase: CGFloat(shakes)))
        .animation(.snappy(duration: 0.25), value: state)
        .onChange(of: state) { _, newState in
            guard case .failure = newState else { return }
            withAnimation(.linear(duration: 0.45)) { shakes += 1 }
        }
    }
}

private struct PillIcon: View {
    let state: PillState

    var body: some View {
        switch state {
        case .ready:
            Image(systemName: "faceid").font(.system(size: 16, weight: .medium))
        case .scanning:
            ScanRing()
        case .success:
            Image(systemName: "checkmark.circle.fill").font(.system(size: 17)).foregroundStyle(.green)
        case .failure:
            Image(systemName: "exclamationmark.circle.fill").font(.system(size: 17)).foregroundStyle(.orange)
        case .lockedOut:
            Image(systemName: "lock.fill").font(.system(size: 14, weight: .semibold))
        }
    }
}

/// A ring that spins once a second around a dimmed Face ID glyph.
private struct ScanRing: View {
    var body: some View {
        TimelineView(.animation) { context in
            let turn = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1)
            ZStack {
                Image(systemName: "faceid").font(.system(size: 10, weight: .semibold)).opacity(0.75)
                Circle().stroke(.white.opacity(0.2), lineWidth: 2)
                Circle()
                    .trim(from: 0, to: 0.3)
                    .stroke(.green, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(turn * 360))
            }
        }
    }
}

/// Three quick side-to-side shakes each time `phase` animates up by one.
private struct Shake: GeometryEffect {
    var phase: CGFloat

    var animatableData: CGFloat {
        get { phase }
        set { phase = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 7 * sin(phase * .pi * 6), y: 0))
    }
}
