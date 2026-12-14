// Owner: noize-sound-recorded. Measures a recording for recordings.json: gainDb (§4), trim, exclude, cuts, rootHz (docs/10-BAN-THU.md §2, §4).
import Foundation
import NoizeAudio
import NoizeDSP

/// How a recording is analysed. The table below is the human decision per file; the numbers come from the measurement.
struct RecordingProfile {
    enum CutMode { case none, cycleValleys, drips }
    enum RootMode { case none, strongest, lowestNearStrongest }

    var kind: RecordingKind
    var segmentSeconds: [Double]? = nil
    var crossfadeSeconds: Double? = nil
    /// A 1 s window louder than the median by more than this is excluded (task rule: 6 dB). nil = rule off.
    var excludeRiseDb: Double? = 6
    /// Low-mid (125–1000 Hz) rise over the median that, without a matching rise above 4 kHz, marks speech, traffic or thumps. nil = off.
    var intrusionRiseDb: Double? = 6
    /// The low-mid band must also be above this absolute level (dBFS) to count, so codec noise under a steep high-pass never trips the rule.
    var intrusionFloorDb: Double = -55
    /// Exclude 1 s windows whose peak would pass the −1 dBFS ceiling after gain (rain drops on a mic, knocks), up to 25 % of the file.
    var peakExclusion = true
    var cuts: CutMode = .none
    var root: RootMode = .none
    /// One-shots: the trim ends where the level falls this far below the loudest 20 ms window (a long ring is cut once it is inaudible in a mix).
    var tailDb: Double = 55
    /// Frequency band searched for spectral peaks (Hz).
    var rootRange: [Double] = [40, 2500]
}

