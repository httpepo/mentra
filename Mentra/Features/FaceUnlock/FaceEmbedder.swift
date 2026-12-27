import CoreImage
import CoreML
import CoreVideo

final class FaceEmbedder {
    static var bundledModelURL: URL? { Bundle.main.url(forResource: "SFace", withExtension: "mlmodelc") }

    private let model: MLModel
    private let pixelFormat: OSType
    private let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])

    init(modelURL: URL) throws {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuAndGPU
        model = try MLModel(contentsOf: modelURL, configuration: configuration)
        pixelFormat = model.modelDescription.inputDescriptionsByName["input_image"]?.imageConstraint?.pixelFormatType
            ?? kCVPixelFormatType_32BGRA
    }

    func alignedCrop(of image: CIImage, landmarks: FaceLandmarks) -> CVPixelBuffer? {
        guard let transform = SimilarityTransform.fitting(landmarks.points, onto: FaceLandmarks.template.points) else {
            return nil
        }
        let side = FaceLandmarks.cropSide
        let bounds = CGRect(x: 0, y: 0, width: side, height: side)
        let warp = transform.coreImageTransform(sourceHeight: image.extent.height, cropHeight: Double(side))
        let crop = image.clampedToExtent().transformed(by: warp, highQualityDownsample: true).cropped(to: bounds)
        var buffer: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary
        guard CVPixelBufferCreate(nil, side, side, pixelFormat, attributes, &buffer) == kCVReturnSuccess,
              let buffer else { return nil }
        context.render(crop, to: buffer, bounds: bounds, colorSpace: nil)
        return buffer
    }

    func embedding(of crop: CVPixelBuffer) throws -> FaceEmbedding? {
        let input = try MLDictionaryFeatureProvider(dictionary: ["input_image": MLFeatureValue(pixelBuffer: crop)])
        guard let output = try model.prediction(from: input).featureValue(for: "embedding")?.multiArrayValue else {
            return nil
        }
        return FaceEmbedding(raw: (0..<output.count).map { output[$0].floatValue })
    }
}
