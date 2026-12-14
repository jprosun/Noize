import AVFoundation
import NoizeCore
import NoizeDSP

/// Records the continuous clock of every render block of one layer. Offline tests only.
struct ClockTrace {
    let values: UnsafeMutablePointer<Double>
    let count: UnsafeMutablePointer<Int>
    let capacity: Int

    static func make(capacity: Int) -> ClockTrace {
        let values = UnsafeMutablePointer<Double>.allocate(capacity: capacity)
        values.initialize(repeating: 0, count: capacity)
        let count = UnsafeMutablePointer<Int>.allocate(capacity: 1)
        count.initialize(to: 0)
        return ClockTrace(values: values, count: count, capacity: capacity)
    }

    @inline(__always)
    func record(_ value: Double) {
        let index = count.pointee
        if index < capacity {
            values[index] = value
            count.pointee = index + 1
        }
    }

    func snapshot() -> [Double] {
        Array(UnsafeBufferPointer(start: values, count: count.pointee))
    }

    func deallocate() {
        values.deallocate()
        count.deallocate()
    }
}

/// One live layer (docs/03 mục 6): generator, `LayerChain` and the `AVAudioSourceNode` that renders it.
/// Created on the main actor; the control queue attaches and detaches the node.
/// The runtime keeps `chain` and `node` alive for the whole life of the node, so the render block can
/// capture them `unowned(unsafe)`. It is released on the main actor only after the node is detached.
final class LayerRuntime: @unchecked Sendable {
    enum Phase {
        case active
        case retiring
    }

    static let maxFrames = 4096

    let layerID: UUID
    let soundID: String
    let slot: Int
    let seed: UInt64
    let graphGeneration: Int
    let generator: SoundGenerator
    let chain: LayerChain
    let node: AVAudioSourceNode
    let importedGenerator: FileLoopGenerator?
    /// Imported and recorded generators: fed by `ImportedFeeder`, attached after the prefill.
    let feederClient: FeederClient?
    let trace: ClockTrace?
    private let scratch: UnsafeMutablePointer<Float>

    // Control queue only: retired before its (feeder-delayed) attach arrived.
    var retireRequested = false

    // Main actor only.
    var phase: Phase = .active
    var layerState: LayerState
    var resolvedParams: [String: Double]
    let tunableKeys: Set<String>

    init(layer: LayerState, slot: Int, seed: UInt64, generator: SoundGenerator, calibrationGainDb: Float,
         context: GraphContext, perf: PerfStats, traceClocks: Bool, resolvedParams: [String: Double], tunableKeys: Set<String>) {
        layerID = layer.id
        soundID = layer.soundID
        self.slot = slot
        self.seed = seed
        graphGeneration = context.generation
        self.generator = generator
        importedGenerator = generator as? FileLoopGenerator
        feederClient = generator as? FeederClient
        layerState = layer
        self.resolvedParams = resolvedParams
        self.tunableKeys = tunableKeys
        let chain = LayerChain(generator: generator, sampleRate: context.sampleRate, maxFrames: Self.maxFrames,
                               calibrationGainDb: calibrationGainDb, shared: context.shared, seed: seed)
        self.chain = chain
        let scratch = UnsafeMutablePointer<Float>.allocate(capacity: Self.maxFrames)
        scratch.initialize(repeating: 0, count: Self.maxFrames)
        self.scratch = scratch
        let trace: ClockTrace? = traceClocks ? ClockTrace.make(capacity: 8192) : nil
        self.trace = trace
        let shared = context.shared
        node = AVAudioSourceNode(format: context.format) { [unowned(unsafe) chain, unowned(unsafe) shared, unowned(unsafe) perf] _, timestamp, frameCount, bufferList in
            LayerRuntime.render(chain: chain, shared: shared, perf: perf, trace: trace, scratch: scratch,
                                timestamp: timestamp, frameCount: frameCount, bufferList: bufferList)
        }
    }

    deinit {
        scratch.deallocate()
        trace?.deallocate()
    }

    /// Render thread. Allocation-free, lock-free (docs/06 "Luật thời gian thực").
    private static func render(chain: LayerChain, shared: SharedEngineState, perf: PerfStats, trace: ClockTrace?,
                               scratch: UnsafeMutablePointer<Float>, timestamp: UnsafePointer<AudioTimeStamp>,
                               frameCount: AVAudioFrameCount, bufferList: UnsafeMutablePointer<AudioBufferList>) -> OSStatus {
        let started = perf.begin()
        let frames = Int(frameCount)
        let stamp = timestamp.pointee
        let raw = stamp.mFlags.contains(.sampleTimeValid) ? stamp.mSampleTime : Double.nan
        let clock = shared.beginBlock(rawSampleTime: raw, frameCount: frames)
        trace?.record(clock)
        let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
        guard buffers.count > 0, let leftRaw = buffers[0].mData else { return noErr }
        let left = leftRaw.assumingMemoryBound(to: Float.self)
        let rightBuffer: UnsafeMutablePointer<Float>? = buffers.count > 1 ? buffers[1].mData?.assumingMemoryBound(to: Float.self) : nil
        var offset = 0
        while offset < frames {
            let count = min(maxFrames, frames - offset)
            let right: UnsafeMutablePointer<Float>
            if let buffer = rightBuffer {
                right = buffer + offset
            } else {
                right = scratch
            }
            chain.render(left: left + offset, right: right, frameCount: count, sampleTime: clock + Double(offset))
            offset += count
        }
        perf.end(started, clock: clock, frames: frames)
        return noErr
    }
}