enum RecordingProfiles {
    // Segment lengths and crossfades were tuned with scripts/audit-recordings.sh (docs/progress/noize-sound-recorded.md, mục 7):
    // 3–8 s segments keep 10 minutes free of repeated 20 s windows; seams of birds and fire needed longer crossfades.
    // Dynamic recordings (wind, fire, ocean, birds, caves) have swells and bursts that are their character, so the loudness rule is off for them.
    static let table: [String: RecordingProfile] = [
        "rain-forest": .init(kind: .texture, segmentSeconds: [3, 8]),
        "rain-heavy": .init(kind: .texture, segmentSeconds: [3, 8]),
        "rain-tent": .init(kind: .texture, segmentSeconds: [5, 12]),
        "storm-downpour": .init(kind: .texture, segmentSeconds: [5, 12], intrusionRiseDb: nil),
        "storm-thunder": .init(kind: .texture, segmentSeconds: [5, 12], intrusionRiseDb: nil),
        "river-babbling": .init(kind: .texture, segmentSeconds: [5, 12]),
        "river-flowing": .init(kind: .texture, segmentSeconds: [5, 12]),
        "waterfall": .init(kind: .texture, segmentSeconds: [5, 12]),
        "ocean-gentle": .init(kind: .cycles, crossfadeSeconds: 0.6, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false, cuts: .cycleValleys),
        "ocean-waves": .init(kind: .cycles, crossfadeSeconds: 0.6, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false, cuts: .cycleValleys),
        "wind-trees": .init(kind: .texture, segmentSeconds: [4, 8], crossfadeSeconds: 1.0, excludeRiseDb: nil, intrusionRiseDb: nil),
        "wind-howling": .init(kind: .texture, segmentSeconds: [4, 8], crossfadeSeconds: 1.0, excludeRiseDb: nil, intrusionRiseDb: nil),
        "fire-crackling": .init(kind: .texture, segmentSeconds: [4, 10], excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false),
        "fire-forest": .init(kind: .texture, segmentSeconds: [4, 10], crossfadeSeconds: 0.5, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false),
// NIGHT (wave 5): night-* recordings. Textures are stationary choruses or bird beds, so the loudness and intrusion rules are off.
        "night-crickets-tree": .init(kind: .texture, segmentSeconds: [5, 12], crossfadeSeconds: 1.0, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false, root: .strongest, rootRange: [2000, 9000]),
        "night-crickets-field": .init(kind: .texture, segmentSeconds: [5, 12], crossfadeSeconds: 1.0, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false, root: .strongest, rootRange: [2000, 9000]),
        "night-insects-jungle": .init(kind: .texture, segmentSeconds: [5, 12], crossfadeSeconds: 1.0, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false),
        "night-insects-mulu": .init(kind: .texture, segmentSeconds: [5, 12], crossfadeSeconds: 1.0, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false),
        "night-cicadas-orchestra": .init(kind: .texture, segmentSeconds: [5, 12], crossfadeSeconds: 1.0, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false, root: .strongest, rootRange: [2000, 9000]),
        "night-cicadas-pulse": .init(kind: .texture, segmentSeconds: [4, 10], crossfadeSeconds: 0.8, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false, root: .strongest, rootRange: [2000, 9000]),
        "night-frogs-marsh": .init(kind: .texture, segmentSeconds: [5, 12], crossfadeSeconds: 1.0, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false, root: .strongest, rootRange: [150, 3000]),
        "night-frogs-paddy": .init(kind: .texture, segmentSeconds: [5, 12], crossfadeSeconds: 1.0, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false, root: .strongest, rootRange: [150, 3000]),
        "night-owl-calm": .init(kind: .oneshot, root: .strongest, rootRange: [300, 1500]),
        "night-owl-tawny": .init(kind: .oneshot, root: .strongest, rootRange: [300, 1500]),
        "night-owl-castle": .init(kind: .oneshot, root: .strongest, rootRange: [300, 1500]),
        "night-birds-bed-woods": .init(kind: .texture, segmentSeconds: [4, 9], crossfadeSeconds: 0.8, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false),
        "night-birds-bed-spring": .init(kind: .texture, segmentSeconds: [4, 10], crossfadeSeconds: 0.8, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false),
        "night-birds-calls-woods": .init(kind: .oneshot),
        "night-birds-calls-spring": .init(kind: .oneshot),
        "night-birds-calls-dawn": .init(kind: .oneshot),
        "night-birds-calls-morning": .init(kind: .oneshot),
        "night-frogs-calls": .init(kind: .oneshot),
        "night-owl-air": .init(kind: .texture, segmentSeconds: [5, 12], crossfadeSeconds: 1.0, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false),
        "night-cat-purr": .init(kind: .texture, segmentSeconds: [4, 9], crossfadeSeconds: 1.0, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false),
        // Wave 6 CAVE (docs/progress/noize-w6-cave.md): one pool of separate drips cut from real cave recordings (cuts come
        // from the build script, so no drip detection here) and three quiet cave beds (air, distant water, a large chamber).
        "cave-drips": .init(kind: .oneshot),
        "cave-air-sandstone": .init(kind: .texture, segmentSeconds: [4, 10], crossfadeSeconds: 1.0, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false),
        "cave-air-stream": .init(kind: .texture, segmentSeconds: [6, 14], crossfadeSeconds: 1.0, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false),
        "cave-air-chamber": .init(kind: .texture, segmentSeconds: [4, 9], crossfadeSeconds: 1.0, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false),
        "chimes": .init(kind: .texture, segmentSeconds: [4, 9], crossfadeSeconds: 1.0, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false, root: .strongest),
        "tanpura": .init(kind: .texture, segmentSeconds: [4, 8], crossfadeSeconds: 1.0, excludeRiseDb: nil, intrusionRiseDb: nil, root: .lowestNearStrongest),
        // Wave 5 TRAVEL. Steady drones and washes keep the default loudness rules; a pass-by one-shot is one vehicle, a bed with vehicles in it keeps them.
        "travel-airplane-calm": .init(kind: .texture, segmentSeconds: [6, 14], crossfadeSeconds: 1.5),
        "travel-airplane-cruise": .init(kind: .texture, segmentSeconds: [6, 14], crossfadeSeconds: 1.5),
        "travel-road-night": .init(kind: .texture, segmentSeconds: [5, 12], crossfadeSeconds: 1.0, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false),
        "travel-car-pass-1": .init(kind: .oneshot),
        "travel-car-pass-2": .init(kind: .oneshot),
        "travel-car-pass-3": .init(kind: .oneshot),
        "travel-car-pass-4": .init(kind: .oneshot),
        "travel-car-pass-5": .init(kind: .oneshot),
        "travel-car-pass-6": .init(kind: .oneshot),
        "travel-car-pass-7": .init(kind: .oneshot),
        "travel-train-smooth": .init(kind: .texture, segmentSeconds: [5, 12], crossfadeSeconds: 1.0, excludeRiseDb: nil, intrusionRiseDb: nil),
        "travel-train-clack": .init(kind: .texture, segmentSeconds: [4, 10], crossfadeSeconds: 0.5, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false),
        "travel-city-far": .init(kind: .texture, segmentSeconds: [6, 14], crossfadeSeconds: 1.5),
        "travel-city-near": .init(kind: .texture, segmentSeconds: [6, 14], crossfadeSeconds: 1.5),
        "travel-highway-wash": .init(kind: .texture, segmentSeconds: [6, 14], crossfadeSeconds: 1.5, excludeRiseDb: nil, intrusionRiseDb: nil),
        "travel-highway-trucks": .init(kind: .texture, segmentSeconds: [6, 14], crossfadeSeconds: 1.5, excludeRiseDb: nil, intrusionRiseDb: nil),
        "travel-cafe-quiet": .init(kind: .texture, segmentSeconds: [3, 7], crossfadeSeconds: 0.75, excludeRiseDb: 8, intrusionRiseDb: nil),
        "travel-cafe-chat": .init(kind: .texture, segmentSeconds: [3, 7], crossfadeSeconds: 0.75, excludeRiseDb: 8, intrusionRiseDb: nil),
        "travel-cafe-busy": .init(kind: .texture, segmentSeconds: [3, 7], crossfadeSeconds: 0.75, excludeRiseDb: 8, intrusionRiseDb: nil),
        "travel-library-quiet": .init(kind: .texture, segmentSeconds: [3, 7], crossfadeSeconds: 0.75, excludeRiseDb: 8, intrusionRiseDb: nil, peakExclusion: false),
        "travel-library-whisper": .init(kind: .texture, segmentSeconds: [3, 7], crossfadeSeconds: 0.75, excludeRiseDb: 8, intrusionRiseDb: nil, peakExclusion: false),
        "travel-crowd-market": .init(kind: .texture, segmentSeconds: [3, 7], crossfadeSeconds: 0.75, excludeRiseDb: 8, intrusionRiseDb: nil),
        "travel-crowd-murmur": .init(kind: .texture, segmentSeconds: [3, 7], crossfadeSeconds: 0.75, excludeRiseDb: 8, intrusionRiseDb: nil),
        "bell-bowl-1": .init(kind: .oneshot, root: .lowestNearStrongest, tailDb: 30),
        "bell-bowl-2": .init(kind: .oneshot, root: .lowestNearStrongest, tailDb: 30),
        "bell-bowl-3": .init(kind: .oneshot, root: .lowestNearStrongest, tailDb: 30),
        "thunder-1": .init(kind: .oneshot),
        "thunder-2": .init(kind: .oneshot),
        "thunder-3": .init(kind: .oneshot),
        "thunder-4": .init(kind: .oneshot),
        "thunder-5": .init(kind: .oneshot),
        "thunder-6": .init(kind: .oneshot),
        // Wave 5 WATER: close-mic brook gurgle (pitched bubbles) for stream and waterfall detail.
        "water-brook-gurgle": .init(kind: .texture, segmentSeconds: [4, 9]),
        // Wave 5 HOME (docs/progress/noize-w5-home.md). Steady motors: long segments and crossfades keep the hum free of seams;
        // the washer's drum rhythm is a cycle (valley to valley); the clock is one tick per slice; typing is bursty, so no loudness/peak rules.
        "home-fan-low": .init(kind: .texture, segmentSeconds: [5, 12], crossfadeSeconds: 2.0, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false),
        "home-fan-mid": .init(kind: .texture, segmentSeconds: [5, 12], crossfadeSeconds: 2.0, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false),
        "home-fan-high": .init(kind: .texture, segmentSeconds: [5, 12], crossfadeSeconds: 2.0, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false),
        "home-ac": .init(kind: .texture, segmentSeconds: [6, 14], crossfadeSeconds: 2.0, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false),
        "home-washer-slow": .init(kind: .cycles, crossfadeSeconds: 0.6, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false, cuts: .cycleValleys),
        "home-washer-fast": .init(kind: .cycles, crossfadeSeconds: 0.6, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false, cuts: .cycleValleys),
        "home-clock": .init(kind: .oneshot, cuts: .drips),
        "home-typing-slow": .init(kind: .texture, segmentSeconds: [4, 10], crossfadeSeconds: 0.4, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false),
        "home-typing-mid": .init(kind: .texture, segmentSeconds: [4, 10], crossfadeSeconds: 0.4, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false),
        "home-typing-fast": .init(kind: .texture, segmentSeconds: [4, 10], crossfadeSeconds: 0.4, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false),
        // Wave 5 HOME, second batch: motors that run steadily (no gusts, no on/off), so no loudness/peak rules.
        "home-ceilingfan-slow": .init(kind: .texture, segmentSeconds: [3, 7], crossfadeSeconds: 0.75, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false),
        "home-ceilingfan-fast": .init(kind: .texture, segmentSeconds: [3, 7], crossfadeSeconds: 0.75, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false),
        "home-fridge": .init(kind: .texture, segmentSeconds: [4, 9], crossfadeSeconds: 1.0, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false),
        "home-vacuum": .init(kind: .texture, segmentSeconds: [4, 9], crossfadeSeconds: 1.0, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false),
        "home-hairdryer": .init(kind: .texture, segmentSeconds: [3, 7], crossfadeSeconds: 0.75, excludeRiseDb: nil, intrusionRiseDb: nil, peakExclusion: false),
        // Wave 5 rain: tropical and Vietnamese rain (monsoon downpour, tin roofs, close leaves, porch).
        "rain-monsoon-muine": .init(kind: .texture, segmentSeconds: [5, 12]),
        "rain-tin-medium": .init(kind: .texture, segmentSeconds: [5, 12]),
        "rain-tin-tropical": .init(kind: .texture, segmentSeconds: [5, 12]),
        "rain-tin-heavy": .init(kind: .texture, segmentSeconds: [6, 14]),
        "rain-leaves-close": .init(kind: .texture, segmentSeconds: [3, 7]),
        // Wave 6 RAIN (docs/progress/noize-w6-rain.md): soft fine light rain (rain_light); thin rain, leaf drips and gutter drips (rain_ending).
        "rain-light-puddle": .init(kind: .texture, segmentSeconds: [4, 10], crossfadeSeconds: 1.0),
        "rain-light-banana": .init(kind: .texture, segmentSeconds: [4, 10], crossfadeSeconds: 1.0),
        "rain-ending-drizzle": .init(kind: .texture, segmentSeconds: [4, 10], crossfadeSeconds: 1.0),
        "rain-ending-leaves": .init(kind: .texture, segmentSeconds: [4, 9], crossfadeSeconds: 1.0, excludeRiseDb: nil),
        "rain-ending-gutter": .init(kind: .oneshot, cuts: .drips),
    ]
}

