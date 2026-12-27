import Accelerate
import CoreAudio
import os

struct EQIOLayout: Equatable {
    var tapFirstBuffer = 0
    var left = 0
    var right = 1
}

final class EQRenderer {
    let sampleRate: Double
    let core: EQRenderCore

    init(sampleRate: Double, coefficients: [Double]) {
        self.sampleRate = sampleRate
        core = EQRenderCore(sampleRate: sampleRate, coefficients: coefficients)
    }

    func post(_ coefficients: [Double]) {
        core.post(coefficients)
    }

    deinit {
        core.deallocate()
    }
}

struct EQRenderCore {
    static let maxChunk = 512
    static let sectionCount = EQBand.allCases.count
    static let coefficientCount = EQChain.packedCount

    let sampleRate: Double
    let lookahead: Int
    let fadeLength: Int
    let ceiling: Double
    let release: Double

    var latency: Int { lookahead - 1 }

    private let state: UnsafeMutablePointer<RenderState>
    private let lock: UnsafeMutablePointer<os_unfair_lock>
    private let mailSequence: UnsafeMutablePointer<UInt64>
    private let mail: UnsafeMutablePointer<Double>

    private let memory: UnsafeMutablePointer<Double>
    private let coefficients: UnsafeMutablePointer<Double>
    private let histories: UnsafeMutablePointer<Double>
    private let inputs: UnsafeMutablePointer<Double>
    private let stages: UnsafeMutablePointer<Double>
    private let chainOutputs: UnsafeMutablePointer<Double>
    private let delays: UnsafeMutablePointer<Double>
    private let results: UnsafeMutablePointer<Double>
    private let peaks: UnsafeMutablePointer<Double>
    private let held: UnsafeMutablePointer<Double>
    private let required: UnsafeMutablePointer<Double>
    private let envelopes: UnsafeMutablePointer<Double>
    private let gains: UnsafeMutablePointer<Double>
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

    func post(_ values: [Double]) {
        precondition(values.count == Self.coefficientCount, "Expected an EQChain.packed layout")
        os_unfair_lock_lock(lock)
        values.withUnsafeBufferPointer { mail.update(from: $0.baseAddress!, count: Self.coefficientCount) }
        mailSequence.pointee &+= 1
        os_unfair_lock_unlock(lock)
    }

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

    private func resetFilters() {
        histories.update(repeating: 0, count: 2 * historiesPerChain)
        inputs.update(repeating: 0, count: 2 * stageLength)
    }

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

    private struct Channel {
        let samples: UnsafeMutablePointer<Float>
        let stride: Int
        let frames: Int

        func advanced(by count: Int) -> Channel {
            Channel(samples: samples + count * stride, stride: stride, frames: frames - count)
        }
    }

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

    private static func flushingDenormals(_ environment: fenv_t) -> fenv_t {
        var environment = environment
        #if arch(arm64)
        environment.__fpcr |= 0x0100_0000
        #elseif arch(x86_64)
        environment.__mxcsr |= 0x8040
        #endif
        return environment
    }
}

private struct RenderState {
    var active = 0
    var fadePosition: Int
    var startPosition = 0
    var envelope = 1.0
    var seenSequence: UInt64 = 0
}
