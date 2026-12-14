import Foundation

/// The generic controls of one recorded layer (docs/10 §2), evaluated from the sound's `ControlSpec` list and the
/// layer's resolved params. Main thread only; the generator copies the result into its render cells.
struct RecordingControlValues: Equatable {
    var gainDb: Double = 0
    var bedPosition: Double = 0
    var lowpassHz: Double = 20_000
    var highpassHz: Double = 20
    var tilt: Double = 0
    var width: Double = 1
    var wet: Double = 0
    var motionDb: Double = 0
    var rate: Double = 1
    /// 0 = no preference.
    var cycleSeconds: Double = 0
    var eventsPerMinute: Double = 0
    var eventGainDb: Double = 0
    /// −120 = off.
    var overlayDb: Double = -120
    /// 0 = no hall.
    var space: Double = 0

    static let overlayOffDb = -60.0

    /// dB kinds add up; other kinds: the last entry wins. Every value is clamped to its range.
    /// `hasOverlay` makes `overlayDb` default to 0 (otherwise the overlay is always off).
    static func evaluate(_ controls: [ControlSpec], params: [String: Double], hasOverlay: Bool) -> RecordingControlValues {
        var values = RecordingControlValues()
        var overlaySum = 0.0
        for control in controls {
            guard let value = resolve(control, params: params) else { continue }
            switch control.control {
            case .gainDb: values.gainDb += value
            case .eventGainDb: values.eventGainDb += value
            case .overlayDb: overlaySum += value
            case .motionDb: values.motionDb += value
            case .bedPosition: values.bedPosition = value
            case .lowpassHz: values.lowpassHz = value
            case .highpassHz: values.highpassHz = value
            case .tilt: values.tilt = value
            case .width: values.width = value
            case .wet: values.wet = value
            case .rate: values.rate = value
            case .cycleSeconds: values.cycleSeconds = value
            case .eventsPerMinute: values.eventsPerMinute = value
            case .space: values.space = value
            }
        }
        values.overlayDb = hasOverlay ? overlaySum : -120
        values.clamp()
        return values
    }

    /// The control's value: `map` when set (and its param is known), else `value`; nil when neither applies.
    static func resolve(_ control: ControlSpec, params: [String: Double]) -> Double? {
        if let map = control.map, let input = params[map.param], input.isFinite,
           map.input.count == 2, map.output.count == 2 {
            return mapValue(input, map: map)
        }
        if let value = control.value, value.isFinite { return value }
        return nil
    }

    /// input [a, b] → output [x, y], clamped outside [a, b]; "log" interpolates log(output) when both outputs are > 0;
    /// "recip" is output = k / input with k = x·a (an interval → a rate: exact 60/interval at every input).
    static func mapValue(_ input: Double, map: ParamMap) -> Double {
        let a = map.input[0], b = map.input[1]
        let x = map.output[0], y = map.output[1]
        if map.curve == "recip" {
            let clamped = min(max(a, b), max(min(a, b), input))
            let k = x * a
            if min(a, b) > 0, k > 0, k.isFinite { return k / clamped }
        }
        let t = a == b ? (input >= b ? 1 : 0) : min(1, max(0, (input - a) / (b - a)))
        if map.curve == "log", x > 0, y > 0 {
            return exp(log(x) + t * (log(y) - log(x)))
        }
        return x + t * (y - x)
    }

    private mutating func clamp() {
        gainDb = Self.limit(gainDb, -60, 24, fallback: 0)
        bedPosition = Self.limit(bedPosition, 0, 1, fallback: 0)
        lowpassHz = Self.limit(lowpassHz, 20, 20_000, fallback: 20_000)
        highpassHz = Self.limit(highpassHz, 20, 20_000, fallback: 20)
        tilt = Self.limit(tilt, -1, 1, fallback: 0)
        width = Self.limit(width, 0, 2, fallback: 1)
        wet = Self.limit(wet, 0, 1, fallback: 0)
        motionDb = Self.limit(motionDb, 0, 12, fallback: 0)
        rate = Self.limit(rate, 0.5, 2, fallback: 1)
        cycleSeconds = Self.limit(cycleSeconds, 0, 600, fallback: 0)
        eventsPerMinute = Self.limit(eventsPerMinute, 0, 600, fallback: 0)
        eventGainDb = Self.limit(eventGainDb, -60, 24, fallback: 0)
        overlayDb = Self.limit(overlayDb, -120, 24, fallback: -120)
        space = Self.limit(space, 0, 1, fallback: 0)
    }

    private static func limit(_ value: Double, _ low: Double, _ high: Double, fallback: Double) -> Double {
        guard value.isFinite else { return fallback }
        return min(high, max(low, value))
    }
}
