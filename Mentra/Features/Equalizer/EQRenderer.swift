import Accelerate
import CoreAudio
import os

/// Where the renderer reads the tap and writes the processed pair, in channels counted across buffers.
struct EQIOLayout: Equatable {
    /// The first input buffer that belongs to the tap. Buffers before it carry the output device's own inputs.
    var tapFirstBuffer = 0
    /// The output channels that get left and right. Equal for a mono output, which gets their average.
    var left = 0
    var right = 1
}

/// Owns the memory the equalizer uses on the audio thread. Create it, hand `core` to the IO proc, and keep this
/// object alive until the IO proc is destroyed.
final class EQRenderer {
    let sampleRate: Double
    let core: EQRenderCore

    /// Starts with `coefficients`, an `EQChain.packed` layout.
    init(sampleRate: Double, coefficients: [Double]) {
        self.sampleRate = sampleRate
        core = EQRenderCore(sampleRate: sampleRate, coefficients: coefficients)
    }

    /// Hands new coefficients (an `EQChain.packed` layout) to the audio thread, which crossfades to them.
    func post(_ coefficients: [Double]) {
        core.post(coefficients)
    }

    deinit {
        core.deallocate()
    }
}

/// The audio thread's view of an `EQRenderer`: raw pointers and constants only, so rendering never allocates,
/// never touches a reference count, never calls Objective-C, and never waits on a lock.
///
/// Per channel, six biquads run in double precision (vDSP_deq22D keeps each section's last two outputs at the
/// head of its buffer), then the preamp. New coefficients arrive through a try-lock mailbox and replace the old
/// ones through a crossfade, both chains running side by side for `fadeLength` samples. A lookahead peak limiter
/// then holds every sample under `ceiling`. The output lags the tap by `latency` samples.
struct EQRenderCore {
    static let maxChunk = 512
    static let sectionCount = EQBand.allCases.count
    static let coefficientCount = EQChain.packedCount

    let sampleRate: Double
    /// The limiter looks this many samples ahead, which is also how long its gain takes to come down.
    let lookahead: Int
    /// Samples over which a new curve crossfades in, and over which the output fades in at start.
    let fadeLength: Int
    /// The limiter's ceiling as a linear amplitude, just under full scale.
    let ceiling: Double
    /// How far the limiter's gain moves back toward 1 per sample once a peak has passed.
    let release: Double

    var latency: Int { lookahead - 1 }

    private let state: UnsafeMutablePointer<RenderState>
    private let lock: UnsafeMutablePointer<os_unfair_lock>
    /// Written by `post` under `lock`; read by the audio thread when it holds `lock`.
    private let mailSequence: UnsafeMutablePointer<UInt64>
    private let mail: UnsafeMutablePointer<Double>

    private let memory: UnsafeMutablePointer<Double>
    /// Two coefficient sets: the active chain's and the one it crossfades to.
    private let coefficients: UnsafeMutablePointer<Double>
    /// Each section's last two outputs, per chain and channel.
    private let histories: UnsafeMutablePointer<Double>
    /// Per channel: the last two input samples, then the chunk.
    private let inputs: UnsafeMutablePointer<Double>
    /// Per channel and section: the section's last two outputs, then its output for the chunk.
    private let stages: UnsafeMutablePointer<Double>
    /// Per chain and channel: the chain's output for the chunk, preamp applied.
    private let chainOutputs: UnsafeMutablePointer<Double>
    /// Per channel: the last `latency` mixed samples, then the chunk.
    private let delays: UnsafeMutablePointer<Double>
    /// Per channel: the finished chunk.
    private let results: UnsafeMutablePointer<Double>
    /// The last `latency` frame peaks, then the chunk's.
    private let peaks: UnsafeMutablePointer<Double>
    private let held: UnsafeMutablePointer<Double>
    private let required: UnsafeMutablePointer<Double>
    /// The last `latency` envelope values, then the chunk's.
    private let envelopes: UnsafeMutablePointer<Double>
    private let gains: UnsafeMutablePointer<Double>
    /// `lookahead` copies of 1 / lookahead, which averages the envelope over the window.
    private let kernel: UnsafeMutablePointer<Double>
    private let ramp: UnsafeMutablePointer<Double>
    private let scratch: UnsafeMutablePointer<Double>

    private var stageLength: Int { Self.maxChunk + 2 }
    private var windowLength: Int { latency + Self.maxChunk }
    private var historiesPerChain: Int { 2 * Self.sectionCount * 2 }

