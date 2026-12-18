import CoreAudio
import Foundation

/// A graph the service asked for: what to tap and play through, and the renderer its IO proc runs.
struct GraphRequest {
    let id: Int
    let spec: GraphSpec
    let renderer: EQRenderer
}

/// Builds and tears down the tap, the private aggregate device and its IO proc. Core Audio's calls can take tens
/// of milliseconds, longer with Bluetooth, so they run in order on a serial queue instead of the main thread.
final class EQAudioGraph {
    enum Outcome: Equatable {
        case running
        case failed(String)
    }

    private let queue = DispatchQueue(label: "app.mentra.equalizer.graph", qos: .userInitiated)
    /// Touched only on `queue`.
    private var live: LiveGraph?

    /// Runs `request`'s graph in place of the live one and reports how that went. A nil request tears the graph
    /// down. Asking again for the request that is already live changes nothing.
    func converge(to request: GraphRequest?, report: @escaping @MainActor (Int, Outcome) -> Void = { _, _ in }) {
        queue.async { [self] in
            if let request, live?.request.id == request.id { return }
            live?.tearDown()
            live = nil
            guard let request else { return }
            let outcome: Outcome
            do {
                live = try LiveGraph(request)
                outcome = .running
            } catch {
                outcome = .failed((error as? GraphError)?.message ?? error.localizedDescription)
            }
            Task { @MainActor in report(request.id, outcome) }
        }
    }

    /// Shows the audio-capture prompt if macOS has not asked yet: creating any tap asks. The tap is destroyed
    /// unread and never joins a device, so nothing is captured and nothing is muted.
    func requestPermission() {
        queue.async {
            let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
            description.isPrivate = true
            var tap = AudioObjectID(kAudioObjectUnknown)
            if AudioHardwareCreateProcessTap(description, &tap) == noErr {
                AudioHardwareDestroyProcessTap(tap)
            }
        }
    }

    /// Drops the graph without destroying it. After coreaudiod restarts, its objects no longer exist.
    func forget() {
        queue.async { [self] in live = nil }
    }
}

extension EQAudioGraph {
    /// A private aggregate device whose main device is `output`, with the tap `tapUID` as its input. The values
    /// are numbers rather than booleans because the HAL reads them as CFNumbers. A nil tap leaves the tap list
    /// out, which only a probe wants.
    static func composition(output: EQOutput, tapUID: String?) -> [String: Any] {
        var composition: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Mentra Equalizer",
            kAudioAggregateDeviceUIDKey: "app.mentra.equalizer." + UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: output.uid,
            kAudioAggregateDeviceIsPrivateKey: 1,
            kAudioAggregateDeviceIsStackedKey: 0,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: output.uid]],
        ]
        if let tapUID {
            composition[kAudioAggregateDeviceTapListKey] = [[
                kAudioSubTapUIDKey: tapUID,
                kAudioSubTapDriftCompensationKey: output.needsDriftCompensation ? 1 : 0,
            ]]
        }
        return composition
    }

    /// An AudioHardwareIOProcStreamUsage: the IO proc, the stream count, then one on or off flag per stream.
    static func streamUsage(_ ioProc: AudioDeviceIOProcID, enabled: [Bool]) -> [UInt8] {
        let countOffset = MemoryLayout<AudioHardwareIOProcStreamUsage>.offset(of: \.mNumberStreams)!
        let flagsOffset = MemoryLayout<AudioHardwareIOProcStreamUsage>.offset(of: \.mStreamIsOn)!
        var bytes = [UInt8](repeating: 0, count: flagsOffset + enabled.count * MemoryLayout<UInt32>.size)
        bytes.withUnsafeMutableBytes { raw in
            raw.storeBytes(of: unsafeBitCast(ioProc, to: UnsafeMutableRawPointer.self), as: UnsafeMutableRawPointer.self)
            raw.storeBytes(of: UInt32(enabled.count), toByteOffset: countOffset, as: UInt32.self)
            for (stream, isOn) in enabled.enumerated() {
                raw.storeBytes(of: isOn ? 1 : 0, toByteOffset: flagsOffset + stream * MemoryLayout<UInt32>.size,
                               as: UInt32.self)
            }
        }
        return bytes
    }
}

private struct GraphError: Error {
    let message: String
}

/// A running tap, aggregate device and IO proc. `tearDown` undoes whatever `init` got through.
private final class LiveGraph {
    let request: GraphRequest
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var aggregate = AudioObjectID(kAudioObjectUnknown)
    private var ioProc: AudioDeviceIOProcID?
    private var started = false

    init(_ request: GraphRequest) throws {
        self.request = request
        do {
            try build()
        } catch {
            tearDown()
            throw error
        }
    }

