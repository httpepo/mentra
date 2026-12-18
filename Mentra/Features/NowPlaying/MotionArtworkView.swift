import AVFoundation
import SwiftUI

/// Plays an album's motion artwork, looped and muted, filling a rounded square. It stays transparent until its
/// first frame is ready and then fades in, so the still artwork under it shows until then and after a failure.
/// It plays only while `isPlaying` is true and its window is on screen, and holds its current frame otherwise.
struct MotionArtworkView: NSViewRepresentable {
    let url: URL
    let side: CGFloat
    let cornerRadius: CGFloat
    let isPlaying: Bool

    func makeNSView(context: Context) -> LoopingVideoView {
        // Every Mac with a notch has a Retina display, so two pixels per point is enough resolution.
        LoopingVideoView(url: url, pixelSide: side * 2, cornerRadius: cornerRadius)
    }

    func updateNSView(_ view: LoopingVideoView, context: Context) {
        view.wantsPlayback = isPlaying
    }

    static func dismantleNSView(_ view: LoopingVideoView, coordinator: ()) {
        view.stop()
    }
}

/// An AVQueuePlayer looped by an AVPlayerLooper and drawn by an AVPlayerLayer that fades in on its first frame.
final class LoopingVideoView: NSView {
    /// Whether the song is playing. The video plays when this is true and the window is visible.
    var wantsPlayback = false {
        didSet { if wantsPlayback != oldValue { updatePlayback() } }
    }

    static let fadeDuration: CFTimeInterval = 0.4

    private let player = AVQueuePlayer()
    private let looper: AVPlayerLooper
    private let playerLayer = AVPlayerLayer()
    private var observations: [NSKeyValueObservation] = []
    private var occlusionObserver: NSObjectProtocol?

    init(url: URL, pixelSide: CGFloat, cornerRadius: CGFloat) {
        let item = AVPlayerItem(url: url)
        item.preferredMaximumResolution = CGSize(width: pixelSide, height: pixelSide)
        looper = AVPlayerLooper(player: player, templateItem: item)
        super.init(frame: .zero)
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        playerLayer.player = player
        playerLayer.videoGravity = .resizeAspectFill
        playerLayer.opacity = 0
        wantsLayer = true
        layer?.cornerRadius = cornerRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.addSublayer(playerLayer)
        observations = [
            playerLayer.observe(\.isReadyForDisplay) { [weak self] layer, _ in
                guard layer.isReadyForDisplay else { return }
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.fade(toVisible: true) } }
            },
            looper.observe(\.status) { [weak self] looper, _ in
                guard looper.status == .failed else { return }
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.fade(toVisible: false) } }
            },
        ]
    }

    required init?(coder: NSCoder) {
        fatalError("LoopingVideoView is created in code only")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.frame = bounds
        CATransaction.commit()
    }

    /// Clicks pass through to the island under the video.
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let occlusionObserver { NotificationCenter.default.removeObserver(occlusionObserver) }
        occlusionObserver = window.map { window in
            NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window,
                                                   queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updatePlayback() }
            }
        }
        updatePlayback()
    }

    /// Stops playback and loading for good. SwiftUI calls this when the view leaves the island.
    func stop() {
        observations = []
        if let occlusionObserver { NotificationCenter.default.removeObserver(occlusionObserver) }
        occlusionObserver = nil
        looper.disableLooping()
        player.pause()
        player.removeAllItems()
    }

    private func updatePlayback() {
        if wantsPlayback, window?.occlusionState.contains(.visible) == true {
            player.play()
        } else {
            player.pause()
        }
    }

    private func fade(toVisible visible: Bool) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(Self.fadeDuration)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        playerLayer.opacity = visible ? 1 : 0
        CATransaction.commit()
    }
}