/// Everything measured for one recording. Times in seconds, levels in dBFS (mean power over channels).
struct RecordingMeasurement: Codable {
    var id: String
    var kind: String
    var duration: Double = 0
    var rawRmsDb: Double = 0
    var rawPeakDb: Double = 0
    var centroidHz: Double = 0
    var octaveBandsDb: [Double] = []
    var levelP10Db: Double = 0
    var levelP50Db: Double = 0
    var levelP90Db: Double = 0
    var headDb: [Double] = []       // first 6 × 0.5 s windows, relative to the median
    var tailDb: [Double] = []       // last 6 × 0.5 s windows, relative to the median
    var trim: [Double]?
    var exclude: [[Double]] = []
    var usableSeconds: Double = 0
    var usableRmsDb: Double = 0     // oneshot: gated active RMS (SignalStats.gatedRmsDb)
    var usableLufsDb: Double = 0    // K-weighted gated loudness (Loudness.kWeightedDb), the meter of scripts/calibrate-loudness.sh
    var usablePeakDb: Double = 0
    var gainDb: Double = 0
    var rmsAfterGainDb: Double = 0
    var lufsAfterGainDb: Double = 0
    var peakAfterGainDb: Double = 0
    var cuts: [Double]?
    var cycleLengths: [Double] = []
    var dripsPerMinute: Double?
    var rootHz: Double?
    var spectralPeaks: [[Double]] = []   // [Hz, dB]
    var notes: [String] = []
}

