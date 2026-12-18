import AVFoundation

/// The camera, on only between `start()` and `stop()`. It reads at most 12 frames a second with the
/// analyzer, on its own queue, and delivers the readings through `readings`, which ends on `stop()`.
final class FaceCamera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    enum StartError: Error {
        case notAllowed
        case noCamera
        case cannotConfigure
    }

    static let framesPerSecond = 12.0

    static var authorization: AVAuthorizationStatus { AVCaptureDevice.authorizationStatus(for: .video) }

    let session = AVCaptureSession()
    let readings: AsyncStream<FrameReading>
    private let continuation: AsyncStream<FrameReading>.Continuation
    private let analyzer: FaceAnalyzer
    private let queue = DispatchQueue(label: "app.mentra.faceunlock.camera")
    /// Read and written on `queue` only.
    private var lastFrame = CMTime.invalid
    private var isRunning = false

    init(analyzer: FaceAnalyzer) {
        self.analyzer = analyzer
        (readings, continuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(2))
    }

    func start() throws {
        guard Self.authorization == .authorized else { throw StartError.notAllowed }
        guard let device = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera], mediaType: .video,
                                                            position: .unspecified).devices.first
                ?? AVCaptureDevice.default(for: .video) else { throw StartError.noCamera }
        let input = try AVCaptureDeviceInput(device: device)
        let output = AVCaptureVideoDataOutput()
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        session.beginConfiguration()
        session.sessionPreset = session.canSetSessionPreset(.hd1280x720) ? .hd1280x720 : .high
        guard session.canAddInput(input), session.canAddOutput(output) else {
            session.commitConfiguration()
            throw StartError.cannotConfigure
        }
        session.addInput(input)
        session.addOutput(output)
        session.commitConfiguration()
        queue.async {
            self.isRunning = true
            self.session.startRunning()
        }
    }

    /// Turns the camera off and ends `readings`. Safe to call more than once.
    func stop() {
        continuation.finish()
        queue.async {
            self.isRunning = false
            self.session.stopRunning()
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let time = sampleBuffer.presentationTimeStamp
        guard isRunning, let frame = sampleBuffer.imageBuffer,
              !lastFrame.isValid || (time - lastFrame).seconds >= 1 / Self.framesPerSecond else { return }
        lastFrame = time
        continuation.yield(analyzer.read(frame))
    }
}
