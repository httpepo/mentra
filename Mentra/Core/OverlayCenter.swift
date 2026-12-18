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
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(kind.duration))
            guard !Task.isCancelled else { return }
            self?.current = nil
        }
    }

    func dismiss() {
        dismissTask?.cancel()
        current = nil
    }
}
