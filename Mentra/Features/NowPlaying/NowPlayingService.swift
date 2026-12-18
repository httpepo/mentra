import Foundation
import Observation

/// Placeholder: the Now Playing feature replaces this file.
@MainActor
@Observable
final class NowPlayingService {
    /// Non-nil while music should hold the compact island open.
    var activity: ActivityCandidate? { nil }

    func start() {}
}
