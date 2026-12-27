import Foundation
import Observation

@MainActor
@Observable
final class OverlayCenter {
    private(set) var current: Overlay?

    var isFocusActive = false

    @ObservationIgnored private var dismissTask: Task<Void, Never>?

    func post(_ overlay: Overlay, force: Bool = false) {
        let kind = overlay.kind
        if !force {
            guard Prefs.get(Prefs.overlayEnabled(kind)) else { return }
            if isFocusActive, kind != .focus, !Prefs.get(Prefs.overlayDuringFocus(kind)) { return }
        }
        current = overlay
        dismissTask?.cancel()
        let lifetime = overlay.lifetime(postedAt: .now)
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(lifetime))
            guard !Task.isCancelled else { return }
            self?.current = nil
        }
    }

    func dismiss() {
        dismissTask?.cancel()
        current = nil
    }

    func dismiss(_ kind: Overlay.Kind) {
        guard current?.kind == kind else { return }
        dismiss()
    }
}