enum RecordingAnalyzer {
    static let referenceRmsDb = -20.0
    static let referencePeakDb = -6.0
    static let peakCeilingDb = -1.0
    /// docs/10 §4: texture and cycles are measured after the first 0.5 s of the file.
    static let measureAfter = 0.5
    static let tolerance = 1.5
    static let maxExcludedShare = 0.25

    static func analyze(id: String, profile: RecordingProfile, audio: RecordingAudio) -> RecordingMeasurement {
        let duration = audio.duration
        let power = PowerSeries(channels: audio.channels, sampleRate: audio.sampleRate)
        var m = RecordingMeasurement(id: id, kind: profile.kind.rawValue)
        m.duration = Stats.round(duration)
        m.rawRmsDb = Stats.round(power.db(from: 0, to: duration), 2)
        m.rawPeakDb = Stats.round(20 * log10(max(Double(audio.peak(from: 0, to: duration)), 1e-9)), 2)

        let mono = audio.mono()
        m.centroidHz = Stats.round(Double(SpectrumAnalyzer.centroidHz(mono, sampleRate: audio.sampleRate)), 0)
        m.octaveBandsDb = SpectrumAnalyzer.octaveBandLevelsDb(mono, sampleRate: audio.sampleRate).map { Stats.round(Double($0), 1) }

        let levels = power.envelope(window: 1.0, hop: 0.5).map { $0.db }
        m.levelP10Db = Stats.round(Stats.percentile(levels, 0.1), 1)
        m.levelP50Db = Stats.round(Stats.percentile(levels, 0.5), 1)
        m.levelP90Db = Stats.round(Stats.percentile(levels, 0.9), 1)
        let median = Stats.median(power.envelope(window: 0.5, hop: 0.5).map { $0.db })
        m.headDb = (0..<6).map { Stats.round(power.db(from: Double($0) * 0.5, to: Double($0 + 1) * 0.5) - median, 1) }
        m.tailDb = (0..<6).map { k in
            let end = duration - Double(5 - k) * 0.5
            return Stats.round(power.db(from: end - 0.5, to: end) - median, 1)
        }

        switch profile.kind {
        case .oneshot: analyzeOneShot(&m, profile: profile, audio: audio, power: power, mono: mono)
        case .texture, .cycles: analyzeContinuous(&m, profile: profile, audio: audio, power: power, mono: mono)
        }
        return m
    }

    // MARK: Texture and cycles

    private struct Level {
        var rmsDb = -120.0
        var lufsDb = -120.0
        var peakDb = -120.0
        var seconds = 0.0
    }

