import AVFoundation
import Foundation
import NoizeDSP

/// Feeder-side producer of a sound's events (docs/10 §3 "oneshot"): schedules events from `eventsPerMinute` and
/// `regularity`, picks a recording (the whole file, or one slice between adjacent `cuts`), and mixes up to six
/// voices with a random pan and a ±3 dB level offset into a ring of source-rate stereo frames. Times are on the
/// stream timeline, which the render thread plays at `rate`, so intervals are scaled by `rate` to stay in wall time.
/// Feeder queue only, except `ring`.
final class RecordingEventStream {
    static let ringSeconds = 4.0
    static let chunkSeconds = 0.25
    static let maxVoices = 6
    static let maxFailures = 6

    private struct Source {
        let recID: String
        let url: URL
        let gain: Float
        /// Source frames [start, end) of each event this recording offers.
        let slices: [(start: Int, end: Int)]
    }

    private final class Voice {
        var active = false
        var source = 0
        var file: AVAudioFile?
        var buffer: AVAudioPCMBuffer?
        var position = 0
        var end = 0
        var played = 0
        var total = 0
        var fadeIn = 1
        var fadeOut = 1
        var gainLeft: Float = 1
        var gainRight: Float = 1
        var startOffset = 0
    }

    let ring: FloatRingBuffer
    let sampleRate: Double
    let chunkFrames: Int
    private let sources: [Source]
    private let panLow: Float
    private let panHigh: Float
    private let regularity: Double
    private var rng: Rng
    private let voices: [Voice]
    private var pool: [Int: [AVAudioFile]] = [:]
    private var framesToNext = Int.max
    private var rateAtDraw = 0.0
    private var lastSource = -1
    private var lastSlice = -1
    private var failures = 0
    private let outLeft: UnsafeMutablePointer<Float>
    private let outRight: UnsafeMutablePointer<Float>
    private(set) var failed = false
    /// Events started so far (tests, statistics).
    private(set) var startedEvents = 0
    /// Events skipped because every voice was busy.
    private(set) var skippedEvents = 0
    /// Tests: stream frame of every event start. Nil unless enabled at init.
    private(set) var eventLog: [Int]?
    private var producedFrames = 0

    init(sources: [RecordedSoundPlan.Source], pan: (low: Double, high: Double), regularity: Double, seed: UInt64,
         logEvents: Bool = false) {
        let rate = sources.first?.file.sampleRate ?? 44_100
        sampleRate = rate
        self.sources = sources.map { source in
            let frames = source.file.frames
            func frame(_ seconds: Double) -> Int { min(frames, max(0, Int((seconds * rate).rounded()))) }
            var start = 0, end = frames
            if let trim = source.spec.trim, trim.count == 2, trim[0].isFinite, trim[1].isFinite, trim[1] > trim[0] {
                start = frame(trim[0])
                end = frame(trim[1])
            }
            if end <= start { start = 0; end = frames }
            var slices: [(start: Int, end: Int)] = []
            let points = (source.spec.cuts ?? []).filter(\.isFinite).map(frame).filter { $0 >= start && $0 <= end }.sorted()
            if points.count >= 2 {
                for index in 0..<(points.count - 1) where points[index + 1] - points[index] > Int(0.05 * rate) {
                    slices.append((points[index], points[index + 1]))
                }
            }
            if slices.isEmpty { slices = [(start, end)] }
            let gainDb = source.spec.gainDb.isFinite ? source.spec.gainDb : 0
            return Source(recID: source.recID, url: source.file.url, gain: powf(10, Float(gainDb) / 20), slices: slices)
        }
        panLow = Float(pan.low)
        panHigh = Float(pan.high)
        self.regularity = regularity
        rng = Rng(seed: seed)
        voices = (0..<Self.maxVoices).map { _ in Voice() }
        ring = FloatRingBuffer(capacity: Int(Self.ringSeconds * rate))
        chunkFrames = Int(Self.chunkSeconds * rate)
        outLeft = .allocate(capacity: chunkFrames)
        outLeft.initialize(repeating: 0, count: chunkFrames)
        outRight = .allocate(capacity: chunkFrames)
        outRight.initialize(repeating: 0, count: chunkFrames)
        if logEvents { eventLog = [] }
    }

    deinit {
        outLeft.deallocate()
        outRight.deallocate()
    }

    /// Produces one chunk into the ring. `eventsPerMinute` is in wall time; `rate` is the layer's playback rate.
    @discardableResult
    func produceChunk(eventsPerMinute: Double, rate: Double) -> Bool {
        guard !failed, ring.availableToWrite >= chunkFrames else { return false }
        outLeft.update(repeating: 0, count: chunkFrames)
        outRight.update(repeating: 0, count: chunkFrames)
        reschedule(eventsPerMinute: eventsPerMinute, rate: rate)
        var offset = 0
        while framesToNext < chunkFrames - offset {
            offset += framesToNext
            startEvent(at: offset)
            framesToNext = interval(eventsPerMinute: eventsPerMinute, rate: rate, first: false)
        }
        if framesToNext != Int.max { framesToNext -= chunkFrames - offset }
        for voice in voices where voice.active {
            render(voice)
        }
        ring.write(left: outLeft, right: outRight, count: chunkFrames)
        producedFrames += chunkFrames
        return true
    }

    // MARK: - Scheduling

