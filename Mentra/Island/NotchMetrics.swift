import AppKit

enum IslandSize: Equatable {
    case notch
    case compact
    case hud
    case medium
    case expanded
}

struct NotchRadii: Equatable {
    var top: CGFloat
    var bottom: CGFloat
}

struct NotchMetrics: Equatable {
    var notch: CGSize
    var hasHardwareNotch: Bool

    static let syntheticNotchWidth: CGFloat = 190

    init(notch: CGSize, hasHardwareNotch: Bool) {
        self.notch = notch
        self.hasHardwareNotch = hasHardwareNotch
    }

    init(screen: NSScreen, widthAdjust: CGFloat = 0, heightAdjust: CGFloat = 0) {
        let topInset = screen.safeAreaInsets.top
        var size: CGSize
        if topInset > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            size = CGSize(width: screen.frame.width - left.width - right.width, height: topInset)
            hasHardwareNotch = true
        } else {
            let menuBarHeight = screen.frame.maxY - screen.visibleFrame.maxY
            size = CGSize(width: Self.syntheticNotchWidth, height: max(menuBarHeight, 24))
            hasHardwareNotch = false
        }
        notch = CGSize(width: max(size.width + widthAdjust, 80), height: max(size.height + heightAdjust, 16))
    }

    var wing: CGFloat { (notch.height + 14).rounded() }

    var hudWing: CGFloat { (notch.height * 2.7).rounded() }

    func size(for size: IslandSize) -> CGSize {
        switch size {
        case .notch: notch
        case .compact: CGSize(width: notch.width + 2 * wing, height: notch.height)
        case .hud: CGSize(width: notch.width + 2 * hudWing, height: notch.height)
        case .medium: CGSize(width: max(notch.width + 200, 400), height: notch.height + 92)
        case .expanded: CGSize(width: max(notch.width + 360, 560), height: notch.height + 172)
        }
    }

    func radii(for size: IslandSize) -> NotchRadii {
        switch size {
        case .notch: NotchRadii(top: 6, bottom: hasHardwareNotch ? 10 : notch.height / 2)
        case .compact, .hud: NotchRadii(top: 6, bottom: 13)
        case .medium: NotchRadii(top: 14, bottom: 28)
        case .expanded: NotchRadii(top: 16, bottom: 34)
        }
    }

    var canvas: CGSize {
        let largest = size(for: .expanded)
        return CGSize(width: largest.width + 2 * radii(for: .expanded).top + 100, height: largest.height + 60)
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
    }

    var isBuiltIn: Bool { CGDisplayIsBuiltin(displayID) != 0 }
}