    /// RMS, K-weighted loudness and peak over the given usable ranges (each starting no earlier than `measureAfter`).
    private static func measure(_ ranges: [(Double, Double)], audio: RecordingAudio, power: PowerSeries) -> Level {
        let measured = ranges.compactMap { range -> (Double, Double)? in
            let a = max(range.0, measureAfter)
            return range.1 > a ? (a, range.1) : nil
        }
        var level = Level()
        level.seconds = measured.reduce(0) { $0 + ($1.1 - $1.0) }
        guard level.seconds > 0.5 else { return level }
        let energy = measured.reduce(0) { $0 + power.energy(from: $1.0, to: $1.1) }
        level.rmsDb = Stats.db(energy / (level.seconds * audio.sampleRate))
        let peak = measured.reduce(0.0) { max($0, Double(audio.peak(from: $1.0, to: $1.1))) }
        level.peakDb = 20 * log10(max(peak, 1e-9))
        var left: [Float] = [], right: [Float] = []
        let second = audio.channels.count > 1 ? 1 : 0
        for range in measured {
            let a = audio.frame(range.0), b = audio.frame(range.1)
            left.append(contentsOf: audio.channels[0][a..<b])
            right.append(contentsOf: audio.channels[second][a..<b])
        }
        let lufs = Double(Loudness.kWeightedDb(left: left, right: right, sampleRate: audio.sampleRate))
        level.lufsDb = lufs.isFinite ? lufs : level.rmsDb
        return level
    }

    private static func analyzeContinuous(_ m: inout RecordingMeasurement, profile: RecordingProfile, audio: RecordingAudio,
                                          power: PowerSeries, mono: [Float]) {
        let duration = audio.duration
        let trimRange = continuousTrim(power, duration: duration)
        let start = trimRange?[0] ?? 0
        let end = trimRange?[1] ?? duration
        m.trim = trimRange
        var notes: [String] = []

        // Cycle valleys come first: exclusions snap outward to them so no cycle straddles an excluded span.
        let snap = profile.cuts == .cycleValleys
        var valleys: [Double] = []
        if snap { valleys = cycleValleys(power, from: start, to: end, minSeparation: 4.0) }
        func finalize(_ spans: [[Double]]) -> [[Double]] {
            var out = merge(spans, gap: 1.0)
            if snap, !out.isEmpty { out = snapOutward(out, to: valleys, from: start, to: end) }
            return absorbShortGaps(out, from: start, to: end, minGap: snap ? 4.0 : 3.0)
        }
        func excludedSeconds(_ spans: [[Double]]) -> Double { spans.reduce(0) { $0 + ($1[1] - $1[0]) } }

        var spans = finalize(detectExclusions(power: power, mono: mono, sampleRate: audio.sampleRate, from: start, to: end,
                                              profile: profile, notes: &notes))

        // Rain drops on the mic, knocks: windows that would pass the ceiling at the gain the rest of the file needs.
        if profile.peakExclusion {
            let peaks = PeakSeries(channels: audio.channels, sampleRate: audio.sampleRate)
            for _ in 0..<4 {
                let level = measure(subtract(from: start, to: end, spans), audio: audio, power: power)
                let limit = peakCeilingDb - (referenceRmsDb - level.rmsDb)
                var extra: [[Double]] = []
                var t = start
                while t + 1.0 <= end {
                    if 20 * log10(max(Double(peaks.peak(from: t, to: t + 1.0)), 1e-9)) > limit {
                        extra.append([max(start, t - 0.25), min(end, t + 1.25)])
                    }
                    t += 0.5
                }
                if extra.isEmpty { break }
                let candidate = finalize(spans + extra)
                let share = excludedSeconds(candidate) / max(1, end - start)
                if share > maxExcludedShare {
                    notes.append(String(format: "đỉnh quá ceiling ở %d cửa sổ 1 s nhưng loại bỏ sẽ mất %.0f%% file: giữ lại", extra.count, share * 100))
                    break
                }
                spans = candidate
                notes.append("đỉnh: loại thêm \(extra.count) cửa sổ 1 s có đỉnh vượt −1 dBFS sau gain")
            }
        }
        m.exclude = spans.map { [Stats.round($0[0], 2), Stats.round($0[1], 2)] }

        let ranges = subtract(from: start, to: end, spans)
        m.usableSeconds = Stats.round(ranges.reduce(0) { $0 + ($1.1 - $1.0) }, 1)
        let level = measure(ranges, audio: audio, power: power)
        m.usableRmsDb = Stats.round(level.rmsDb, 2)
        m.usableLufsDb = Stats.round(level.lufsDb, 2)
        m.usablePeakDb = Stats.round(level.peakDb, 2)

        // Level: RMS (docs/10 §4). The algorithmic sounds sit at RMS −20 with catalog gainDb 0; K-weighted loudness (reported only)
        // reads 2–8 dB higher than that RMS, more for bright sounds, so it is not used to set the gain.
        var gain = referenceRmsDb - level.rmsDb
        let levelGain = gain
        if level.peakDb + gain > peakCeilingDb {
            gain = max(peakCeilingDb - level.peakDb, levelGain - tolerance)
            notes.append(String(format: "đỉnh: gain kẹp từ %.1f xuống %.1f", levelGain, gain))
            if level.peakDb + gain > peakCeilingDb + 0.05 {
                notes.append(String(format: "đỉnh sau gain %.1f dBFS vẫn > −1 (vượt %.1f dB): limiter của chuỗi phải gánh", level.peakDb + gain,
                                    level.peakDb + gain - peakCeilingDb))
            }
        }
        m.gainDb = Stats.round(gain, 1)
        m.rmsAfterGainDb = Stats.round(level.rmsDb + m.gainDb, 1)
        m.lufsAfterGainDb = Stats.round(level.lufsDb + m.gainDb, 1)
        m.peakAfterGainDb = Stats.round(level.peakDb + m.gainDb, 1)

        if snap {
            m.cuts = valleys.map { Stats.round($0, 2) }
            m.cycleLengths = zip(valleys, valleys.dropFirst()).map { Stats.round($1 - $0, 2) }
        }
        if profile.cuts == .drips { addDripCuts(&m, audio: audio, mono: mono, from: start, to: end) }
        if profile.root != .none {
            let peaks = spectralPeaks(mono: mono, sampleRate: audio.sampleRate, from: start, to: end, range: profile.rootRange)
            m.spectralPeaks = peaks.map { [Stats.round($0.hz, 1), Stats.round($0.db, 1)] }
            m.rootHz = pickRoot(peaks, mode: profile.root)
        }
        m.notes = notes
    }