    init(sampleRate: Double, coefficients initial: [Double]) {
        precondition(initial.count == Self.coefficientCount, "Expected an EQChain.packed layout")
        self.sampleRate = sampleRate
        lookahead = min(max(Int((sampleRate * 0.0015).rounded()), 1), 1024)
        fadeLength = max(Int((sampleRate * 0.010).rounded()), 1)
        ceiling = pow(10, -0.3 / 20)
        release = 1 - exp(-1 / (sampleRate * 0.080))

        let chunk = Self.maxChunk
        let stage = chunk + 2
        let window = lookahead - 1 + chunk
        let historyCount = 2 * 2 * Self.sectionCount * 2
        var sizes: [Int] = []
        func reserve(_ count: Int) -> Int {
            sizes.append(count)
            return sizes.dropLast().reduce(0, +)
        }
        let coefficientsOffset = reserve(2 * Self.coefficientCount)
        let mailOffset = reserve(Self.coefficientCount)
        let historiesOffset = reserve(historyCount)
        let inputsOffset = reserve(2 * stage)
        let stagesOffset = reserve(2 * Self.sectionCount * stage)
        let chainOutputsOffset = reserve(2 * 2 * chunk)
        let delaysOffset = reserve(2 * window)
        let resultsOffset = reserve(2 * chunk)
        let peaksOffset = reserve(window)
        let heldOffset = reserve(window)
        let requiredOffset = reserve(chunk)
        let envelopesOffset = reserve(window)
        let gainsOffset = reserve(chunk)
        let kernelOffset = reserve(lookahead)
        let rampOffset = reserve(chunk)
        let scratchOffset = reserve(chunk)
        let total = sizes.reduce(0, +)

        memory = .allocate(capacity: total)
        memory.initialize(repeating: 0, count: total)
        coefficients = memory + coefficientsOffset
        mail = memory + mailOffset
        histories = memory + historiesOffset
        inputs = memory + inputsOffset
        stages = memory + stagesOffset
        chainOutputs = memory + chainOutputsOffset
        delays = memory + delaysOffset
        results = memory + resultsOffset
        peaks = memory + peaksOffset
        held = memory + heldOffset
        required = memory + requiredOffset
        envelopes = memory + envelopesOffset
        gains = memory + gainsOffset
        kernel = memory + kernelOffset
        ramp = memory + rampOffset
        scratch = memory + scratchOffset

        state = .allocate(capacity: 1)
        state.initialize(to: RenderState(fadePosition: fadeLength))
        lock = .allocate(capacity: 1)
        lock.initialize(to: os_unfair_lock())
        mailSequence = .allocate(capacity: 1)
        mailSequence.initialize(to: 0)

        let first = coefficients
        initial.withUnsafeBufferPointer { first.update(from: $0.baseAddress!, count: Self.coefficientCount) }
        envelopes.update(repeating: 1, count: window)
        kernel.update(repeating: 1 / Double(lookahead), count: lookahead)
    }

    func deallocate() {
        memory.deallocate()
        state.deallocate()
        lock.deallocate()
        mailSequence.deallocate()
    }

    /// Any thread but the audio thread. Holds the lock only to copy the numbers.
    func post(_ values: [Double]) {
        precondition(values.count == Self.coefficientCount, "Expected an EQChain.packed layout")
        os_unfair_lock_lock(lock)
        values.withUnsafeBufferPointer { mail.update(from: $0.baseAddress!, count: Self.coefficientCount) }
        mailSequence.pointee &+= 1
        os_unfair_lock_unlock(lock)
    }

    // MARK: Audio thread

    /// The IO proc's body. Reads the tap's first two channels from `input`, writes the processed pair to `output`,
    /// and silences every other output channel. When the buffers disagree on length it processes the shorter and
    /// leaves the rest of the output silent; a missing buffer or channel means silence.
    func render(_ input: UnsafePointer<AudioBufferList>?, _ output: UnsafeMutablePointer<AudioBufferList>?,
                layout: EQIOLayout) {
        guard let output else { return }
        let outputs = UnsafeMutableAudioBufferListPointer(output)
        for index in 0..<outputs.count {
            if let data = outputs[index].mData { memset(data, 0, Int(outputs[index].mDataByteSize)) }
        }
        guard let input,
              let outLeft = Self.channel(layout.left, of: outputs, from: 0),
              let outRight = Self.channel(layout.right, of: outputs, from: 0) else { return }
        let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        guard let inLeft = Self.channel(0, of: inputs, from: layout.tapFirstBuffer) else { return }
        let inRight = Self.channel(1, of: inputs, from: layout.tapFirstBuffer) ?? inLeft
        let frames = min(min(inLeft.frames, inRight.frames), min(outLeft.frames, outRight.frames))
        guard frames > 0 else { return }

        var saved = fenv_t()
        fegetenv(&saved)
        var flushing = Self.flushingDenormals(saved)
        fesetenv(&flushing)

        takeNewCoefficients()
        let mono = layout.left == layout.right
        var done = 0
        while done < frames {
            let count = min(Self.maxChunk, frames - done)
            process(inLeft.advanced(by: done), inRight.advanced(by: done), count: count)
            write(outLeft.advanced(by: done), outRight.advanced(by: done), mono: mono, count: count)
            done += count
        }
        fesetenv(&saved)
    }