    /// Keeps the next event consistent with the current rate of events: rescales the wait proportionally when it
    /// changes, draws a first event when events are switched on, and drops it when they are switched off.
    private func reschedule(eventsPerMinute: Double, rate: Double) {
        let wanted = eventsPerMinute > 0 ? eventsPerMinute / max(rate, 0.01) : 0   // events per stream minute
        if wanted <= 0 {
            framesToNext = Int.max
            rateAtDraw = 0
            return
        }
        if rateAtDraw <= 0 || framesToNext == Int.max {
            framesToNext = interval(eventsPerMinute: eventsPerMinute, rate: rate, first: true)
        } else if abs(wanted - rateAtDraw) > 1e-9 {
            framesToNext = max(0, Int((Double(framesToNext) * rateAtDraw / wanted).rounded()))
        }
        rateAtDraw = wanted
    }

    /// Frames until the next event: mean 60 / eventsPerMinute wall seconds, from exponential (regularity 0) to even
    /// spacing (1). The first event after events start comes within the first 4 s or the mean, whichever is shorter.
    private func interval(eventsPerMinute: Double, rate: Double, first: Bool) -> Int {
        guard eventsPerMinute > 0 else { return Int.max }
        let mean = 60 / eventsPerMinute
        let seconds: Double
        if first {
            seconds = (0.3 + 0.7 * Double(rng.uniform())) * min(mean, 4)
        } else {
            let exponential = -log(max(1e-9, 1 - Double(rng.uniform())))
            seconds = max(0.05, mean * (regularity + (1 - regularity) * exponential))
        }
        rateAtDraw = eventsPerMinute / max(rate, 0.01)
        return max(1, Int(seconds * sampleRate * max(rate, 0.01)))
    }

    // MARK: - Voices

    private func startEvent(at offset: Int) {
        guard !sources.isEmpty else { return }
        guard let voice = voices.first(where: { !$0.active }) else {
            skippedEvents += 1
            return
        }
        var sourceIndex = Int(rng.uniform() * Float(sources.count)) % sources.count
        if sources.count > 1 && sourceIndex == lastSource {
            sourceIndex = (sourceIndex + 1 + Int(rng.uniform() * Float(sources.count - 1)) % (sources.count - 1)) % sources.count
        }
        let source = sources[sourceIndex]
        var sliceIndex = Int(rng.uniform() * Float(source.slices.count)) % source.slices.count
        if source.slices.count > 1 && sourceIndex == lastSource && sliceIndex == lastSlice {
            sliceIndex = (sliceIndex + 1) % source.slices.count
        }
        lastSource = sourceIndex
        lastSlice = sliceIndex
        let pan = panLow + (panHigh - panLow) * rng.uniform()
        let offsetDb = rng.range(-3, 3)
        guard let file = takeFile(sourceIndex) else { return }
        let slice = source.slices[sliceIndex]
        if voice.buffer == nil || voice.buffer?.format != file.processingFormat {
            voice.buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(chunkFrames))
        }
        let theta = (pan + 1) * Float.pi / 4
        let level = source.gain * powf(10, offsetDb / 20)
        voice.active = true
        voice.source = sourceIndex
        voice.file = file
        voice.position = slice.start
        voice.end = min(slice.end, Int(file.length))
        voice.total = max(1, voice.end - slice.start)
        voice.played = 0
        voice.fadeIn = max(1, min(Int(0.005 * sampleRate), voice.total / 4))
        voice.fadeOut = max(1, min(Int(0.03 * sampleRate), voice.total / 4))
        voice.gainLeft = level * min(1, cosf(theta) * 1.414_213_6)
        voice.gainRight = level * min(1, sinf(theta) * 1.414_213_6)
        voice.startOffset = offset
        startedEvents += 1
        eventLog?.append(producedFrames + offset)
    }

    private func render(_ voice: Voice) {
        guard let file = voice.file, let buffer = voice.buffer, let data = buffer.floatChannelData else {
            finish(voice)
            return
        }
        let begin = voice.startOffset
        voice.startOffset = 0
        let count = min(voice.end - voice.position, chunkFrames - begin)
        guard count > 0 else {
            finish(voice)
            return
        }
        var got = 0
        do {
            if file.framePosition != AVAudioFramePosition(voice.position) {
                file.framePosition = AVAudioFramePosition(voice.position)
            }
            try file.read(into: buffer, frameCount: AVAudioFrameCount(count))
            got = Int(buffer.frameLength)
        } catch {
            got = 0
        }
        if got == 0 {
            failures += 1
            if failures > Self.maxFailures {
                failed = true
                EngineLog.recordings.error("Events stopped after repeated read errors")
            }
            finish(voice)
            return
        }
        let right = buffer.format.channelCount > 1 ? data[1] : data[0]
        for index in 0..<got {
            let n = voice.played + index
            var envelope: Float = 1
            if n < voice.fadeIn { envelope = Float(n + 1) / Float(voice.fadeIn) }
            let remaining = voice.total - n
            if remaining < voice.fadeOut { envelope = min(envelope, Float(remaining) / Float(voice.fadeOut)) }
            outLeft[begin + index] += data[0][index] * voice.gainLeft * envelope
            outRight[begin + index] += right[index] * voice.gainRight * envelope
        }
        voice.position += got
        voice.played += got
        if voice.position >= voice.end || got < count { finish(voice) }
    }

    private func finish(_ voice: Voice) {
        if let file = voice.file { pool[voice.source, default: []].append(file) }
        voice.file = nil
        voice.active = false
    }

    private func takeFile(_ index: Int) -> AVAudioFile? {
        if var free = pool[index], let file = free.popLast() {
            pool[index] = free
            return file
        }
        do {
            return try AVAudioFile(forReading: sources[index].url)
        } catch {
            failures += 1
            EngineLog.recordings.error("Event recording \(self.sources[index].recID, privacy: .public) cannot be opened")
            if failures > Self.maxFailures { failed = true }
            return nil
        }
    }
}
