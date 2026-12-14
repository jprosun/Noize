import CNoizeAtomics
import Foundation
import NoizeDSP

/// Generator of a sound that plays from bundled recordings (docs/10 §3). The feeder queue decodes and joins segments
/// into one ring per bed plus one for events; `render` only resamples those rings and runs light DSP:
/// bed blend (`bedPosition`), events, high/low pass, tilt, width, room (`wet`), hall (`space`), slow level motion, the
/// algorithmic overlay, layer gain and the shared −1 dBFS soft ceiling. Every control moves linearly over at least 50 ms
/// (`bedPosition` 300 ms). If a file stops decoding, the feeder builds the sound's algorithmic engine and the render
/// thread switches to it (faded in), so the layer never goes silent.
final class RecordingGenerator: SoundGenerator, FeederClient, @unchecked Sendable {
    static let maxFrames = 4096
    static let controlRampSeconds = 0.05
    static let bedRampSeconds = 0.3
    static let fallbackFadeSeconds = 0.1
    static let maxRate = 2.0
    static let prefillChunks = 4
    static let feedChunks = 2
    static let boostedFeedChunks = 4
    static let tiltLowHz: Float = 250
    static let tiltHighHz: Float = 2500
    static let tiltDb: Float = 6
    static let filterQ: Float = 0.707_106_78
    static let filterUpdateFrames = 32
    /// The `space` hall (wave 5): long and wide for bells and chimes, the same for every sound that sets `space`.
    static let hallDecaySeconds: Float = 4.5
    static let hallDampingHz: Float = 4_500
    static let hallPreDelayMs: Float = 24

    /// Indices of the control target cells (main → render, feeder).
    private enum Cell {
        static let gainDb = 0, bedPosition = 1, lowpassHz = 2, highpassHz = 3, tilt = 4, width = 5, wet = 6
        static let motionDb = 7, rate = 8, cycleSeconds = 9, eventsPerMinute = 10, eventGainDb = 11, overlayDb = 12
        static let space = 13
        static let count = 14
    }

    /// Linear move to a target over a fixed time; restarts whenever the target changes.
    private struct Ramp {
        var value: Float
        var target: Float
        var step: Float = 0
        var remaining = 0
        let frames: Int

        init(_ value: Float, frames: Int) {
            self.value = value
            target = value
            self.frames = max(1, frames)
        }

        var isMoving: Bool { remaining > 0 }

        @inline(__always)
        mutating func retarget(_ newTarget: Float) {
            guard newTarget != target else { return }
            target = newTarget
            remaining = frames
            step = (newTarget - value) / Float(frames)
        }

        @inline(__always)
        mutating func advance(_ count: Int) {
            guard remaining > 0 else { return }
            if count >= remaining {
                value = target
                remaining = 0
            } else {
                value += step * Float(count)
                remaining -= count
            }
        }
    }

    /// Smooth random curve in 0…1 (cosine between random targets 1.5–6 s apart), stepped once per block.
    private struct Walk {
        var rng: Rng
        var from: Float = 0.5
        var to: Float = 0.5
        var position = 0
        var length = 1
        let sampleRate: Double

        mutating func advance(_ count: Int) -> Float {
            position += count
            while position >= length {
                position -= length
                from = to
                to = rng.uniform()
                length = max(1, Int((1.5 + 4.5 * Double(rng.uniform())) * sampleRate))
            }
            let t = Float(position) / Float(length)
            return from + (to - from) * (0.5 - 0.5 * cosf(Float.pi * t))
        }
    }

    private struct RenderState {
        var gainDb: Ramp
        var bedPosition: Ramp
        var lowpass: Ramp      // log2 Hz
        var highpass: Ramp     // log2 Hz
        var tilt: Ramp
        var width: Ramp
        var wet: Ramp
        var motionDb: Ramp
        var rate: Ramp
        var eventGainDb: Ramp
        var overlayDb: Ramp
        var space: Ramp
        var lowpassFilter = RecordingStereoFilter()
        var highpassFilter = RecordingStereoFilter()
        var lowShelf = RecordingStereoFilter()
        var highShelf = RecordingStereoFilter()
        var lowpassOn = false, highpassOn = false, tiltOn = false
        /// Coefficients match the current (settled) lowpass, highpass and tilt values.
        var filtersDesigned = false
        var roomOn = false
        var hallOn = false
        var motionGain: Float = 1
        var walk: Walk
        var fallbackGain: Float = 0
    }

