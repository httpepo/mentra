import AppKit
import SwiftUI

/// The borderless, non-activating panel that carries the card. It never becomes key or main, so the password
/// field keeps the keyboard, and a click on a button acts at once without activating Mentra.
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

/// The card with the live song, its lyrics when both lyrics switches are on, and the buttons wired to the
/// playing app. It sits at the bottom of the panel, so a lyric line grows it upward.
private struct LiveCard: View {
    let nowPlaying: NowPlayingService
    let scale: CGFloat
    @AppStorage(Prefs.lockScreenShowLyrics) private var showLyrics: Bool
    /// Music settings own the lyrics lookup.
    @AppStorage(Prefs.showLyrics) private var lyricsLookedUp: Bool

    var body: some View {
        let playback = nowPlaying.playback
        ZStack {
            if let track = playback.track {
                LockScreenCard(playback: playback, lyrics: lyrics(of: track), scale: scale, perform: perform)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        // When the song goes away the card fades out here, and the service orders the panel out after the fade.
        .animation(.easeOut(duration: HiddenReason.nothingPlaying.fadeOut), value: playback.track == nil)
    }

    private func lyrics(of track: Track) -> SyncedLyrics? {
        guard showLyrics, lyricsLookedUp, case .found(let lyrics)? = nowPlaying.lyrics[track.key] else { return nil }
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
