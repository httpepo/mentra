import AVFoundation
import SwiftUI

/// One enrollment: the camera runs while `EnrollmentCollector` gathers samples across poses, and the
/// template is saved to the keychain once it is complete.
@MainActor
@Observable
final class FaceEnrollment {
    enum Status: Equatable {
        case starting
        case scanning
        case saved
        case failed(String)
    }

    static let timeLimit = Duration.seconds(60)

    private(set) var status = Status.starting
    private(set) var guidance = EnrollmentGuidance.findFace
    private(set) var progress = 0.0
    /// The running camera's session, for the preview.
    private(set) var session: AVCaptureSession?

    /// Runs until the face is saved, the time limit passes, or the calling task is cancelled.
    /// The camera is off again when it returns.
    func run(with service: FaceUnlockService) async {
        guard let analyzer = await service.loadAnalyzer() else {
            status = .failed("The face model did not load.")
            return
        }
        let camera = FaceCamera(analyzer: analyzer)
        do { try camera.start() } catch {
            status = .failed("The camera did not start.")
            return
        }
        session = camera.session
        status = .scanning
        let deadline = Task {
            try? await Task.sleep(for: Self.timeLimit)
            camera.stop()
        }
        defer {
            deadline.cancel()
            camera.stop()
            session = nil
        }
        var collector = EnrollmentCollector()
        for await reading in camera.readings {
            guidance = collector.add(reading, at: .now)
            progress = collector.progress
            guard let template = collector.template(at: .now) else { continue }
            do {
                try service.saveFace(template)
                status = .saved
            } catch {
                status = .failed("Mentra couldn't save your face in the keychain: \(error)")
            }
            return
        }
        if !Task.isCancelled {
            status = .failed("Enrollment stops after a minute. Try again, with your face inside the circle.")
        }
    }
}

/// The sheet the settings pane opens. The camera runs only while it is on screen.
struct EnrollmentSheet: View {
    let service: FaceUnlockService
    @State private var enrollment = FaceEnrollment()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        EnrollmentContent(enrollment: enrollment) { dismiss() }
            .task { await enrollment.run(with: service) }
    }
}

struct EnrollmentContent: View {
    let enrollment: FaceEnrollment
    let close: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Text("Enroll Your Face")
                .font(.title3.weight(.semibold))
            ZStack {
                Circle().fill(.quaternary)
                if let session = enrollment.session {
                    CameraPreview(session: session).clipShape(Circle())
                } else {
                    Image(systemName: enrollment.status == .saved ? "checkmark.circle.fill" : "person.crop.circle")
                        .font(.system(size: 72, weight: .light))
                        .foregroundStyle(enrollment.status == .saved ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
                }
                Circle()
                    .stroke(.quaternary, lineWidth: 6)
                    .padding(-12)
                Circle()
                    .trim(from: 0, to: enrollment.progress)
                    .stroke(.green, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(-12)
                    .animation(.easeOut(duration: 0.3), value: enrollment.progress)
            }
            .frame(width: 190, height: 190)
            .padding(14)
            Text(headline)
                .font(.headline)
            Text(detail)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 34, alignment: .top)
            HStack {
                Spacer()
                Button(enrollment.status == .saved ? "Done" : "Cancel", action: close)
                    .keyboardShortcut(enrollment.status == .saved ? .defaultAction : .cancelAction)
            }
        }
        .padding(24)
        .frame(width: 380)
    }

    private var headline: String {
        switch enrollment.status {
        case .starting: "Starting the camera…"
        case .scanning: enrollment.guidance.instruction
        case .saved: "Face enrolled"
        case .failed: "Enrollment stopped"
        }
    }

    private var detail: String {
        switch enrollment.status {
        case .starting, .scanning:
            "Look straight at the camera, then slowly move your head in a small circle until the ring is full."
        case .saved:
            "Mentra saved \(EnrollmentCollector.target) views of your face in your login keychain."
        case .failed(let reason):
            reason
        }
    }
}

extension EnrollmentGuidance {
    var instruction: String {
        switch self {
        case .findFace: "Put your face inside the circle"
        case .moveCloser: "Move a little closer"
        case .openEyes: "Keep your eyes open"
        case .lookStraight: "Look straight at the camera"
        case .turnSlowly: "Slowly move your head in a circle"
        case .done: "Face enrolled"
        }
    }
}

/// The camera, mirrored like a mirror.
private struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        if let connection = layer.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
        view.layer = layer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

#if DEBUG
extension FaceEnrollment {
    /// An enrollment in a given state with no camera, for rendering the sheet.
    static func preview(status: Status, guidance: EnrollmentGuidance, progress: Double) -> FaceEnrollment {
        let enrollment = FaceEnrollment()
        enrollment.status = status
        enrollment.guidance = guidance
        enrollment.progress = progress
        return enrollment
    }
}
#endif
