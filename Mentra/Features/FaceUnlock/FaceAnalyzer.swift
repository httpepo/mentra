import CoreImage
import Vision

/// Finds the largest face in a camera frame and measures it. Safe to call from any one thread at a time;
/// a lock serializes callers so the model never runs twice at once.
final class FaceAnalyzer: @unchecked Sendable {
    private let embedder: FaceEmbedder
    private let lock = NSLock()

    init(modelURL: URL) throws {
        embedder = try FaceEmbedder(modelURL: modelURL)
    }

    func read(_ frame: CVPixelBuffer) -> FrameReading {
        lock.lock()
        defer { lock.unlock() }
        let request = VNDetectFaceLandmarksRequest()
        request.revision = VNDetectFaceLandmarksRequestRevision3
        request.constellation = .constellation76Points
        guard (try? VNImageRequestHandler(cvPixelBuffer: frame, orientation: .up).perform([request])) != nil,
              let face = request.results?.max(by: { $0.boundingBox.width < $1.boundingBox.width }) else {
            return .noFace
        }
        guard face.boundingBox.width >= FrameReading.minimumWidthFraction else { return .faceTooSmall }
        let size = CGSize(width: CVPixelBufferGetWidth(frame), height: CVPixelBufferGetHeight(frame))
        func points(_ region: VNFaceLandmarkRegion2D?) -> [CGPoint] {
            (region?.pointsInImage(imageSize: size) ?? []).map {
                ImageCoordinates.topLeft(fromBottomLeft: $0, imageHeight: size.height)
            }
        }
        guard let regions = face.landmarks else { return .noFace }
        let leftEye = points(regions.leftEye), rightEye = points(regions.rightEye)
        let pupils = [points(regions.leftPupil).first ?? centroid(leftEye), points(regions.rightPupil).first ?? centroid(rightEye)]
        let crest = points(regions.noseCrest)
        guard let landmarks = FaceLandmarks(pupils: pupils.compactMap { $0 },
                                            noseCrest: crest.isEmpty ? points(regions.nose) : crest,
                                            lips: points(regions.outerLips)),
              let pose = landmarks.pose,
              let eyeOpenness = landmarks.eyeOpenness(leftOutline: leftEye, rightOutline: rightEye),
              let crop = embedder.alignedCrop(of: CIImage(cvPixelBuffer: frame), landmarks: landmarks),
              let embedding = try? embedder.embedding(of: crop) else { return .noFace }
        return .face(FaceSighting(embedding: embedding, pose: pose, eyeOpenness: eyeOpenness,
                                  widthFraction: face.boundingBox.width))
    }

    private func centroid(_ points: [CGPoint]) -> CGPoint? {
        guard !points.isEmpty else { return nil }
        let count = CGFloat(points.count)
        return CGPoint(x: points.map(\.x).reduce(0, +) / count, y: points.map(\.y).reduce(0, +) / count)
    }
}