    /// Removes fades and silence at both ends: the first/last 0.5 s window whose level is within 4 dB of the median
    /// and stays within 8 dB for the following 1 s. nil when the file needs no trim.
    static func continuousTrim(_ power: PowerSeries, duration: Double) -> [Double]? {
        let env = power.envelope(window: 0.5, hop: 0.1)
        guard env.count > 30 else { return nil }
        let median = Stats.median(env.map { $0.db })
        let reach = 10
        let first = env.indices.first { i in
            env[i].db >= median - 4 && env[i...min(env.count - 1, i + reach)].allSatisfy { $0.db >= median - 8 }
        }
        let last = env.indices.last { j in
            env[j].db >= median - 4 && env[max(0, j - reach)...j].allSatisfy { $0.db >= median - 8 }
        }
        guard let first, let last, last > first else { return nil }
        var start = env[first].t
        var end = env[last].t + 0.5
        start = start < 0.05 ? 0 : Stats.round((start * 10).rounded(.up) / 10 + 0.1, 1)
        end = duration - end < 0.05 ? duration : Stats.round((end * 10).rounded(.down) / 10 - 0.1, 1)
        if start == 0, end >= duration { return nil }
        return [start, Stats.round(end, 3)]
    }

    /// 1 s windows (hop 0.5 s) louder than the median by `excludeRiseDb`, or with a low-mid rise not matched above 4 kHz.
    private static func detectExclusions(power: PowerSeries, mono: [Float], sampleRate: Double, from start: Double, to end: Double,
                                         profile: RecordingProfile, notes: inout [String]) -> [[Double]] {
        guard profile.excludeRiseDb != nil || profile.intrusionRiseDb != nil else { return [] }
        let windows = power.envelope(window: 1.0, hop: 0.5, from: start, to: end)
        guard windows.count > 4 else { return [] }
        let medianLevel = Stats.median(windows.map { $0.db })
        var lowMid: [Double] = []
        var high: [Double] = []
        if profile.intrusionRiseDb != nil {
            for w in windows {
                let a = Int(w.t * sampleRate), b = min(mono.count, a + Int(sampleRate))
                let bands = SpectrumAnalyzer.octaveBandLevelsDb(Array(mono[a..<b]), sampleRate: sampleRate).map { Double($0) }
                lowMid.append(Stats.db(bands[2...4].reduce(0) { $0 + pow(10, $1 / 10) }))
                high.append(Stats.db(bands[7...8].reduce(0) { $0 + pow(10, $1 / 10) }))
            }
        }
        let lowMedian = Stats.median(lowMid)
        let highMedian = Stats.median(high)
        var spans: [[Double]] = []
        var loud = 0, intrusion = 0
        for (i, w) in windows.enumerated() {
            var flagged = false
            if let rise = profile.excludeRiseDb, w.db - medianLevel > rise {
                flagged = true
                loud += 1
            } else if let rise = profile.intrusionRiseDb {
                let lowRise = lowMid[i] - lowMedian
                let highRise = high[i] - highMedian
                if lowRise >= rise, lowRise - highRise >= 4, lowMid[i] > profile.intrusionFloorDb {
                    flagged = true
                    intrusion += 1
                }
            }
            if flagged { spans.append([max(start, w.t - 0.25), min(end, w.t + 1.0 + 0.25)]) }
        }
        if loud > 0 { notes.append("loại \(loud) cửa sổ 1 s to hơn trung vị > \(profile.excludeRiseDb ?? 0) dB") }
        if intrusion > 0 { notes.append("loại \(intrusion) cửa sổ 1 s có trầm-trung (125–1000 Hz) nổi lên: tiếng người, xe hoặc va chạm") }
        return spans
    }

