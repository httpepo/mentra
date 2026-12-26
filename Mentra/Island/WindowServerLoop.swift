import SwiftUI

struct LayerLoop: Equatable {
    let keyPath: String
    let values: [CGFloat]
    let period: TimeInterval
}

extension View {
    func loopedByWindowServer(_ loops: [LayerLoop]) -> some View {
        WindowServerLoop(still: self, loops: loops)
    }
}

extension EnvironmentValues {
    @Entry var isDrawnByImageRenderer = false
}

private struct WindowServerLoop<Still: View>: View {
    let still: Still
    let loops: [LayerLoop]
    @Environment(\.isDrawnByImageRenderer) private var isDrawnByImageRenderer
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        if isDrawnByImageRenderer {
            still
        } else {
            still
                .hidden()
                .overlay { LoopingPicture(still: still, loops: loops, scale: displayScale).allowsHitTesting(false) }
                .accessibilityRepresentation { still }
        }
    }
}

private struct LoopingPicture<Still: View>: NSViewRepresentable {
    let still: Still
    let loops: [LayerLoop]
    let scale: CGFloat

    func makeNSView(context: Context) -> LoopingPictureView { LoopingPictureView() }

    func updateNSView(_ view: LoopingPictureView, context: Context) {
        let renderer = ImageRenderer(content: still)
        renderer.scale = scale
        if let image = renderer.cgImage { view.show(image, scale: scale, loops: loops) }
    }
}

private final class LoopingPictureView: NSView {
    private let picture = CALayer()
    private var loops: [LayerLoop] = []

    private static let settlingTime = 0.3

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(picture)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        picture.frame = bounds
        CATransaction.commit()
    }

    func show(_ image: CGImage, scale: CGFloat, loops: [LayerLoop]) {
        let roundEndShare = CGFloat(min(image.width, image.height)) / 2 / CGFloat(image.height)
        picture.contents = image
        picture.contentsScale = scale
        picture.contentsCenter = CGRect(x: 0, y: roundEndShare, width: 1, height: 1 - 2 * roundEndShare)
        guard loops != self.loops else { return }

        let settling = Set((self.loops + loops).map(\.keyPath)).map { ("settle " + $0, settleFromWhatShows($0)) }
        self.loops = loops
        picture.removeAllAnimations()
        for (key, animation) in settling + loops.map({ ("loop " + $0.keyPath, repeatOnceSettled($0)) }) {
            picture.add(animation, forKey: key)
        }
    }

    private func settleFromWhatShows(_ keyPath: String) -> CAPropertyAnimation {
        let animation = CABasicAnimation(keyPath: keyPath)
        animation.fromValue = picture.presentation()?.value(forKeyPath: keyPath)
        animation.duration = Self.settlingTime
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        return animation
    }

    private func repeatOnceSettled(_ loop: LayerLoop) -> CAPropertyAnimation {
        let animation = CAKeyframeAnimation(keyPath: loop.keyPath)
        animation.values = loop.values
        animation.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: loop.values.count - 1)
        animation.duration = loop.period
        animation.repeatCount = .infinity
        animation.beginTime = CACurrentMediaTime() + Self.settlingTime
        animation.isRemovedOnCompletion = false
        return animation
    }
}
