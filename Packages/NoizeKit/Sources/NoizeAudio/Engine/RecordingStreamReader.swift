import Foundation

/// Render-side reader of one recording stream (docs/10 §3): takes source-rate frames from the stream's ring and
/// resamples them to the engine rate times the layer's playback `rate` (4-point Catmull-Rom interpolation), adding
/// the result into the layer buffers with a gain ramp. Allocation-free, lock-free.
/// When the ring runs dry the missing frames are silence, faded out over 64 frames, and the underrun is counted;
/// the sound fades back in when data returns.
final class RecordingStreamReader: @unchecked Sendable {
    static let fadeFrames = 64

    let ring: FloatRingBuffer
    /// Source frames per output frame at rate 1.
    let baseIncrement: Double
    private let capacity: Int
    private let left: UnsafeMutablePointer<Float>
    private let right: UnsafeMutablePointer<Float>
    // [0] valid frames in the buffers, [1] starved flag (render only)
    private let counts: UnsafeMutablePointer<Int>
    // [0] read position in the buffers (render only)
    private let position: UnsafeMutablePointer<Double>
    // [0] underruns (written by render, read by the feeder)
    private let underruns: UnsafeMutablePointer<Int>

    init(ring: FloatRingBuffer, sourceRate: Double, engineRate: Double, maxFrames: Int, maxRate: Double) {
        self.ring = ring
        baseIncrement = sourceRate / max(engineRate, 1)
        capacity = Int((Double(maxFrames) * baseIncrement * maxRate).rounded(.up)) + 16
        left = .allocate(capacity: capacity)
        left.initialize(repeating: 0, count: capacity)
        right = .allocate(capacity: capacity)
        right.initialize(repeating: 0, count: capacity)
        counts = .allocate(capacity: 2)
        counts.initialize(repeating: 0, count: 2)
        // One frame of (silent) history before the first source frame: buffer index 1 = stream frame 0.
        counts[0] = 1
        position = .allocate(capacity: 1)
        position.initialize(to: 1)
        underruns = .allocate(capacity: 1)
        underruns.initialize(to: 0)
    }

    deinit {
        left.deallocate()
        right.deallocate()
        counts.deallocate()
        position.deallocate()
        underruns.deallocate()
    }

    /// Render calls that ran short of data so far.
    var underrunCount: Int { underruns.pointee }

    /// Render thread. Adds `frames` resampled frames into `outLeft`/`outRight`. The playback rate moves linearly
    /// from `rate0` to `rate1` and the gain from `gain0` to `gain1` over the block.
    func render(addingTo outLeft: UnsafeMutablePointer<Float>, _ outRight: UnsafeMutablePointer<Float>, frames: Int,
                rate0: Double, rate1: Double, gain0: Float, gain1: Float) {
        guard frames > 0 else { return }
        var pos = position.pointee
        var count = counts[0]
        var increment = baseIncrement * rate0
        let incrementEnd = baseIncrement * rate1
        let incrementStep = (incrementEnd - increment) / Double(frames)
        // Frames needed: up to index floor(last position) + 2.
        let lastPosition = pos + Double(frames) * max(increment, incrementEnd) + 1
        let needed = min(capacity, Int(lastPosition) + 3)
        if needed > count {
            fetch(count: needed - count, at: count)
            count = needed
        }
        var gain = gain0
        let gainStep = (gain1 - gain0) / Float(frames)
        let limit = Double(count - 3)
        let sourceLeft = left, sourceRight = right
        for frame in 0..<frames {
            let p = min(pos, limit)
            let index = Int(p)
            let fraction = Float(p - Double(index))
            outLeft[frame] += gain * Self.catmullRom(sourceLeft, index, fraction)
            outRight[frame] += gain * Self.catmullRom(sourceRight, index, fraction)
            pos += increment
            increment += incrementStep
            gain += gainStep
        }
        // Keep one frame of history before the next read position.
        let drop = min(count - 4, Int(pos) - 1)
        if drop > 0 {
            let keep = count - drop
            left.update(from: left + drop, count: keep)
            right.update(from: right + drop, count: keep)
            count = keep
            pos -= Double(drop)
        }
        counts[0] = count
        position.pointee = pos
    }

    /// Reads `wanted` frames from the ring into the buffers at `offset`, zero-filling and fading what is missing.
    private func fetch(count wanted: Int, at offset: Int) {
        let got = ring.read(left: left + offset, right: right + offset, count: wanted)
        let fade = Self.fadeFrames
        if got < wanted {
            (left + offset + got).update(repeating: 0, count: wanted - got)
            (right + offset + got).update(repeating: 0, count: wanted - got)
            if counts[1] == 0 {
                // Fade the last frames that did arrive down to silence.
                let span = min(fade, got)
                for index in 0..<span {
                    let g = Float(span - index) / Float(span + 1)
                    left[offset + got - span + index] *= g
                    right[offset + got - span + index] *= g
                }
                counts[1] = 1
            }
            underruns.pointee += 1
        } else if counts[1] != 0 {
            let span = min(fade, got)
            for index in 0..<span {
                let g = Float(index + 1) / Float(span + 1)
                left[offset + index] *= g
                right[offset + index] *= g
            }
            counts[1] = 0
        }
    }

    @inline(__always)
    private static func catmullRom(_ x: UnsafeMutablePointer<Float>, _ index: Int, _ t: Float) -> Float {
        let x0 = x[index - 1], x1 = x[index], x2 = x[index + 1], x3 = x[index + 2]
        let c1 = 0.5 * (x2 - x0)
        let c2 = x0 - 2.5 * x1 + 2 * x2 - 0.5 * x3
        let c3 = 0.5 * (x3 - x0) + 1.5 * (x1 - x2)
        return x1 + t * (c1 + t * (c2 + t * c3))
    }
}
