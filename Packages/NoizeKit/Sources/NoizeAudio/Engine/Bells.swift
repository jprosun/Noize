import AVFoundation
import NoizeCore
import NoizeDSP

/// Voice played by BellNode. The app uses NoizeDSP's `BellVoice`; tests inject a voice that emits impulses.
protocol BellVoicing: AnyObject {
    /// Render thread. kind: 0 singing_bowl, 1 temple_bell, 2 gong, 3 chime.
    func strike(kind: Int32, velocity: Float)
    /// Render thread. cue: 0 breatheIn, 1 breatheOut, 2 hold, 3 tick.
    func cue(_ cue: Int32)
    /// Render thread. ADDS into the buffers.
    func render(addingTo left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int)
    var isSilent: Bool { get }
}

extension BellVoice: BellVoicing {}

/// `AudioEvent.type` values for BellNode (docs/04 "EventQueue").
extension AudioEvent {
    static let bell: Int32 = 1
    static let cue: Int32 = 2
    static let cancelAll: Int32 = 3
}

/// Pending bell strikes ordered by wall-clock due time (control queue only, docs/03 mục 11).
struct BellScheduler {
    struct Item: Equatable {
        let due: Date
        let code: Int32
        let velocity: Float
    }

    private(set) var items: [Item] = []

    var hasPending: Bool { !items.isEmpty }
    var next: Item? { items.first }

    static func code(for kind: BellKind) -> Int32 {
        switch kind {
        case .singingBowl: return BellVoice.Kind.singingBowl
        case .templeBell: return BellVoice.Kind.templeBell
        case .gong: return BellVoice.Kind.gong
        case .chime: return BellVoice.Kind.chime
        }
    }

    /// Seconds between consecutive strikes of one `scheduleBell` call.
    static func interval(for kind: BellKind) -> Double {
        switch kind {
        case .singingBowl: return 6
        case .templeBell: return 8
        case .gong: return 9
        case .chime: return 2.5
        }
    }

    /// 1.0, 0.9, 0.8, … never below 0.5.
    static func velocity(strike index: Int) -> Float {
        max(0.5, 1 - 0.1 * Float(index))
    }

    static func code(for cue: CueSound) -> Int32 {
        switch cue {
        case .breatheIn: return BellVoice.Cue.breatheIn
        case .breatheOut: return BellVoice.Cue.breatheOut
        case .hold: return BellVoice.Cue.hold
        case .tick: return BellVoice.Cue.tick
        }
    }

    mutating func add(code: Int32, strikes: Int, firstDue: Date, interval: Double) {
        guard strikes > 0 else { return }
        for index in 0..<strikes {
            items.append(Item(due: firstDue.addingTimeInterval(Double(index) * interval), code: code,
                              velocity: Self.velocity(strike: index)))
        }
        items.sort { $0.due < $1.due }
    }

    mutating func add(_ item: Item) {
        items.append(item)
        items.sort { $0.due < $1.due }
    }

    mutating func removeFirst() {
        if !items.isEmpty { items.removeFirst() }
    }

    mutating func removeAll() {
        items.removeAll()
    }
}

/// Render block of BellNode (docs/03 mục 11): drains the event queue, strikes on the block that contains the
/// due sample, renders the voice and applies `bellGain`. BellNode goes straight to the main mixer, bypassing EQ.
final class BellNodeRenderer: @unchecked Sendable {
    static let pendingCapacity = 16
    static let maxChunk = 4096

    private let voice: BellVoicing
    private let queue: EventQueue
    private let shared: SharedEngineState
    private let perf: PerfStats
    private let pending: UnsafeMutablePointer<AudioEvent>
    private var pendingCount = 0
    // [0] target gain (control queue writes), [1] current gain (render)
    private let gain: UnsafeMutablePointer<Float>
    private let scratch: UnsafeMutablePointer<Float>