    private func process(_ left: Channel, _ right: Channel, count: Int) {
        let n = vDSP_Length(count)
        vDSP_vspdp(left.samples, vDSP_Stride(left.stride), input(0) + 2, 1, n)
        vDSP_vspdp(right.samples, vDSP_Stride(right.stride), input(1) + 2, 1, n)

        let active = state.pointee.active
        let fading = state.pointee.fadePosition < fadeLength
        for channel in 0..<2 {
            runChain(active, channel: channel, count: count)
            if fading { runChain(1 - active, channel: channel, count: count) }
            let history = input(channel)
            history[0] = history[count]
            history[1] = history[count + 1]
        }
        if fading { crossfade(count: count) }
        limit(chainOutput(active, 0), chainOutput(active, 1), count: count)
    }

    private func runChain(_ chain: Int, channel: Int, count: Int) {
        let set = coefficients + chain * Self.coefficientCount
        var source = input(channel)
        for section in 0..<Self.sectionCount {
            let stage = stages + (channel * Self.sectionCount + section) * stageLength
            let history = histories + chain * historiesPerChain + (channel * Self.sectionCount + section) * 2
            stage[0] = history[0]
            stage[1] = history[1]
            vDSP_deq22D(source, 1, set + section * 5, stage, 1, vDSP_Length(count))
            history[0] = stage[count]
            history[1] = stage[count + 1]
            source = stage
        }
        var preamp = set[EQChain.preampIndex]
        vDSP_vsmulD(source + 2, 1, &preamp, chainOutput(chain, channel), 1, vDSP_Length(count))
    }

    /// Picks up posted coefficients between crossfades. The new chain starts from the old chain's state, so its
    /// first samples continue the waveform instead of ringing up from silence.
    private func takeNewCoefficients() {
        guard state.pointee.fadePosition >= fadeLength, os_unfair_lock_trylock(lock) else { return }
        let sequence = mailSequence.pointee
        if sequence != state.pointee.seenSequence {
            state.pointee.seenSequence = sequence
            let next = 1 - state.pointee.active
            (coefficients + next * Self.coefficientCount).update(from: mail, count: Self.coefficientCount)
            (histories + next * historiesPerChain)
                .update(from: histories + state.pointee.active * historiesPerChain, count: historiesPerChain)
            state.pointee.fadePosition = 0
        }
        os_unfair_lock_unlock(lock)
    }

    /// Blends the active chain's output into the new chain's, in place in the active chain's buffers.
    private func crossfade(count: Int) {
        let n = vDSP_Length(count)
        let from = state.pointee.active
        let position = state.pointee.fadePosition
        fillRamp(from: position, length: fadeLength, count: count)
        for channel in 0..<2 {
            let old = chainOutput(from, channel)
            vDSP_vsubD(old, 1, chainOutput(1 - from, channel), 1, scratch, 1, n)
            vDSP_vmaD(scratch, 1, ramp, 1, old, 1, old, 1, n)
        }
        if position + count >= fadeLength {
            state.pointee.active = 1 - from
            state.pointee.fadePosition = fadeLength
        } else {
            state.pointee.fadePosition = position + count
        }
    }

    /// Holds both channels under the ceiling. The gain falls over the lookahead window before a peak leaves the
    /// delay line, and rises back over `release`.
    private func limit(_ left: UnsafeMutablePointer<Double>, _ right: UnsafeMutablePointer<Double>, count: Int) {
        let n = vDSP_Length(count)
        let history = latency
        var leftSum = 0.0, rightSum = 0.0
        vDSP_sveD(left, 1, &leftSum, n)
        vDSP_sveD(right, 1, &rightSum, n)
        if !(leftSum + rightSum).isFinite {
            resetFilters()
            vDSP_vclrD(left, 1, n)
            vDSP_vclrD(right, 1, n)
        }

        vDSP_vmaxmgD(left, 1, right, 1, peaks + history, 1, n)
        vDSP_vswmaxD(peaks, 1, held, 1, n, vDSP_Length(lookahead))
        var ceiling = self.ceiling
        vDSP_svdivD(&ceiling, held, 1, required, 1, n)
        var zero = 0.0, one = 1.0
        vDSP_vclipD(required, 1, &zero, &one, required, 1, n)

        var envelope = state.pointee.envelope
        var index = 0
        while index < count {
            let target = required[index]
            envelope = target < envelope ? target : envelope + (target - envelope) * release
            envelopes[history + index] = envelope
            index += 1
        }
        state.pointee.envelope = envelope
        vDSP_convD(envelopes, 1, kernel, 1, gains, 1, n, vDSP_Length(lookahead))

        let starting = state.pointee.startPosition < fadeLength
        if starting {
            fillRamp(from: state.pointee.startPosition, length: fadeLength, count: count)
            vDSP_vmulD(gains, 1, ramp, 1, gains, 1, n)
            state.pointee.startPosition = min(state.pointee.startPosition + count, fadeLength)
        }
        delay(left, channel: 0, count: count)
        delay(right, channel: 1, count: count)
        peaks.update(from: peaks + count, count: history)
        envelopes.update(from: envelopes + count, count: history)
    }