    private static func merge(_ spans: [[Double]], gap: Double) -> [[Double]] {
        var merged: [[Double]] = []
        for span in spans.sorted(by: { $0[0] < $1[0] }) {
            if var last = merged.last, span[0] <= last[1] + gap {
                last[1] = max(last[1], span[1])
                merged[merged.count - 1] = last
            } else {
                merged.append(span)
            }
        }
        return merged
    }

    /// Pieces of [from, to] not covered by `spans` (spans sorted, merged).
    private static func subtract(from: Double, to: Double, _ spans: [[Double]]) -> [(Double, Double)] {
        var result: [(Double, Double)] = []
        var cursor = from
        for span in spans {
            if span[0] > cursor { result.append((cursor, min(span[0], to))) }
            cursor = max(cursor, span[1])
        }
        if cursor < to { result.append((cursor, to)) }
        return result.filter { $0.1 > $0.0 }
    }

    /// Usable pieces shorter than `minGap` cannot host a segment: they are excluded too.
    private static func absorbShortGaps(_ spans: [[Double]], from: Double, to: Double, minGap: Double) -> [[Double]] {
        var all = spans
        for piece in subtract(from: from, to: to, spans) where piece.1 - piece.0 < minGap {
            all.append([piece.0, piece.1])
        }
        return merge(all, gap: 0)
    }

    /// Cycles: a cycle that touches an exclusion is skipped by the engine, so exclusions start and end on cut points.
    private static func snapOutward(_ spans: [[Double]], to cuts: [Double], from: Double, to end: Double) -> [[Double]] {
        guard !cuts.isEmpty else { return spans }
        let snapped = spans.map { span -> [Double] in
            let a = cuts.last(where: { $0 <= span[0] }) ?? from
            let b = cuts.first(where: { $0 >= span[1] }) ?? end
            return [a, b]
        }
        return merge(snapped, gap: 0)
    }

    /// Valleys of the 0.5 s envelope, most prominent first, at least `minSeparation` apart (docs/10 §2 cycles).
    static func cycleValleys(_ power: PowerSeries, from: Double, to: Double, minSeparation: Double) -> [Double] {
        let hop = 0.1
        let env = power.envelope(window: 0.5, hop: hop, from: from, to: to)
        let near = Int(1.5 / hop), far = Int(6.0 / hop)
        guard env.count > far else { return [] }
        var candidates: [(time: Double, prominence: Double)] = []
        for i in near..<(env.count - near) {
            let value = env[i].db
            let neighbourhood = env[(i - near)...(i + near)]
            guard neighbourhood.allSatisfy({ $0.db >= value }) else { continue }
            let left = env[max(0, i - far)...i].map { $0.db }.max() ?? value
            let right = env[i...min(env.count - 1, i + far)].map { $0.db }.max() ?? value
            let prominence = min(left, right) - value
            if prominence >= 1.5 { candidates.append((env[i].t + 0.25, prominence)) }
        }
        var chosen: [Double] = []
        for candidate in candidates.sorted(by: { $0.prominence > $1.prominence }) {
            if chosen.allSatisfy({ abs($0 - candidate.time) >= minSeparation }) { chosen.append(candidate.time) }
        }
        return chosen.sorted()
    }

    // MARK: One-shots

