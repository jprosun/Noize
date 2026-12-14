import AVFoundation
import Foundation
import NoizeDSP

/// Feeder-side producer of one bed (docs/10 §3): decodes the segments chosen by `RecordingSegmentPlanner` with two
/// decks (two open files) and joins them with equal-power crossfades into a ring of source-rate stereo frames,
/// already at the reference level (`RecordingSpec.gainDb`). Feeder queue only, except `ring` (read by the render
/// thread through `RecordingStreamReader`). Files are opened on first use.
final class RecordingBedStream {
    static let ringSeconds = 4.0
    static let chunkSeconds = 0.25
    static let maxConsecutiveErrors = 8

    private final class Deck {
        var file: AVAudioFile?
        var buffer: AVAudioPCMBuffer?
        var segment: RecordingSegmentPlanner.Segment?
        var position = 0
    }

    let ring: FloatRingBuffer
    let sampleRate: Double
    let chunkFrames: Int
    let recID: String
    private let url: URL
    private let gain: Float
    private var planner: RecordingSegmentPlanner
    private let decks = [Deck(), Deck()]
    private var active = 0
    private var started = false
    private var introDone = 0
    private let outLeft: UnsafeMutablePointer<Float>
    private let outRight: UnsafeMutablePointer<Float>
    /// Frames written to the ring so far (this bed's stream timeline).
    private(set) var producedFrames = 0
    private(set) var failed = false
    private var consecutiveErrors = 0
    /// Tests: crossfade centres on the stream timeline, and the segments played. Nil unless enabled at init.
    private(set) var seamLog: [Int]?
    private(set) var segmentLog: [RecordingSegmentPlanner.Segment]?

    init(source: RecordedSoundPlan.Source, seed: UInt64, logSeams: Bool = false) {
        recID = source.recID
        url = source.file.url
        sampleRate = source.file.sampleRate
        gain = powf(10, Float(source.spec.gainDb.isFinite ? source.spec.gainDb : 0) / 20)
        planner = RecordingSegmentPlanner(spec: source.spec, file: source.file, seed: seed)
        ring = FloatRingBuffer(capacity: Int(Self.ringSeconds * sampleRate))
        chunkFrames = Int(Self.chunkSeconds * sampleRate)
        outLeft = .allocate(capacity: chunkFrames)
        outLeft.initialize(repeating: 0, count: chunkFrames)
        outRight = .allocate(capacity: chunkFrames)
        outRight.initialize(repeating: 0, count: chunkFrames)
        if logSeams {
            seamLog = []
            segmentLog = []
        }
    }

    deinit {
        outLeft.deallocate()
        outRight.deallocate()
    }

    var crossfadeFrames: Int { planner.crossfadeFrames }
    var isCycles: Bool { planner.isCycles }

    /// Produces one chunk into the ring. False when there is no room or the stream has failed.
    @discardableResult
    func produceChunk(preferredCycleSeconds: Double) -> Bool {
        guard !failed, ring.availableToWrite >= chunkFrames else { return false }
        if !started {
            started = true
            startSegment(on: decks[0], preferredCycleSeconds: preferredCycleSeconds, streamFrame: 0)
        }
        let crossfade = planner.crossfadeFrames
        var done = 0
        while done < chunkFrames && !failed {
            let current = decks[active]
            guard let segment = current.segment else {
                startSegment(on: current, preferredCycleSeconds: preferredCycleSeconds, streamFrame: producedFrames + done)
                continue
            }
            let fadeStart = segment.end - crossfade
            if current.position < fadeStart {
                let count = min(fadeStart - current.position, chunkFrames - done)
                guard let data = read(current, count: count) else { continue }
                let l = data.left, r = data.right
                for index in 0..<count {
                    var g = gain
                    if introDone < crossfade {
                        g *= sinf(Float.pi / 2 * (Float(introDone) + 0.5) / Float(crossfade))
                        introDone += 1
                    }
                    outLeft[done + index] = l[index] * g
                    outRight[done + index] = r[index] * g
                }
                done += count
            } else {
                let other = decks[1 - active]
                if other.segment == nil {
                    let streamFrame = producedFrames + done
                    startSegment(on: other, preferredCycleSeconds: preferredCycleSeconds, streamFrame: streamFrame)
                    seamLog?.append(streamFrame + crossfade / 2)
                }
                let progress = current.position - fadeStart
                let count = min(segment.end - current.position, chunkFrames - done)
                guard let a = read(current, count: count), let b = read(other, count: count) else { continue }
                for index in 0..<count {
                    let theta = Float.pi / 2 * (Float(progress + index) + 0.5) / Float(crossfade)
                    let out = cosf(theta) * gain, into = sinf(theta) * gain
                    outLeft[done + index] = a.left[index] * out + b.left[index] * into
                    outRight[done + index] = a.right[index] * out + b.right[index] * into
                }
                done += count
                if current.position >= segment.end {
                    current.segment = nil
                    active = 1 - active
                    introDone = crossfade
                }
            }
        }
        guard !failed else { return false }
        ring.write(left: outLeft, right: outRight, count: chunkFrames)
        producedFrames += chunkFrames
        return true
    }

    private func startSegment(on deck: Deck, preferredCycleSeconds: Double, streamFrame: Int) {
        let segment = planner.next(streamFrame: streamFrame, preferredCycleSeconds: preferredCycleSeconds)
        deck.segment = segment
        deck.position = segment.start
        segmentLog?.append(segment)
    }

    /// Reads `count` (≤ chunk) frames of the deck's segment. Errors give silence; nil once the stream has failed.
    private func read(_ deck: Deck, count: Int) -> (left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>)? {
        if deck.file == nil {
            do {
                let file = try AVAudioFile(forReading: url)
                deck.file = file
                deck.buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(chunkFrames))
            } catch {
                fail("cannot open \(url.lastPathComponent): \(error)")
                return nil
            }
        }
        guard let file = deck.file, let buffer = deck.buffer, let data = buffer.floatChannelData else {
            fail("no buffer for \(url.lastPathComponent)")
            return nil
        }
        let available = max(0, min(count, Int(file.length) - deck.position))
        var got = 0
        if available > 0 {
            do {
                if file.framePosition != AVAudioFramePosition(deck.position) {
                    file.framePosition = AVAudioFramePosition(deck.position)
                }
                try file.read(into: buffer, frameCount: AVAudioFrameCount(available))
                got = Int(buffer.frameLength)
            } catch {
                got = 0
            }
        }
        let right = buffer.format.channelCount > 1 ? data[1] : data[0]
        if got < count {
            (data[0] + got).update(repeating: 0, count: count - got)
            if right != data[0] { (right + got).update(repeating: 0, count: count - got) }
            consecutiveErrors += 1
            if consecutiveErrors > Self.maxConsecutiveErrors {
                fail("repeated read errors in \(url.lastPathComponent)")
                return nil
            }
        } else {
            consecutiveErrors = 0
        }
        deck.position += count
        return (data[0], right)
    }

    private func fail(_ reason: String) {
        guard !failed else { return }
        failed = true
        EngineLog.recordings.error("Recording \(self.recID, privacy: .public) stopped: \(reason, privacy: .public)")
    }
}