    private final class FallbackBox {
        let generator: SoundGenerator
        init(_ generator: SoundGenerator) { self.generator = generator }
    }

    private static let lowpassOffLog2 = log2f(19_990)
    private static let highpassOffLog2 = log2f(20.5)

    let soundID: String
    let plan: RecordedSoundPlan
    let sampleRate: Double
    let beds: [RecordingBedStream]
    let events: RecordingEventStream?
    private let bedReaders: [RecordingStreamReader]
    private let eventReader: RecordingStreamReader?
    private let room: RecordingRoom
    /// Only for plans with a `space` control (its delay lines take ≈ 350 KB).
    private let hall: HallReverb?
    private let overlay: SoundGenerator?
    private let overlayOverrides: Set<String>
    private let cells: UnsafeMutablePointer<Float>
    private let state: UnsafeMutablePointer<RenderState>
    private let bedAts: UnsafeMutablePointer<Float>
    private let weights: UnsafeMutablePointer<Float>
    private let nextWeights: UnsafeMutablePointer<Float>
    private let scratchLeft: UnsafeMutablePointer<Float>
    private let scratchRight: UnsafeMutablePointer<Float>
    private let fallbackCell: UnsafeMutablePointer<Int64>
    private let fallbackFactory: ([String: Double]) -> SoundGenerator
    // Feeder queue only (written once, then published through `fallbackCell`).
    private var fallbackBox: FallbackBox?
    private let paramsLock = NSLock()
    // Guarded by `paramsLock` (main writes, feeder reads for the fallback).
    private var params: [String: Double]
    /// Main thread: the controls currently targeted.
    private(set) var controls: RecordingControlValues

    /// - Parameters:
    ///   - params: the layer's resolved catalog params.
    ///   - overlay: the sound's algorithmic engine with the `overlay` overrides applied, when the plan has one.
    ///   - fallbackFactory: builds the sound's algorithmic engine from params (feeder queue, only if a file fails).
    init(plan: RecordedSoundPlan, sampleRate: Double, seed: UInt64, params: [String: Double], overlay: SoundGenerator?,
         fallbackFactory: @escaping ([String: Double]) -> SoundGenerator, logStreams: Bool = false) {
        soundID = plan.soundID
        self.plan = plan
        self.sampleRate = sampleRate
        self.params = params
        self.overlay = plan.overlay == nil ? nil : overlay
        overlayOverrides = Set(plan.overlay?.keys.map { $0 } ?? [])
        self.fallbackFactory = fallbackFactory
        beds = plan.beds.enumerated().map { index, bed in
            RecordingBedStream(source: bed.source, seed: Rng.derive(seed, UInt64(index) + 1), logSeams: logStreams)
        }
        events = plan.events.isEmpty ? nil : RecordingEventStream(sources: plan.events, pan: plan.eventPan,
                                                                   regularity: plan.eventRegularity,
                                                                   seed: Rng.derive(seed, 0xE7), logEvents: logStreams)
        bedReaders = beds.map {
            RecordingStreamReader(ring: $0.ring, sourceRate: $0.sampleRate, engineRate: sampleRate,
                                  maxFrames: Self.maxFrames, maxRate: Self.maxRate)
        }
        eventReader = events.map {
            RecordingStreamReader(ring: $0.ring, sourceRate: $0.sampleRate, engineRate: sampleRate,
                                  maxFrames: Self.maxFrames, maxRate: Self.maxRate)
        }
        room = RecordingRoom(sampleRate: sampleRate)
        if plan.controls.contains(where: { $0.control == .space }) {
            let hall = HallReverb(sampleRate: sampleRate, seed: Rng.derive(seed, 0x5ACE))
            hall.set(decayS: Self.hallDecaySeconds, dampingHz: Self.hallDampingHz, preDelayMs: Self.hallPreDelayMs, mix: 1)
            self.hall = hall
        } else {
            hall = nil
        }
        let values = RecordingControlValues.evaluate(plan.controls, params: params, hasOverlay: self.overlay != nil)
        controls = values
        cells = .allocate(capacity: Cell.count)
        cells.initialize(repeating: 0, count: Cell.count)
        let bedCount = max(1, plan.beds.count)
        bedAts = .allocate(capacity: bedCount)
        bedAts.initialize(repeating: 0, count: bedCount)
        for (index, bed) in plan.beds.enumerated() { bedAts[index] = Float(bed.at) }
        weights = .allocate(capacity: bedCount)
        weights.initialize(repeating: 0, count: bedCount)
        nextWeights = .allocate(capacity: bedCount)
        nextWeights.initialize(repeating: 0, count: bedCount)
        scratchLeft = .allocate(capacity: Self.maxFrames)
        scratchLeft.initialize(repeating: 0, count: Self.maxFrames)
        scratchRight = .allocate(capacity: Self.maxFrames)
        scratchRight.initialize(repeating: 0, count: Self.maxFrames)
        fallbackCell = .allocate(capacity: 1)
        fallbackCell.initialize(to: 0)
        let control = Int(Self.controlRampSeconds * sampleRate)
        state = .allocate(capacity: 1)
        state.initialize(to: RenderState(
            gainDb: Ramp(Float(values.gainDb), frames: control),
            bedPosition: Ramp(Float(values.bedPosition), frames: Int(Self.bedRampSeconds * sampleRate)),
            lowpass: Ramp(log2f(Float(values.lowpassHz)), frames: control),
            highpass: Ramp(log2f(Float(values.highpassHz)), frames: control),
            tilt: Ramp(Float(values.tilt), frames: control),
            width: Ramp(Float(values.width), frames: control),
            wet: Ramp(Float(values.wet), frames: control),
            motionDb: Ramp(Float(values.motionDb), frames: control),
            rate: Ramp(Float(values.rate), frames: control),
            eventGainDb: Ramp(Float(values.eventGainDb), frames: control),
            overlayDb: Ramp(Float(values.overlayDb), frames: control),
            space: Ramp(Float(values.space), frames: control),
            walk: Walk(rng: Rng(seed: Rng.derive(seed, 0x30)), sampleRate: sampleRate)))
        writeCells(values)
        computeWeights(position: Float(values.bedPosition), into: weights)
    }

