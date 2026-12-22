import Foundation
import Observation

/// Holds the one overlay the island is showing and dismisses it when its time is up.
/// Every monitor posts here; a newer overlay replaces the current one.
@MainActor
@Observable
final class OverlayCenter {
    private(set) var current: Overlay?

    /// Set by the Focus monitor. While true, kinds the user switched off for Focus are dropped.
    var isFocusActive = false

    @ObservationIgnored private var dismissTask: Task<Void, Never>?

    /// Shows `overlay` unless the user switched its kind off (globally, or while a Focus mode is on).
    /// `force` skips those checks; the Debug menu uses it for previews.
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

    /// Dismisses the current overlay only if it is of `kind`, so a feature can take back its own overlay without
    /// cutting short another's.
    func dismiss(_ kind: Overlay.Kind) {
        guard current?.kind == kind else { return }
        dismiss()
    }
}