    private func build() throws {
        let spec = request.spec
        let description = CATapDescription(stereoMixdownOfProcesses: spec.processes)
        description.name = "Mentra Equalizer"
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped
        try check(AudioHardwareCreateProcessTap(description, &tap), "create the tap")

        let composition = EQAudioGraph.composition(output: spec.output, tapUID: description.uuid.uuidString)
        try check(AudioHardwareCreateAggregateDevice(composition as CFDictionary, &aggregate),
                  "create the aggregate device")

        // The coefficients were designed for the output's rate, and the aggregate device runs at its main device's.
        let rate = HAL.double(aggregate, kAudioDevicePropertyNominalSampleRate) ?? 0
        guard rate == request.renderer.sampleRate else {
            throw GraphError(message: "The output runs at \(Int(rate)) Hz instead of \(Int(request.renderer.sampleRate)) Hz.")
        }
        let inputs = HAL.bufferChannels(aggregate, kAudioObjectPropertyScopeInput)
        guard inputs.count > spec.output.inputBufferCount else {
            throw GraphError(message: "The tap delivered no audio stream.")
        }
        try requireFloatStreams(kAudioObjectPropertyScopeInput, from: spec.output.inputBufferCount)
        try requireFloatStreams(kAudioObjectPropertyScopeOutput, from: 0)
        let tapFormat = HAL.format(tap, kAudioTapPropertyFormat)
        NSLog("Mentra: equalizer taps \(spec.processes.count) processes of \(spec.target.bundleID) into \(spec.output.name) "
              + "at \(Int(rate)) Hz; tap format \(Int(tapFormat?.mSampleRate ?? 0)) Hz, \(tapFormat?.mChannelsPerFrame ?? 0) channels; "
              + "input buffers \(inputs)")

        let core = request.renderer.core
        let layout = EQIOLayout(tapFirstBuffer: spec.output.inputBufferCount, left: spec.output.left,
                                right: spec.output.right)
        try check(AudioDeviceCreateIOProcIDWithBlock(&ioProc, aggregate, nil) { _, input, _, output, _ in
            core.render(input, output, layout: layout)
        }, "create the IO proc")
        if let ioProc, spec.output.inputBufferCount > 0 {
            readTapOnly(ioProc, deviceInputs: spec.output.inputBufferCount, totalInputs: inputs.count)
        }
        try check(AudioDeviceStart(aggregate, ioProc), "start the device")
        started = true
    }

    /// The renderer reads and writes 32-bit floats. Refuse any other stream format rather than play noise.
    private func requireFloatStreams(_ scope: AudioObjectPropertyScope, from first: Int) throws {
        for stream in HAL.objects(aggregate, kAudioDevicePropertyStreams, scope).dropFirst(first) {
            guard let format = HAL.format(stream, kAudioStreamPropertyVirtualFormat) else { continue }
            guard format.mFormatID == kAudioFormatLinearPCM, format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
                  format.mBitsPerChannel == 32 else {
                throw GraphError(message: "The output uses a sample format the equalizer can't process.")
            }
        }
    }

    /// Stops the device, then destroys the IO proc, the aggregate device and the tap, in that order. Safe on a
    /// partial graph and safe to repeat.
    func tearDown() {
        if started {
            AudioDeviceStop(aggregate, ioProc)
            started = false
        }
        if let ioProc {
            AudioDeviceDestroyIOProcID(aggregate, ioProc)
            self.ioProc = nil
        }
        if aggregate != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(aggregate)
            aggregate = kAudioObjectUnknown
        }
        if tap != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tap)
            tap = kAudioObjectUnknown
        }
    }

    /// Marks the output device's own input streams unused by the IO proc, so a headset's microphone need not
    /// run. The IO proc then sees null buffers in their place, and the tap's buffers keep their positions.
    private func readTapOnly(_ ioProc: AudioDeviceIOProcID, deviceInputs: Int, totalInputs: Int) {
        let usage = EQAudioGraph.streamUsage(ioProc, enabled: (0..<totalInputs).map { $0 >= deviceInputs })
        var address = HAL.address(kAudioDevicePropertyIOProcStreamUsage, kAudioObjectPropertyScopeInput)
        let status = usage.withUnsafeBytes {
            AudioObjectSetPropertyData(aggregate, &address, 0, nil, UInt32($0.count), $0.baseAddress!)
        }
        if status != noErr {
            NSLog("Mentra: equalizer could not leave the output's inputs unused: \(HAL.describe(status))")
        }
    }

    private func check(_ status: OSStatus, _ step: String) throws {
        guard status != noErr else { return }
        throw GraphError(message: "Couldn't \(step) (\(HAL.describe(status))).")
    }
}
