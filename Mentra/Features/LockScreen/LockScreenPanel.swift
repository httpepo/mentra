import AppKit
import SwiftUI

final class LockScreenPanel: NSPanel {
    private let nowPlaying: NowPlayingService
    private let content: CardHostingView

    init(nowPlaying: NowPlayingService) {
        self.nowPlaying = nowPlaying
        content = CardHostingView(rootView: LiveCard(nowPlaying: nowPlaying, scale: 1))
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none
        collectionBehavior = [.stationary, .ignoresCycle, .fullScreenAuxiliary]
        content.sizingOptions = []
        contentView = content
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func place(_ geometry: CardGeometry) {
        if frame != geometry.frame { setFrame(geometry.frame, display: true) }
        if content.rootView.scale != geometry.scale {
            content.rootView = LiveCard(nowPlaying: nowPlaying, scale: geometry.scale)
        }
    }
}

private final class CardHostingView: NSHostingView<LiveCard> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct LiveCard: View {
    let nowPlaying: NowPlayingService
    let scale: CGFloat
    @AppStorage(Prefs.lockScreenShowLyrics) private var showLyrics: Bool

    var body: some View {
        let playback = nowPlaying.playback
        ZStack {
            if let track = playback.track {
                LockScreenCard(playback: playback, lyrics: lyrics(of: track), scale: scale, perform: perform)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .animation(.easeOut(duration: HiddenReason.nothingPlaying.fadeOut), value: playback.track == nil)
    }

    private func lyrics(of track: Track) -> SyncedLyrics? {
        guard showLyrics, case .found(let lyrics)? = nowPlaying.lyrics[track.key] else { return nil }
        return lyrics
    }

    private func perform(_ control: LockScreenCard.Control) {
        switch control {
        case .previous: nowPlaying.previousTrack()
        case .playPause: nowPlaying.togglePlayPause()
        case .next: nowPlaying.nextTrack()
        }
    }
}
