import AudioToolbox
import AVFoundation
import NoizeDSP

/// What the main actor needs to build layers and previews for the current graph.
struct GraphContext: @unchecked Sendable {
    let generation: Int
    let format: AVAudioFormat
    let sampleRate: Double
    let shared: SharedEngineState
}

/// The fixed part of the audio graph (docs/03 mục 5):
/// `layerMixer → masterEQ (16) → notchEQ (1, bypass) → limiter → mainMixer`, `BellNode → mainMixer`.
/// Layer and preview nodes are attached to `layerMixer` later. Owned by `EngineCore`, control queue only.
final class AudioGraph {
    static let maxFrames: AVAudioFrameCount = 4096

    static let limiterDescription = AudioComponentDescription(
        componentType: kAudioUnitType_Effect,
        componentSubType: kAudioUnitSubType_PeakLimiter,
        componentManufacturer: kAudioUnitManufacturer_Apple,
        componentFlags: 0,
        componentFlagsMask: 0
    )

    let generation: Int
    let engine: AVAudioEngine
    let format: AVAudioFormat
    let sampleRate: Double
    let shared: SharedEngineState
    let layerMixer: AVAudioMixerNode
    let masterEQ: AVAudioUnitEQ
    let notchEQ: AVAudioUnitEQ
    let limiter: AVAudioUnitEffect
    let bellQueue: EventQueue
    let bellRenderer: BellNodeRenderer
    let bellNode: AVAudioSourceNode
    let isOffline: Bool
    private let offlineBuffer: AVAudioPCMBuffer?

    var context: GraphContext {
        GraphContext(generation: generation, format: format, sampleRate: sampleRate, shared: shared)
    }

    /// `offlineSampleRate` non-nil builds a manual-rendering engine for tests (no audio device needed).
    init(generation: Int, offlineSampleRate: Double?, bellVoice: (Double) -> BellVoicing, perf: PerfStats, bellGain: Float) throws {
        let engine = AVAudioEngine()
        if let rate = offlineSampleRate {
            guard let offlineFormat = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2) else {
                throw EngineError.graphBuildFailed
            }
            do {
                try engine.enableManualRenderingMode(.offline, format: offlineFormat, maximumFrameCount: Self.maxFrames)
            } catch {
                throw EngineError.graphBuildFailed
            }
        }
        var rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        if !(rate > 0) { rate = 48_000 }
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2) else {
            throw EngineError.graphBuildFailed
        }

        self.generation = generation
        self.engine = engine
        self.format = format
        self.sampleRate = rate
        self.isOffline = offlineSampleRate != nil
        shared = SharedEngineState(sampleRate: rate)
        layerMixer = AVAudioMixerNode()
        masterEQ = AVAudioUnitEQ(numberOfBands: EQMapper.bandCount)
        notchEQ = AVAudioUnitEQ(numberOfBands: 1)
        limiter = AVAudioUnitEffect(audioComponentDescription: Self.limiterDescription)
        bellQueue = EventQueue(capacity: 64)
        bellRenderer = BellNodeRenderer(voice: bellVoice(rate), queue: bellQueue, shared: shared, perf: perf, initialGain: bellGain)
        bellNode = bellRenderer.makeNode(format: format)
        if offlineSampleRate != nil {
            offlineBuffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: Self.maxFrames)
        } else {
            offlineBuffer = nil
        }

        engine.attach(layerMixer)
        engine.attach(masterEQ)
        engine.attach(notchEQ)
        engine.attach(limiter)
        engine.attach(bellNode)
        engine.connect(layerMixer, to: masterEQ, format: format)
        engine.connect(masterEQ, to: notchEQ, format: format)
        engine.connect(notchEQ, to: limiter, format: format)
        engine.connect(limiter, to: engine.mainMixerNode, format: format)
        engine.connect(bellNode, to: engine.mainMixerNode, format: format)
        layerMixer.outputVolume = 1
        engine.mainMixerNode.outputVolume = 1

        configureLimiter()
        configureNotch()
        engine.prepare()
    }

    /// Attaches a source node and connects it to the next free input of `layerMixer`.
    func attachToLayerMixer(_ node: AVAudioNode) {
        engine.attach(node)
        engine.connect(node, to: layerMixer, format: format)
    }

    func detach(_ node: AVAudioNode) {
        guard node.engine === engine else { return }
        engine.disconnectNodeOutput(node)
        engine.detach(node)
    }

    /// Offline tests: renders `frames` frames and appends them. Returns false if the engine is not running.
    func renderOffline(frames: Int, left: inout [Float], right: inout [Float]) -> Bool {
        guard let buffer = offlineBuffer, engine.isRunning else { return false }
        var remaining = frames
        while remaining > 0 {
            let count = min(remaining, Int(Self.maxFrames))
            guard let status = try? engine.renderOffline(AVAudioFrameCount(count), to: buffer), status == .success,
                  let data = buffer.floatChannelData else { return false }
            let rendered = Int(buffer.frameLength)
            left.append(contentsOf: UnsafeBufferPointer(start: data[0], count: rendered))
            let rightChannel = buffer.format.channelCount > 1 ? data[1] : data[0]
            right.append(contentsOf: UnsafeBufferPointer(start: rightChannel, count: rendered))
            remaining -= count
        }
        return true
    }

    private func configureLimiter() {
        let unit = limiter.audioUnit
        AudioUnitSetParameter(unit, AudioUnitParameterID(kLimiterParam_AttackTime), kAudioUnitScope_Global, 0, 0.012, 0)
        AudioUnitSetParameter(unit, AudioUnitParameterID(kLimiterParam_DecayTime), kAudioUnitScope_Global, 0, 0.06, 0)
        AudioUnitSetParameter(unit, AudioUnitParameterID(kLimiterParam_PreGain), kAudioUnitScope_Global, 0, 6, 0)
    }

    private func configureNotch() {
        guard let band = notchEQ.bands.first else { return }
        band.filterType = .bandStop
        band.frequency = 4000
        band.bandwidth = 1
        band.gain = 0
        band.bypass = true
    }
}