    /// Pushes `source` through the channel's delay line and applies the limiter's gains on the way out.
    private func delay(_ source: UnsafeMutablePointer<Double>, channel: Int, count: Int) {
        let line = delays + channel * windowLength
        (line + latency).update(from: source, count: count)
        vDSP_vmulD(line, 1, gains, 1, result(channel), 1, vDSP_Length(count))
        line.update(from: line + count, count: latency)
    }

    private func write(_ left: Channel, _ right: Channel, mono: Bool, count: Int) {
        let n = vDSP_Length(count)
        if mono {
            vDSP_vaddD(result(0), 1, result(1), 1, scratch, 1, n)
            var half = 0.5
            vDSP_vsmulD(scratch, 1, &half, scratch, 1, n)
            vDSP_vdpsp(scratch, 1, left.samples, vDSP_Stride(left.stride), n)
        } else {
            vDSP_vdpsp(result(0), 1, left.samples, vDSP_Stride(left.stride), n)
            vDSP_vdpsp(result(1), 1, right.samples, vDSP_Stride(right.stride), n)
        }
    }

    /// Clears every filter's memory after a non-finite sample, so one bad buffer cannot silence the rest.
    private func resetFilters() {
        histories.update(repeating: 0, count: 2 * historiesPerChain)
        inputs.update(repeating: 0, count: 2 * stageLength)
    }

    /// `ramp[i]` = (start + i + 1) / length, clipped to 1.
    private func fillRamp(from start: Int, length: Int, count: Int) {
        var first = Double(start + 1) / Double(length)
        var step = 1 / Double(length)
        var zero = 0.0, one = 1.0
        vDSP_vrampD(&first, &step, ramp, 1, vDSP_Length(count))
        vDSP_vclipD(ramp, 1, &zero, &one, ramp, 1, vDSP_Length(count))
    }

    private func input(_ channel: Int) -> UnsafeMutablePointer<Double> { inputs + channel * stageLength }
    private func chainOutput(_ chain: Int, _ channel: Int) -> UnsafeMutablePointer<Double> {
        chainOutputs + (chain * 2 + channel) * Self.maxChunk
    }
    private func result(_ channel: Int) -> UnsafeMutablePointer<Double> { results + channel * Self.maxChunk }

    /// One channel of an AudioBufferList: where its first sample is, the step between samples, and its length.
    private struct Channel {
        let samples: UnsafeMutablePointer<Float>
        let stride: Int
        let frames: Int

        func advanced(by count: Int) -> Channel {
            Channel(samples: samples + count * stride, stride: stride, frames: frames - count)
        }
    }

    /// Channel `index` counted from buffer `firstBuffer`, across interleaved and non-interleaved buffers alike.
    private static func channel(_ index: Int, of list: UnsafeMutableAudioBufferListPointer,
                                from firstBuffer: Int) -> Channel? {
        var remaining = index
        var bufferIndex = max(firstBuffer, 0)
        while bufferIndex < list.count {
            let buffer = list[bufferIndex]
            let channels = Int(buffer.mNumberChannels)
            if remaining < channels {
                guard let data = buffer.mData else { return nil }
                let frames = Int(buffer.mDataByteSize) / (MemoryLayout<Float>.size * channels)
                return Channel(samples: data.assumingMemoryBound(to: Float.self) + remaining, stride: channels,
                               frames: frames)
            }
            remaining -= channels
            bufferIndex += 1
        }
        return nil
    }

    /// `environment` with denormals flushed to zero, which keeps decaying filter tails from slowing the CPU.
    private static func flushingDenormals(_ environment: fenv_t) -> fenv_t {
        var environment = environment
        #if arch(arm64)
        environment.__fpcr |= 0x0100_0000 // FZ
        #elseif arch(x86_64)
        environment.__mxcsr |= 0x8040 // FTZ and DAZ
        #endif
        return environment
    }
}

/// The renderer's own mutable state. Only the audio thread touches it after creation.
private struct RenderState {
    /// Which coefficient set plays: 0 or 1.
    var active = 0
    /// Samples into the current crossfade; equal to the fade length when none is running.
    var fadePosition: Int
    /// Samples into the fade-in at start.
    var startPosition = 0
    /// The limiter's release envelope after the last sample.
    var envelope = 1.0
    /// The last mailbox sequence taken.
    var seenSequence: UInt64 = 0
}
