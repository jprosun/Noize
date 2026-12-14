import AVFoundation
import NoizeDSP

/// One preview of a library sound (docs/03 mục 15, R-F02-7): a temporary node on `layerMixer` that does not use
/// `LayerChain`. Gain = calibration × defaultVolume² × envelope × masterGainFull. The envelope rises 0.5 s,
/// holds, and falls 0.5 s ending exactly at `seconds` (contract comment of `preview`).
final class PreviewPlayer: @unchecked Sendable {
    static let maxFrames = 4096
    static let rampSeconds = 0.5

    let soundID: String
    let graphGeneration: Int
    let generator: SoundGenerator
    /// Imported and recorded generators: fed by `ImportedFeeder`, started after the prefill.
    let feederClient: FeederClient?
    let node: AVAudioSourceNode
    // [0] master gain target (control queue), [1] stop fade length in frames, 0 = none (control queue),
    // [2] finished flag (render), [3] smoothed master gain (render)
    private let cells: UnsafeMutablePointer<Float>
    // Render only: [0] frames rendered, [1] stop start frame (−1 = none), [2] envelope at stop, [3] stop length
    private let renderState: UnsafeMutablePointer<Double>
    private let scratch: UnsafeMutablePointer<Float>

    init(soundID: String, generator: SoundGenerator, staticGain: Float, seconds: Double, context: GraphContext, masterGain: Float) {
        self.soundID = soundID
        graphGeneration = context.generation
        self.generator = generator
        feederClient = generator as? FeederClient
        let cells = UnsafeMutablePointer<Float>.allocate(capacity: 4)
        cells.initialize(repeating: 0, count: 4)
        cells[0] = masterGain
        cells[3] = masterGain
        self.cells = cells
        let renderState = UnsafeMutablePointer<Double>.allocate(capacity: 4)
        renderState.initialize(repeating: 0, count: 4)
        renderState[1] = -1
        self.renderState = renderState
        let scratch = UnsafeMutablePointer<Float>.allocate(capacity: Self.maxFrames)
        scratch.initialize(repeating: 0, count: Self.maxFrames)
        self.scratch = scratch

        let rate = context.sampleRate
        let total = max(0.05, seconds.isFinite ? seconds : 6) * rate
        let ramp = min(Self.rampSeconds * rate, total / 2)
        let smoothing = Float(1 - exp(-1 / (0.02 * rate)))
        let envelope = Envelope(total: total, attack: ramp, release: ramp)
        node = AVAudioSourceNode(format: context.format) { [unowned(unsafe) generator] isSilence, _, frameCount, bufferList in
            PreviewPlayer.render(generator: generator, cells: cells, state: renderState, scratch: scratch, staticGain: staticGain,
                                 envelope: envelope, smoothing: smoothing, isSilence: isSilence, frameCount: frameCount,
                                 bufferList: bufferList)
        }
    }

    deinit {
        cells.deallocate()
        renderState.deallocate()
        scratch.deallocate()
    }

    /// Control queue. Un-ducked `masterVolume² × maxVolume`.
    func setMasterGain(_ value: Float) {
        cells[0] = value
    }

    /// Control queue. Fades out from the current level over `fadeSeconds`, then finishes.
    func requestStop(fadeSeconds: Double, sampleRate: Double) {
        guard cells[1] == 0 else { return }
        cells[1] = Float(max(1, fadeSeconds * sampleRate))
    }

    /// True once the envelope (or a requested stop) has reached zero. Read on the control queue.
    var isFinished: Bool { cells[2] != 0 }

    private struct Envelope {
        let total: Double
        let attack: Double
        let release: Double

        @inline(__always)
        func value(at frame: Double) -> Double {
            if frame >= total { return 0 }
            if frame < attack { return frame / attack }
            let remaining = total - frame
            if remaining < release { return remaining / release }
            return 1
        }
    }

    /// Render thread. Allocation-free.
    private static func render(generator: SoundGenerator, cells: UnsafeMutablePointer<Float>, state: UnsafeMutablePointer<Double>,
                               scratch: UnsafeMutablePointer<Float>, staticGain: Float, envelope: Envelope, smoothing: Float,
                               isSilence: UnsafeMutablePointer<ObjCBool>, frameCount: AVAudioFrameCount,
                               bufferList: UnsafeMutablePointer<AudioBufferList>) -> OSStatus {
        let frames = Int(frameCount)
        let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
        guard buffers.count > 0, let leftRaw = buffers[0].mData else { return noErr }
        let left = leftRaw.assumingMemoryBound(to: Float.self)
        let rightBuffer: UnsafeMutablePointer<Float>? = buffers.count > 1 ? buffers[1].mData?.assumingMemoryBound(to: Float.self) : nil
        if cells[2] != 0 {
            left.update(repeating: 0, count: frames)
            rightBuffer?.update(repeating: 0, count: frames)
            isSilence.pointee = true
            return noErr
        }
        var position = state[0]
        if state[1] < 0, cells[1] > 0 {
            state[1] = position
            state[2] = envelope.value(at: position)
            state[3] = Double(cells[1])
        }
        let target = cells[0]
        var master = cells[3]
        var finished = false
        var offset = 0
        while offset < frames {
            let count = min(maxFrames, frames - offset)
            let chunkLeft = left + offset
            let chunkRight: UnsafeMutablePointer<Float>
            if let right = rightBuffer {
                chunkRight = right + offset
            } else {
                chunkRight = scratch
            }
            generator.render(left: chunkLeft, right: chunkRight, frameCount: count)
            for frame in 0..<count {
                var level = envelope.value(at: position)
                if state[1] >= 0 {
                    let fade = max(0, 1 - (position - state[1]) / state[3])
                    level = min(level, state[2] * fade)
                }
                master += (target - master) * smoothing
                let gain = staticGain * master * Float(level)
                chunkLeft[frame] *= gain
                chunkRight[frame] *= gain
                position += 1
            }
            offset += count
        }
        if position >= envelope.total || (state[1] >= 0 && position - state[1] >= state[3]) {
            finished = true
        }
        state[0] = position
        cells[3] = master
        if finished { cells[2] = 1 }
        return noErr
    }
}