    deinit {
        cells.deallocate()
        state.deinitialize(count: 1)
        state.deallocate()
        bedAts.deallocate()
        weights.deallocate()
        nextWeights.deallocate()
        scratchLeft.deallocate()
        scratchRight.deallocate()
        fallbackCell.deallocate()
    }

    // MARK: - Main thread

    func setParameter(_ key: String, value: Float) {
        guard value.isFinite else { return }
        paramsLock.lock()
        params[key] = Double(value)
        let snapshot = params
        paramsLock.unlock()
        controls = RecordingControlValues.evaluate(plan.controls, params: snapshot, hasOverlay: overlay != nil)
        writeCells(controls)
        if let overlay, !overlayOverrides.contains(key) {
            overlay.setParameter(key, value: value)
        }
        fallback?.generator.setParameter(key, value: value)
    }

    func reset() {}

    private func writeCells(_ values: RecordingControlValues) {
        cells[Cell.gainDb] = Float(values.gainDb)
        cells[Cell.bedPosition] = Float(values.bedPosition)
        cells[Cell.lowpassHz] = Float(values.lowpassHz)
        cells[Cell.highpassHz] = Float(values.highpassHz)
        cells[Cell.tilt] = Float(values.tilt)
        cells[Cell.width] = Float(values.width)
        cells[Cell.wet] = Float(values.wet)
        cells[Cell.motionDb] = Float(values.motionDb)
        cells[Cell.rate] = Float(values.rate)
        cells[Cell.cycleSeconds] = Float(values.cycleSeconds)
        cells[Cell.eventsPerMinute] = Float(values.eventsPerMinute)
        cells[Cell.eventGainDb] = Float(values.eventGainDb)
        cells[Cell.overlayDb] = Float(values.overlayDb)
        cells[Cell.space] = Float(values.space)
    }

    // MARK: - Feeder queue

    func prefill() {
        for _ in 0..<Self.prefillChunks { produce(maxChunks: 1) }
        checkFailure()
    }

    func feed(boosted: Bool) {
        produce(maxChunks: boosted ? Self.boostedFeedChunks : Self.feedChunks)
        checkFailure()
    }

