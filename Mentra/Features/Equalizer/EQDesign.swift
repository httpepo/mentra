import Foundation

/// One biquad section, normalized so a0 is 1:
/// y[n] = b0·x[n] + b1·x[n-1] + b2·x[n-2] − a1·y[n-1] − a2·y[n-2]
struct Biquad: Equatable {
    var b0, b1, b2, a1, a2: Double

    static let identity = Biquad(b0: 1, b1: 0, b2: 0, a1: 0, a2: 0)

    /// Peaks overlap their neighbors about one band apart, so adjacent boosts merge into a smooth hill.
    static let peakQ = 1.0
    /// Shelf slope 1, the steepest shelf without a bump before the corner.
    static let shelfSlope = 1.0
    /// Band frequencies above this share of the sample rate are pulled down to it, safely below Nyquist.
    static let highestFrequencyRatio = 0.45

    /// The RBJ Audio EQ Cookbook filter for `band` at `gain` decibels, in double precision.
    /// A 0 dB band is the exact identity, so a flat curve passes samples through unchanged.
    init(band: EQBand, gain: Double, sampleRate: Double) {
        guard gain != 0 else {
            self = .identity
            return
        }
        let a = pow(10, gain / 40)
        let w0 = 2 * Double.pi * Self.designFrequency(band, sampleRate: sampleRate) / sampleRate
        let cosW0 = cos(w0)
        let sinW0 = sin(w0)
        switch band.shape {
        case .peak:
            let alpha = sinW0 / (2 * Self.peakQ)
            self.init(b0: 1 + alpha * a, b1: -2 * cosW0, b2: 1 - alpha * a,
                      a0: 1 + alpha / a, a1: -2 * cosW0, a2: 1 - alpha / a)
        case .lowShelf:
            let k = 2 * sqrt(a) * Self.shelfAlpha(a: a, sinW0: sinW0)
            self.init(b0: a * ((a + 1) - (a - 1) * cosW0 + k),
                      b1: 2 * a * ((a - 1) - (a + 1) * cosW0),
                      b2: a * ((a + 1) - (a - 1) * cosW0 - k),
                      a0: (a + 1) + (a - 1) * cosW0 + k,
                      a1: -2 * ((a - 1) + (a + 1) * cosW0),
                      a2: (a + 1) + (a - 1) * cosW0 - k)
        case .highShelf:
            let k = 2 * sqrt(a) * Self.shelfAlpha(a: a, sinW0: sinW0)
            self.init(b0: a * ((a + 1) + (a - 1) * cosW0 + k),
                      b1: -2 * a * ((a - 1) + (a + 1) * cosW0),
                      b2: a * ((a + 1) + (a - 1) * cosW0 - k),
                      a0: (a + 1) - (a - 1) * cosW0 + k,
                      a1: 2 * ((a - 1) - (a + 1) * cosW0),
                      a2: (a + 1) - (a - 1) * cosW0 - k)
        }
    }

    init(b0: Double, b1: Double, b2: Double, a1: Double, a2: Double) {
        self.b0 = b0
        self.b1 = b1
        self.b2 = b2
        self.a1 = a1
        self.a2 = a2
    }

    private init(b0: Double, b1: Double, b2: Double, a0: Double, a1: Double, a2: Double) {
        self.init(b0: b0 / a0, b1: b1 / a0, b2: b2 / a0, a1: a1 / a0, a2: a2 / a0)
    }

    /// The frequency `band` is designed at: its own, or the highest safe one when the sample rate is too low for it.
    static func designFrequency(_ band: EQBand, sampleRate: Double) -> Double {
        min(band.frequency, sampleRate * highestFrequencyRatio)
    }

    private static func shelfAlpha(a: Double, sinW0: Double) -> Double {
        sinW0 / 2 * sqrt((a + 1 / a) * (1 / shelfSlope - 1) + 2)
    }

    /// The section's gain in decibels at `frequency`.
    func decibels(at frequency: Double, sampleRate: Double) -> Double {
        let w = 2 * Double.pi * frequency / sampleRate
        let (cos1, sin1, cos2, sin2) = (cos(w), sin(w), cos(2 * w), sin(2 * w))
        let numeratorReal = b0 + b1 * cos1 + b2 * cos2
        let numeratorImaginary = -(b1 * sin1 + b2 * sin2)
        let denominatorReal = 1 + a1 * cos1 + a2 * cos2
        let denominatorImaginary = -(a1 * sin1 + a2 * sin2)
        let numerator = numeratorReal * numeratorReal + numeratorImaginary * numeratorImaginary
        let denominator = denominatorReal * denominatorReal + denominatorImaginary * denominatorImaginary
        return 10 * log10(numerator / denominator)
    }
}

/// One curve designed for one sample rate: a section per band in band order, then a preamp that takes back the
/// curve's largest boost so a full-scale signal still fits.
struct EQChain: Equatable {
    /// `packed` holds five coefficients per section (b0, b1, b2, a1, a2), then the preamp.
    static let packedCount = EQBand.allCases.count * 5 + 1
    static let preampIndex = packedCount - 1

    let sections: [Biquad]
    /// Linear gain applied after the sections. 1 when the curve never boosts.
    let preamp: Double
    let sampleRate: Double

    init(gains: EQGains, sampleRate: Double) {
        let sections = EQBand.allCases.map { Biquad(band: $0, gain: gains[$0], sampleRate: sampleRate) }
        self.sections = sections
        self.sampleRate = sampleRate
        let boost = Self.searchFrequencies(sampleRate: sampleRate)
            .map { frequency in sections.reduce(0) { $0 + $1.decibels(at: frequency, sampleRate: sampleRate) } }
            .max() ?? 0
        // Rounding leaves a cut-only curve a hair above 0 dB at its flat end; that is not a boost.
        preamp = boost > 0.001 ? pow(10, -boost / 20) : 1
    }

    /// The curve's gain in decibels at `frequency`, before the preamp.
    func curveDecibels(at frequency: Double) -> Double {
        sections.reduce(0) { $0 + $1.decibels(at: frequency, sampleRate: sampleRate) }
    }

    var preampDecibels: Double { 20 * log10(preamp) }

    /// The layout `EQRenderer` copies onto the audio thread.
    var packed: [Double] {
        sections.flatMap { [$0.b0, $0.b1, $0.b2, $0.a1, $0.a2] } + [preamp]
    }

    /// Where the combined curve can peak: everywhere from DC to Nyquist on a log grid, plus each band's frequency,
    /// where overlapping boosts add up.
    private static func searchFrequencies(sampleRate: Double) -> [Double] {
        let nyquist = sampleRate / 2
        let steps = 256
        let low = 10.0
        let grid = (0...steps).map { low * pow(nyquist / low, Double($0) / Double(steps)) }
        return [0] + grid + EQBand.allCases.map { Biquad.designFrequency($0, sampleRate: sampleRate) }
    }
}
