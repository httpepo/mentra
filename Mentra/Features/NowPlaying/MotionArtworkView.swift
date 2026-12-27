import AVFoundation
import SwiftUI

struct MotionArtworkView: NSViewRepresentable {
    let url: URL
    let side: CGFloat
    let cornerRadius: CGFloat
    let isPlaying: Bool

    func makeNSView(context: Context) -> LoopingVideoView {
        LoopingVideoView(url: url, pixelSide: side * 2, cornerRadius: cornerRadius)
    }

    func updateNSView(_ view: LoopingVideoView, context: Context) {
        view.wantsPlayback = isPlaying
    }

    static func dismantleNSView(_ view: LoopingVideoView, coordinator: ()) {
        view.stop()
    }
}

final class LoopingVideoView: NSView {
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