    var underrunCount: Int {
        bedReaders.reduce(0) { $0 + $1.underrunCount } + (eventReader?.underrunCount ?? 0)
    }

    private func produce(maxChunks: Int) {
        guard fallback == nil else { return }
        let cycleSeconds = Double(cells[Cell.cycleSeconds])
        for bed in beds {
            var chunks = 0
            while chunks < maxChunks && bed.produceChunk(preferredCycleSeconds: cycleSeconds) { chunks += 1 }
        }
        if let events {
            let perMinute = Double(cells[Cell.eventsPerMinute])
            let rate = Double(cells[Cell.rate])
            var chunks = 0
            while chunks < maxChunks && events.produceChunk(eventsPerMinute: perMinute, rate: rate) { chunks += 1 }
        }
    }

    /// Builds and publishes the algorithmic engine once any stream has failed.
    private func checkFailure() {
        guard fallbackBox == nil, beds.contains(where: \.failed) || events?.failed == true else { return }
        paramsLock.lock()
        let snapshot = params
        paramsLock.unlock()
        let box = FallbackBox(fallbackFactory(snapshot))
        fallbackBox = box
        noize_store_release(fallbackCell, Int64(Int(bitPattern: Unmanaged.passUnretained(box).toOpaque())))
        EngineLog.recordings.error("Sound \(self.soundID, privacy: .public) switched to its algorithmic engine")
    }

    private var fallback: FallbackBox? {
        let bits = noize_load_acquire(fallbackCell)
        guard bits != 0, let pointer = UnsafeRawPointer(bitPattern: Int(bits)) else { return nil }
        return Unmanaged<FallbackBox>.fromOpaque(pointer).takeUnretainedValue()
    }

    // MARK: - Render thread