    init(voice: BellVoicing, queue: EventQueue, shared: SharedEngineState, perf: PerfStats, initialGain: Float) {
        self.voice = voice
        self.queue = queue
        self.shared = shared
        self.perf = perf
        pending = UnsafeMutablePointer<AudioEvent>.allocate(capacity: Self.pendingCapacity)
        pending.initialize(repeating: AudioEvent(sampleTime: 0, type: 0, a: 0, b: 0), count: Self.pendingCapacity)
        gain = UnsafeMutablePointer<Float>.allocate(capacity: 2)
        gain.initialize(repeating: initialGain, count: 2)
        scratch = UnsafeMutablePointer<Float>.allocate(capacity: Self.maxChunk)
        scratch.initialize(repeating: 0, count: Self.maxChunk)
    }

    deinit {
        pending.deinitialize(count: Self.pendingCapacity)
        pending.deallocate()
        gain.deallocate()
        scratch.deallocate()
    }

    /// Control queue: `min(maxVolume, max(0.15, 1.2 × masterVolume² × maxVolume))`.
    func setTargetGain(_ value: Float) {
        gain[0] = value
    }

    func makeNode(format: AVAudioFormat) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { [unowned(unsafe) self] isSilence, timestamp, frameCount, bufferList in
            self.render(isSilence: isSilence, timestamp: timestamp, frameCount: frameCount, bufferList: bufferList)
        }
    }

    private func render(isSilence: UnsafeMutablePointer<ObjCBool>, timestamp: UnsafePointer<AudioTimeStamp>,
                        frameCount: AVAudioFrameCount, bufferList: UnsafeMutablePointer<AudioBufferList>) -> OSStatus {
        let started = perf.begin()
        let frames = Int(frameCount)
        let stamp = timestamp.pointee
        let raw = stamp.mFlags.contains(.sampleTimeValid) ? stamp.mSampleTime : Double.nan
        let clock = shared.beginBlock(rawSampleTime: raw, frameCount: frames)
        let blockEnd = clock + Double(frames)
        // Keep the shared fade evaluated every block even when no layer is rendering, so
        // `currentFadeLevel` and the reached-zero flag stay current (docs/03 mục 8).
        _ = shared.gain(atSample: blockEnd)

        // Nothing sounding yet: a gain change needs no ramp, so new strikes start at the current gain.
        let silentBeforeStrikes = voice.isSilent
        while let event = queue.pop() {
            if event.type == AudioEvent.cancelAll {
                pendingCount = 0
            } else if pendingCount < Self.pendingCapacity {
                pending[pendingCount] = event
                pendingCount += 1
            }
        }
        var index = 0
        while index < pendingCount {
            let event = pending[index]
            if event.sampleTime < blockEnd {
                if event.type == AudioEvent.bell {
                    voice.strike(kind: event.a, velocity: event.b)
                } else if event.type == AudioEvent.cue {
                    voice.cue(event.a)
                }
                pendingCount -= 1
                pending[index] = pending[pendingCount]
            } else {
                index += 1
            }
        }

        let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
        guard buffers.count > 0, let leftRaw = buffers[0].mData else { return noErr }
        let left = leftRaw.assumingMemoryBound(to: Float.self)
        let rightBuffer: UnsafeMutablePointer<Float>? = buffers.count > 1 ? buffers[1].mData?.assumingMemoryBound(to: Float.self) : nil
        left.update(repeating: 0, count: frames)
        if let right = rightBuffer { right.update(repeating: 0, count: frames) }

        let silentBeforeRender = voice.isSilent && pendingCount == 0
        let target = gain[0]
        let start = silentBeforeStrikes ? target : gain[1]
        let step = frames > 0 ? (target - start) / Float(frames) : 0
        var offset = 0
        while offset < frames {
            let count = min(Self.maxChunk, frames - offset)
            let chunkLeft = left + offset
            let chunkRight: UnsafeMutablePointer<Float>
            if let right = rightBuffer {
                chunkRight = right + offset
            } else {
                scratch.update(repeating: 0, count: count)
                chunkRight = scratch
            }
            voice.render(addingTo: chunkLeft, right: chunkRight, frameCount: count)
            var value = start + step * Float(offset)
            for frame in 0..<count {
                chunkLeft[frame] *= value
                chunkRight[frame] *= value
                value += step
            }
            offset += count
        }
        gain[1] = target
        if silentBeforeRender {
            isSilence.pointee = true
        }
        perf.end(started, clock: clock, frames: frames)
        return noErr
    }
}
