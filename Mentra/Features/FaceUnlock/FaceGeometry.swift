import CoreGraphics
import Foundation

struct FaceLandmarks: Equatable {
    var leftEye: CGPoint
    var rightEye: CGPoint
    var nose: CGPoint
    var leftMouth: CGPoint
    var rightMouth: CGPoint

    var points: [CGPoint] { [leftEye, rightEye, nose, leftMouth, rightMouth] }

    static let template = FaceLandmarks(
        leftEye: CGPoint(x: 38.2946, y: 51.6963),
        rightEye: CGPoint(x: 73.5318, y: 51.5014),
        nose: CGPoint(x: 56.0252, y: 71.7366),
        leftMouth: CGPoint(x: 41.5493, y: 92.3655),
        rightMouth: CGPoint(x: 70.7299, y: 92.2041))

    static let cropSide = 112
}

extension FaceLandmarks {
    init?(pupils: [CGPoint], noseCrest: [CGPoint], lips: [CGPoint]) {
        guard pupils.count == 2, lips.count >= 2 else { return nil }
        let (left, right) = pupils[0].x <= pupils[1].x ? (pupils[0], pupils[1]) : (pupils[1], pupils[0])
        let length = distance(left, right)
        guard length > 0 else { return nil }
        let across = CGPoint(x: (right.x - left.x) / length, y: (right.y - left.y) / length)
        let down = CGPoint(x: -across.y, y: across.x)
        let eyes = midpoint(left, right)
        guard let nose = noseCrest.max(by: { dot($0 - eyes, down) < dot($1 - eyes, down) }),
              let leftMouth = lips.min(by: { dot($0, across) < dot($1, across) }),
              let rightMouth = lips.max(by: { dot($0, across) < dot($1, across) }) else { return nil }
        self.init(leftEye: left, rightEye: right, nose: nose, leftMouth: leftMouth, rightMouth: rightMouth)
    }

    func faceCoordinates(_ point: CGPoint) -> CGPoint? {
        let eyes = midpoint(leftEye, rightEye)
        let across = rightEye - leftEye
        let down = midpoint(leftMouth, rightMouth) - eyes
        let determinant = across.x * down.y - across.y * down.x
        guard abs(determinant) > 1e-9 else { return nil }
        let offset = point - eyes
        return CGPoint(x: (offset.x * down.y - offset.y * down.x) / determinant,
                       y: (across.x * offset.y - across.y * offset.x) / determinant)
    }

    var pose: FacePose? {
        faceCoordinates(nose).map { FacePose(yaw: Double($0.x), pitch: Double($0.y)) }
    }

    func eyeOpenness(leftOutline: [CGPoint], rightOutline: [CGPoint]) -> Double? {
        func heightOverWidth(_ outline: [CGPoint]) -> Double? {
            let local = outline.compactMap(faceCoordinates)
            guard local.count >= 3, local.count == outline.count else { return nil }
            let xs = local.map(\.x), ys = local.map(\.y)
            let width = xs.max()! - xs.min()!
            guard width > 0 else { return nil }
            return Double((ys.max()! - ys.min()!) / width)
        }
        guard let left = heightOverWidth(leftOutline), let right = heightOverWidth(rightOutline) else { return nil }
        return (left + right) / 2
    }
}

struct FacePose: Codable, Equatable {
    var yaw: Double
    var pitch: Double

    func distance(to other: FacePose) -> Double {
        ((yaw - other.yaw) * (yaw - other.yaw) + (pitch - other.pitch) * (pitch - other.pitch)).squareRoot()
    }
}

struct SimilarityTransform: Equatable {
    var a: Double
    var b: Double
    var tx: Double
    var ty: Double

    static let identity = SimilarityTransform(a: 1, b: 0, tx: 0, ty: 0)

    var scale: Double { (a * a + b * b).squareRoot() }
    var angle: Double { atan2(b, a) }

    func apply(_ point: CGPoint) -> CGPoint {
        let x = Double(point.x), y = Double(point.y)
        return CGPoint(x: a * x - b * y + tx, y: b * x + a * y + ty)
    }

    var inverse: SimilarityTransform {
        let squared = a * a + b * b
        let (ia, ib) = (a / squared, -b / squared)
        return SimilarityTransform(a: ia, b: ib, tx: -(ia * tx - ib * ty), ty: -(ib * tx + ia * ty))
    }

    static func fitting(_ source: [CGPoint], onto target: [CGPoint]) -> SimilarityTransform? {
        guard source.count == target.count, source.count >= 2 else { return nil }
        let count = Double(source.count)
        let sourceMean = source.reduce(CGPoint.zero, +) / count
        let targetMean = target.reduce(CGPoint.zero, +) / count
        var alongA = 0.0, alongB = 0.0, spread = 0.0
        for (s, t) in zip(source, target) {
            let p = s - sourceMean, q = t - targetMean
            alongA += Double(p.x * q.x + p.y * q.y)
            alongB += Double(p.x * q.y - p.y * q.x)
            spread += Double(p.x * p.x + p.y * p.y)
        }
        guard spread > 1e-12 else { return nil }
        let a = alongA / spread, b = alongB / spread
        let mx = Double(sourceMean.x), my = Double(sourceMean.y)
        return SimilarityTransform(a: a, b: b, tx: Double(targetMean.x) - (a * mx - b * my),
                                   ty: Double(targetMean.y) - (b * mx + a * my))
    }

    func coreImageTransform(sourceHeight: Double, cropHeight: Double) -> CGAffineTransform {
        CGAffineTransform(a: a, b: -b, c: b, d: a, tx: tx - b * sourceHeight, ty: cropHeight - ty - a * sourceHeight)
    }
}

enum ImageCoordinates {
    static func topLeft(fromBottomLeft point: CGPoint, imageHeight: CGFloat) -> CGPoint {
        CGPoint(x: point.x, y: imageHeight - point.y)
    }
}

private func dot(_ a: CGPoint, _ b: CGPoint) -> CGFloat { a.x * b.x + a.y * b.y }
private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
private func midpoint(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }

private extension CGPoint {
    static func + (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x + b.x, y: a.y + b.y) }
    static func - (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x - b.x, y: a.y - b.y) }
    static func / (a: CGPoint, divisor: Double) -> CGPoint { CGPoint(x: a.x / divisor, y: a.y / divisor) }
}