    private static func analyzeOneShot(_ m: inout RecordingMeasurement, profile: RecordingProfile, audio: RecordingAudio,
                                       power: PowerSeries, mono: [Float]) {
        let duration = audio.duration
        let env = power.envelope(window: 0.02, hop: 0.01)
        let peakEnv = env.map { $0.db }.max() ?? -120
        let first = env.first { $0.db >= peakEnv - 45 }?.t ?? 0
        let last = env.last { $0.db >= peakEnv - profile.tailDb }?.t ?? duration
        let start = max(0, Stats.round(first - 0.05, 2))
        let end = min(duration, Stats.round(last + 0.2, 2))
        m.trim = start < 0.03 && duration - end < 0.03 ? nil : [start, end]
        let a = m.trim?[0] ?? 0
        let b = m.trim?[1] ?? duration
        m.usableSeconds = Stats.round(b - a, 1)

        let peak = Double(audio.peak(from: a, to: b))
        m.usablePeakDb = Stats.round(20 * log10(max(peak, 1e-9)), 2)
        let second = audio.channels.count > 1 ? 1 : 0
        let left = Array(audio.channels[0][audio.frame(a)..<audio.frame(b)])
        let right = Array(audio.channels[second][audio.frame(a)..<audio.frame(b)])
        let active = Double(SignalStats.gatedRmsDb(left: left, right: right, sampleRate: audio.sampleRate))
        let lufs = Double(Loudness.kWeightedDb(left: left, right: right, sampleRate: audio.sampleRate))
        m.usableRmsDb = Stats.round(active, 2)
        m.usableLufsDb = Stats.round(lufs.isFinite ? lufs : active, 2)
        m.gainDb = Stats.round(referencePeakDb - m.usablePeakDb, 1)
        m.rmsAfterGainDb = Stats.round(active + m.gainDb, 1)
        m.lufsAfterGainDb = Stats.round(m.usableLufsDb + m.gainDb, 1)
        m.peakAfterGainDb = Stats.round(m.usablePeakDb + m.gainDb, 1)

        if profile.cuts == .drips { addDripCuts(&m, audio: audio, mono: mono, from: a, to: b) }
        if profile.root != .none {
            let peakTime = env.max { $0.db < $1.db }?.t ?? 0
            let from = min(duration - 1, peakTime + 1.0)
            let to = min(duration, from + 10)
            let peaks = spectralPeaks(mono: mono, sampleRate: audio.sampleRate, from: from, to: to, range: profile.rootRange)
            m.spectralPeaks = peaks.map { [Stats.round($0.hz, 1), Stats.round($0.db, 1)] }
            m.rootHz = pickRoot(peaks, mode: profile.root)
        }
    }

    /// Drip-like events: onsets (5 ms envelope rising 9 dB above the previous 300 ms median, ≥ 150 ms apart), cut 20 ms before the attack.
    /// The last cut is the end of the usable span so the final slice has an end.
    private static func addDripCuts(_ m: inout RecordingMeasurement, audio: RecordingAudio, mono: [Float], from a: Double, to b: Double) {
        let trimmed = Array(mono[audio.frame(a)..<audio.frame(b)])
        let envDb = SignalStats.envelopeDb(trimmed, sampleRate: audio.sampleRate, windowMs: 5)
        let onsets = SignalStats.onsets(envelopeDb: envDb, windowMs: 5, riseDb: 9, minGapMs: 150)
        let times = onsets.map { max(a, a + Double($0) * 0.005 - 0.02) }
        m.cuts = times.map { Stats.round($0, 3) } + [Stats.round(b, 3)]
        m.dripsPerMinute = Stats.round(Double(onsets.count) / max(1, (b - a) / 60), 1)
    }

    // MARK: Pitch

    struct SpectralPeak {
        let hz: Double
        let db: Double
    }

    /// Strongest spectral peaks inside `range` of the averaged spectrum (Welch 32768), at least 4 % apart.
    static func spectralPeaks(mono: [Float], sampleRate: Double, from: Double, to: Double, range: [Double] = [40, 2500], count: Int = 8) -> [SpectralPeak] {
        let a = min(mono.count, Int(from * sampleRate)), b = min(mono.count, Int(to * sampleRate))
        guard b - a > 65_536 else { return [] }
        let size = 32_768
        let mags = SpectrumAnalyzer.averageMagnitudesDb(Array(mono[a..<b]), sampleRate: sampleRate, fftSize: size)
        let binHz = sampleRate / Double(size)
        var peaks: [SpectralPeak] = []
        for k in 2..<(mags.count - 1) {
            let f = Double(k) * binHz
            guard f >= range[0], f <= range[1], mags[k] > mags[k - 1], mags[k] >= mags[k + 1] else { continue }
            let l = Double(mags[k - 1]), c = Double(mags[k]), r = Double(mags[k + 1])
            let denom = l - 2 * c + r
            let shift = denom < 0 ? 0.5 * (l - r) / denom : 0
            peaks.append(SpectralPeak(hz: (Double(k) + shift) * binHz, db: c))
        }
        var chosen: [SpectralPeak] = []
        for peak in peaks.sorted(by: { $0.db > $1.db }) {
            if chosen.allSatisfy({ abs($0.hz - peak.hz) / peak.hz > 0.04 }) { chosen.append(peak) }
            if chosen.count == count { break }
        }
        return chosen
    }

    private static func pickRoot(_ peaks: [SpectralPeak], mode: RecordingProfile.RootMode) -> Double? {
        guard let strongest = peaks.first else { return nil }
        switch mode {
        case .none:
            return nil
        case .strongest:
            return Stats.round(strongest.hz, 1)
        case .lowestNearStrongest:
            let candidates = peaks.filter { $0.db >= strongest.db - 12 && $0.hz >= 60 && $0.hz <= 400 }
            return Stats.round((candidates.min { $0.hz < $1.hz } ?? strongest).hz, 1)
        }
    }
}
