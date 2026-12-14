import AVFoundation
import NoizeCore

/// Values of one `AVAudioUnitEQ` band.
struct EQBandTarget: Equatable {
    var filterType: AVAudioUnitEQFilterType
    var frequency: Float
    var bandwidth: Float
    var gain: Float
    var bypass: Bool
}

/// Maps `EQSettings` to the 16 bands of `masterEQ` (docs/03 mục 7, bảng `masterEQ`).
enum EQMapper {
    static let bandCount = 16
    static let lowCutBands = 0...1
    static let lowShelfBand = 2
    static let parametricBands = 3...12
    static let highShelfBand = 13
    static let highCutBands = 14...15

    static func maxHighCut(sampleRate: Double) -> Float {
        Float(min(20_000, 0.45 * sampleRate))
    }

    static func targets(for eq: EQSettings, sampleRate: Double) -> [EQBandTarget] {
        let tilt = Float(eq.tilt.isFinite ? min(1, max(-1, eq.tilt)) : 0)
        let tiltBypass = abs(tilt) < 0.01
        let lowCut = eq.lowCutHz.isFinite ? eq.lowCutHz : 20
        let highCut = eq.highCutHz.isFinite ? eq.highCutHz : 20_000
        let lowCutFrequency = Float(min(1000, max(20, lowCut)))
        let highCutFrequency = min(maxHighCut(sampleRate: sampleRate), Float(max(1000, highCut)))

        var result: [EQBandTarget] = []
        result.reserveCapacity(bandCount)
        for _ in lowCutBands {
            result.append(EQBandTarget(filterType: .highPass, frequency: lowCutFrequency, bandwidth: 1, gain: 0, bypass: lowCut <= 20.5))
        }
        result.append(EQBandTarget(filterType: .lowShelf, frequency: 300, bandwidth: 1, gain: -4 * tilt, bypass: tiltBypass))
        for index in 0..<EQSettings.bandFrequencies.count {
            let gain = bandGain(eq, index)
            result.append(EQBandTarget(filterType: .parametric, frequency: Float(EQSettings.bandFrequencies[index]),
                                       bandwidth: 1, gain: gain, bypass: abs(gain) < 0.05))
        }
        result.append(EQBandTarget(filterType: .highShelf, frequency: 3000, bandwidth: 1, gain: 6 * tilt, bypass: tiltBypass))
        for _ in highCutBands {
            result.append(EQBandTarget(filterType: .lowPass, frequency: highCutFrequency, bandwidth: 1, gain: 0, bypass: highCut >= 19_950))
        }
        return result
    }

    /// Automatic loudness compensation: `−max(0, Δ)` with Δ the power mean of the 10 band gains (tilt included), ≥ −12 dB.
    static func globalGain(for eq: EQSettings) -> Float {
        let tilt = Float(eq.tilt.isFinite ? min(1, max(-1, eq.tilt)) : 0)
        let count = EQSettings.bandFrequencies.count
        var sum: Float = 0
        for index in 0..<count {
            var gain = bandGain(eq, index)
            let frequency = EQSettings.bandFrequencies[index]
            if frequency <= 250 { gain += -4 * tilt }
            if frequency >= 4000 { gain += 6 * tilt }
            sum += powf(10, gain / 10)
        }
        let delta = 10 * log10f(sum / Float(count))
        return max(-12, -max(0, delta))
    }

    /// Band value that has no audible effect: cut filters at their range edge, other bands at 0 dB.
    static func neutral(of band: EQBandTarget, sampleRate: Double) -> EQBandTarget {
        var value = band
        switch band.filterType {
        case .highPass: value.frequency = 20
        case .lowPass: value.frequency = maxHighCut(sampleRate: sampleRate)
        default: value.gain = 0
        }
        return value
    }

    /// Large changes (preset, reset, more than 3 dB or half an octave) are ramped. A bypassed band counts as its
    /// neutral value, so a band turning on or off with a small setting is a small change.
    static func isLargeChange(from current: [EQBandTarget], to target: [EQBandTarget], sampleRate: Double) -> Bool {
        guard current.count == target.count else { return true }
        for index in current.indices {
            if current[index].bypass && target[index].bypass { continue }
            let a = current[index].bypass ? neutral(of: current[index], sampleRate: sampleRate) : current[index]
            let b = target[index].bypass ? neutral(of: target[index], sampleRate: sampleRate) : target[index]
            if abs(a.gain - b.gain) > 3 { return true }
            if a.frequency > 0, b.frequency > 0, abs(log2f(b.frequency / a.frequency)) > 0.5 { return true }
        }
        return false
    }

    /// Gain linear in dB, frequency linear in log.
    static func interpolate(_ a: EQBandTarget, _ b: EQBandTarget, fraction: Float) -> EQBandTarget {
        let t = min(1, max(0, fraction))
        var value = b
        value.gain = a.gain + (b.gain - a.gain) * t
        if a.frequency > 0, b.frequency > 0 {
            value.frequency = a.frequency * powf(b.frequency / a.frequency, t)
        }
        value.bypass = false
        return value
    }

    private static func bandGain(_ eq: EQSettings, _ index: Int) -> Float {
        guard index < eq.bands.count, eq.bands[index].isFinite else { return 0 }
        return Float(min(EQSettings.gainRange.upperBound, max(EQSettings.gainRange.lowerBound, eq.bands[index])))
    }
}
