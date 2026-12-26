#if DEBUG
import AppKit
import ScreenCaptureKit

enum HiddenCopy {
    static let isOn = UserDefaults.standard.bool(forKey: "debug.hidden")

    static func hide(_ window: NSWindow, layersBelowDesktop: Int) {
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - layersBelowDesktop)
        window.ignoresMouseEvents = true
    }
}

enum ForgottenCopy {
    @MainActor static func quitInTime() {
        let seconds = UserDefaults.standard.double(forKey: "debug.quitAfter")
        guard seconds > 0 else { return }
        DispatchQueue.main.asyncAfter(wallDeadline: .now() + seconds) { NSApp.terminate(nil) }
    }
}

@MainActor
enum WindowCapture {
    private static let timeFilmedBeforeAction = 1.0

    static func shot(of window: NSWindow, to path: String) {
        let url = URL(fileURLWithPath: path)
        Task {
            do {
                let (filter, configuration) = try await setUp(window)
                let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
                try png(image, of: window).write(to: url, options: .atomic)
            } catch {
                try? "\(error)".write(to: url.appendingPathExtension("err"), atomically: true, encoding: .utf8)
            }
        }
    }

    static func film(_ window: NSWindow, into folder: String, seconds: Double, framesPerSecond: Int32,
                     during action: @escaping @MainActor () -> Void) {
        let folder = URL(fileURLWithPath: folder)
        Task {
            do {
                let (filter, configuration) = try await setUp(window)
                configuration.pixelFormat = kCVPixelFormatType_32BGRA
                configuration.minimumFrameInterval = CMTime(value: 1, timescale: framesPerSecond)
                configuration.queueDepth = 8
                let reel = FilmReel()
                let stream = SCStream(filter: filter, configuration: configuration, delegate: nil)
                try stream.addStreamOutput(reel, type: .screen, sampleHandlerQueue: reel.queue)
                try await stream.startCapture()
                try await Task.sleep(for: .seconds(timeFilmedBeforeAction))
                let start = CACurrentMediaTime()
                action()
                try await Task.sleep(for: .seconds(seconds))
                try await stream.stopCapture()
                for (index, frame) in reel.developed().enumerated() {
                    let milliseconds = Int((frame.time - start) * 1000)
                    let name = String(format: "%04d_%+05dms.png", index, milliseconds)
                    try png(frame.image, of: window).write(to: folder.appendingPathComponent(name))
                }
                try Data().write(to: folder.appendingPathComponent("done"))
            } catch {
                try? "\(error)".write(to: folder.appendingPathComponent("err"), atomically: true, encoding: .utf8)
            }
        }
    }

    private static func setUp(_ window: NSWindow) async throws -> (SCContentFilter, SCStreamConfiguration) {
        let id = CGWindowID(window.windowNumber)
        guard let shared = try await SCShareableContent.currentProcess.windows.first(where: { $0.windowID == id }) else {
            throw CaptureError.windowNotOnScreen
        }
        let configuration = SCStreamConfiguration()
        configuration.width = Int(window.frame.width * window.backingScaleFactor)
        configuration.height = Int(window.frame.height * window.backingScaleFactor)
        configuration.showsCursor = false
        return (SCContentFilter(desktopIndependentWindow: shared), configuration)
    }

    private static func png(_ image: CGImage, of window: NSWindow) throws -> Data {
        let bitmap = NSBitmapImageRep(cgImage: image)
        bitmap.size = window.frame.size
        guard let data = bitmap.representation(using: .png, properties: [:]) else { throw CaptureError.noPNG }
        return data
    }
}

private enum CaptureError: Error {
    case windowNotOnScreen, noPNG
}

private final class FilmReel: NSObject, SCStreamOutput, @unchecked Sendable {
    let queue = DispatchQueue(label: "app.mentra.debug.film", qos: .userInteractive)
    private var frames: [(time: Double, bytes: Data, width: Int, height: Int, bytesPerRow: Int)] = []

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]]
        guard let status = attachments?.first?[.status] as? Int, SCFrameStatus(rawValue: status) == .complete,
              let buffer = sample.imageBuffer else { return }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer), height = CVPixelBufferGetHeight(buffer)
        frames.append((sample.presentationTimeStamp.seconds, Data(bytes: base, count: bytesPerRow * height),
                       CVPixelBufferGetWidth(buffer), height, bytesPerRow))
    }

    func developed() -> [(time: Double, image: CGImage)] {
        let bitmap = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        return queue.sync { frames }.compactMap { frame in
            guard let provider = CGDataProvider(data: frame.bytes as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let image = CGImage(width: frame.width, height: frame.height, bitsPerComponent: 8, bitsPerPixel: 32,
                                      bytesPerRow: frame.bytesPerRow, space: space, bitmapInfo: bitmap, provider: provider,
                                      decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
            return (frame.time, image)
        }
    }
}
#endif