    func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        var offset = 0
        while offset < frameCount {
            let count = min(Self.maxFrames, frameCount - offset)
            renderChunk(left + offset, right + offset, count)
            offset += count
        }
    }

    private func renderChunk(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        if let fallback {
            renderFallback(fallback.generator, left, right, n)
            return
        }
        var st = state.pointee
        st.gainDb.retarget(cells[Cell.gainDb])
        st.bedPosition.retarget(cells[Cell.bedPosition])
        st.lowpass.retarget(log2f(max(20, cells[Cell.lowpassHz])))
        st.highpass.retarget(log2f(max(20, cells[Cell.highpassHz])))
        st.tilt.retarget(cells[Cell.tilt])
        st.width.retarget(cells[Cell.width])
        st.wet.retarget(cells[Cell.wet])
        st.motionDb.retarget(cells[Cell.motionDb])
        st.rate.retarget(cells[Cell.rate])
        st.eventGainDb.retarget(cells[Cell.eventGainDb])
        st.overlayDb.retarget(cells[Cell.overlayDb])
        st.space.retarget(cells[Cell.space])

        left.update(repeating: 0, count: n)
        right.update(repeating: 0, count: n)

        // Beds and events.
        let rate0 = Double(st.rate.value)
        st.rate.advance(n)
        let rate1 = Double(st.rate.value)
        st.bedPosition.advance(n)
        computeWeights(position: st.bedPosition.value, into: nextWeights)
        for index in 0..<bedReaders.count {
            let w0 = weights[index], w1 = nextWeights[index]
            if w0 > 0 || w1 > 0 {
                bedReaders[index].render(addingTo: left, right, frames: n, rate0: rate0, rate1: rate1, gain0: w0, gain1: w1)
            }
            weights[index] = w1
        }
        if let eventReader {
            let g0 = Self.gain(st.eventGainDb.value)
            st.eventGainDb.advance(n)
            eventReader.render(addingTo: left, right, frames: n, rate0: rate0, rate1: rate1, gain0: g0,
                               gain1: Self.gain(st.eventGainDb.value))
        }

        applyFilters(&st, left, right, n)
        applyWidth(&st, left, right, n)
        applyRoom(&st, left, right, n)
        applyHall(&st, left, right, n)

        // Slow level motion: motionDb × (0.5 − walk), so the level swings ±motionDb/2 around the set level.
        let motion = st.walk.advance(n)
        st.motionDb.advance(n)
        let motionTarget = st.motionDb.value > 0 ? Self.gain(st.motionDb.value * (0.5 - motion)) : 1
        let motionStart = st.motionGain
        st.motionGain = motionTarget

        // Overlay (the sound's algorithmic engine), outside the recording DSP.
        let overlay0 = st.overlayDb.value
        st.overlayDb.advance(n)
        let overlay1 = st.overlayDb.value
        let off = Float(RecordingControlValues.overlayOffDb)
        let overlayOn = overlay != nil && (overlay0 > off || overlay1 > off)
        if overlayOn, let overlay {
            overlay.render(left: scratchLeft, right: scratchRight, frameCount: n)
        }
        let overlayStart: Float = overlay0 > off ? Self.gain(overlay0) : 0
        let overlayStep = ((overlay1 > off ? Self.gain(overlay1) : 0) - overlayStart) / Float(n)

        // Layer gain and the −1 dBFS ceiling.
        let gain0 = Self.gain(st.gainDb.value)
        st.gainDb.advance(n)
        let gainStep = (Self.gain(st.gainDb.value) - gain0) / Float(n)
        let motionStep = (motionTarget - motionStart) / Float(n)
        var gain = gain0, motionGain = motionStart, overlayGain = overlayStart
        for frame in 0..<n {
            var l = left[frame] * motionGain
            var r = right[frame] * motionGain
            if overlayOn {
                l += scratchLeft[frame] * overlayGain
                r += scratchRight[frame] * overlayGain
                overlayGain += overlayStep
            }
            left[frame] = Self.ceiling(l * gain)
            right[frame] = Self.ceiling(r * gain)
            gain += gainStep
            motionGain += motionStep
        }
        state.pointee = st
    }

    private func applyFilters(_ st: inout RenderState, _ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        let lowpassOn = st.lowpass.isMoving || st.lowpass.value < Self.lowpassOffLog2
        let highpassOn = st.highpass.isMoving || st.highpass.value > Self.highpassOffLog2
        let tiltOn = st.tilt.isMoving || abs(st.tilt.value) > 0.001
        let moving = st.lowpass.isMoving || st.highpass.isMoving || st.tilt.isMoving
        if lowpassOn && !st.lowpassOn { st.lowpassFilter.reset() }
        if highpassOn && !st.highpassOn { st.highpassFilter.reset() }
        if tiltOn && !st.tiltOn {
            st.lowShelf.reset()
            st.highShelf.reset()
        }
        if (lowpassOn && !st.lowpassOn) || (highpassOn && !st.highpassOn) || (tiltOn && !st.tiltOn) {
            designFilters(&st)
            st.filtersDesigned = true
        }
        st.lowpassOn = lowpassOn
        st.highpassOn = highpassOn
        st.tiltOn = tiltOn
        guard lowpassOn || highpassOn || tiltOn else { return }
        var offset = 0
        while offset < n {
            let count = moving ? min(Self.filterUpdateFrames, n - offset) : n - offset
            if moving {
                st.lowpass.advance(count)
                st.highpass.advance(count)
                st.tilt.advance(count)
                designFilters(&st)
                st.filtersDesigned = true
            } else if !st.filtersDesigned {
                designFilters(&st)
                st.filtersDesigned = true
            }
            if highpassOn { st.highpassFilter.process(left + offset, right + offset, count) }
            if lowpassOn { st.lowpassFilter.process(left + offset, right + offset, count) }
            if tiltOn {
                st.lowShelf.process(left + offset, right + offset, count)
                st.highShelf.process(left + offset, right + offset, count)
            }
            offset += count
        }
    }

    private func designFilters(_ st: inout RenderState) {
        let fs = sampleRate
        let lowpassHz = exp2f(st.lowpass.value)
        st.lowpassFilter.setLowpass(lowpassHz, q: Self.filterQ, sampleRate: fs)
        let highpassHz = exp2f(st.highpass.value)
        st.highpassFilter.setHighpass(highpassHz, q: Self.filterQ, sampleRate: fs)
        let tiltDb = Self.tiltDb * st.tilt.value
        st.lowShelf.setLowShelf(Self.tiltLowHz, gainDb: -tiltDb, sampleRate: fs)
        st.highShelf.setHighShelf(Self.tiltHighHz, gainDb: tiltDb, sampleRate: fs)
    }

    private func applyWidth(_ st: inout RenderState, _ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        let width0 = st.width.value
        st.width.advance(n)
        let width1 = st.width.value
        guard width0 != 1 || width1 != 1 else { return }
        var width = width0
        let step = (width1 - width0) / Float(n)
        for frame in 0..<n {
            let mid = 0.5 * (left[frame] + right[frame])
            let side = 0.5 * (left[frame] - right[frame]) * width
            left[frame] = mid + side
            right[frame] = mid - side
            width += step
        }
    }

    private func applyRoom(_ st: inout RenderState, _ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        let wet0 = st.wet.value
        st.wet.advance(n)
        let wet1 = st.wet.value
        guard wet0 > 0 || wet1 > 0 else {
            if st.roomOn {
                room.reset()
                st.roomOn = false
            }
            return
        }
        st.roomOn = true
        // Equal-power dry/wet: the room output is uncorrelated with the dry signal, so the level holds.
        let dry = cosf(Float.pi / 2 * wet0), wet = sinf(Float.pi / 2 * wet0)
        room.mix(left, right, count: n, dry: dry, dryStep: (cosf(Float.pi / 2 * wet1) - dry) / Float(n),
                 wet: wet, wetStep: (sinf(Float.pi / 2 * wet1) - wet) / Float(n))
    }

    private func applyHall(_ st: inout RenderState, _ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        guard let hall else { return }
        let space0 = st.space.value
        st.space.advance(n)
        let space1 = st.space.value
        guard space0 > 0 || space1 > 0 else {
            if st.hallOn {
                hall.reset()
                st.hallOn = false
            }
            return
        }
        st.hallOn = true
        // Equal-power dry/wet like the room: the hall is normalised to the input level, so the level holds.
        let dry = cosf(Float.pi / 2 * space0), wet = sinf(Float.pi / 2 * space0)
        hall.process(left: left, right: right, frameCount: n,
                     dry: dry, dryStep: (cosf(Float.pi / 2 * space1) - dry) / Float(n),
                     wet: wet, wetStep: (sinf(Float.pi / 2 * space1) - wet) / Float(n))
    }

    private func renderFallback(_ generator: SoundGenerator, _ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        generator.render(left: left, right: right, frameCount: n)
        var gain = state.pointee.fallbackGain
        guard gain < 1 else { return }
        let step = Float(1 / (Self.fallbackFadeSeconds * sampleRate))
        for frame in 0..<n {
            left[frame] *= gain
            right[frame] *= gain
            gain = min(1, gain + step)
        }
        state.pointee.fallbackGain = gain
    }

    /// Equal-power blend between the two beds around `position` (nothing outside the first and last bed).
    private func computeWeights(position: Float, into output: UnsafeMutablePointer<Float>) {
        let count = bedReaders.count
        guard count > 0 else { return }
        for index in 0..<count { output[index] = 0 }
        if count == 1 || position <= bedAts[0] {
            output[0] = 1
            return
        }
        if position >= bedAts[count - 1] {
            output[count - 1] = 1
            return
        }
        var index = 0
        while index < count - 2 && position > bedAts[index + 1] { index += 1 }
        let span = bedAts[index + 1] - bedAts[index]
        let t = span > 0 ? (position - bedAts[index]) / span : 1
        output[index] = cosf(Float.pi / 2 * t)
        output[index + 1] = sinf(Float.pi / 2 * t)
    }

    @inline(__always)
    private static func gain(_ db: Float) -> Float {
        powf(10, db / 20)
    }

    /// `SoftClip.ceiling` (−1 dBFS) copied into this module so the per-sample call inlines; the curve must stay the
    /// same (a test compares them).
    @inline(__always)
    static func ceiling(_ x: Float) -> Float {
        let a = abs(x)
        if a <= 0.7 { return x }
        let t = (a - 0.7) / 0.19
        var knee: Float = 1
        if t < 3 {
            let t2 = t * t
            knee = min(t * (27 + t2) / (27 + 9 * t2), 1)
        }
        let y = 0.7 + 0.19 * knee
        return x < 0 ? -y : y
    }

    // MARK: - Tests

    /// True once the layer runs its algorithmic engine.
    var isUsingFallback: Bool { fallback != nil }
    /// The smoothed bed position (render state; tests read it between renders).
    var currentBedPosition: Float { state.pointee.bedPosition.value }
    /// Events started so far.
    var startedEvents: Int { events?.startedEvents ?? 0 }
}
