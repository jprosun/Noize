import Foundation
import NoizeDSP

/// Chooses the source spans one bed plays (docs/10 §3). Feeder queue only.
/// - texture: random start in the usable region (`trim` minus `exclude`), random length in `segmentSeconds`,
///   never overlapping what was played recently when avoidable. "Recently" grows with the file (60 % of the usable
///   length, 30 s to 5 min), so a salient passage (a call, a car, a splash) comes back only after most of the file.
/// - cycles: the span between two adjacent `cuts`, in random order, never one of the last two cycles nor a
///   transition used recently (so no sequence of cycles comes back); `cycleSeconds` makes cycles of a closer length
///   more likely.
/// Consecutive segments overlap by `crossfadeFrames` (the equal-power crossfade).
struct RecordingSegmentPlanner {
    /// Source frames [start, end); `cycle` is −1 for texture segments.
    struct Segment: Equatable {
        let start: Int
        let end: Int
        let cycle: Int

        var length: Int { end - start }
    }

    private struct Cycle {
        let start: Int
        let end: Int
        let seconds: Double
    }

    private struct Played {
        let start: Int
        let end: Int
        let streamEnd: Int
    }

    static let recencySeconds = 30.0
    static let maxRecencySeconds = 300.0
    static let recencyFraction = 0.6
    static let defaultSegmentSeconds = (3.0, 8.0)

    let crossfadeFrames: Int
    let isCycles: Bool
    private let sampleRate: Double
    private var rng: Rng
    private let spans: [(start: Int, end: Int)]
    private let segmentFrames: (low: Int, high: Int)
    private let cycles: [Cycle]
    private let recencyFrames: Int
    private var played: [Played] = []
    private var recentCycles: [Int] = []
    private var recentTransitions: [Int] = []
    private let recentCycleCount: Int
    private let recentTransitionCount: Int
    private var lastCycle = -1

    init(spec: RecordingSpec, file: RecordingFileInfo, seed: UInt64) {
        sampleRate = file.sampleRate
        rng = Rng(seed: seed)
        let rate = file.sampleRate
        let frames = file.frames
        func frame(_ seconds: Double) -> Int { min(frames, max(0, Int((seconds * rate).rounded()))) }

        // Usable region: trim minus exclude.
        var start = 0, end = frames
        if let trim = spec.trim, trim.count == 2, trim[0].isFinite, trim[1].isFinite, trim[1] > trim[0] {
            start = frame(trim[0])
            end = frame(trim[1])
        }
        var usable: [(start: Int, end: Int)] = end > start ? [(start, end)] : [(0, frames)]
        for span in spec.exclude ?? [] where span.count == 2 && span[0].isFinite && span[1].isFinite && span[1] > span[0] {
            let low = frame(span[0]), high = frame(span[1])
            usable = usable.flatMap { piece -> [(start: Int, end: Int)] in
                guard high > piece.start, low < piece.end else { return [piece] }
                var parts: [(start: Int, end: Int)] = []
                if low > piece.start { parts.append((piece.start, low)) }
                if high < piece.end { parts.append((high, piece.end)) }
                return parts
            }
        }

        // Segment length and crossfade.
        let wantsCycles = spec.kind == .cycles
        let defaultCrossfade = wantsCycles ? 0.6 : 0.25
        var crossfade = spec.crossfadeSeconds.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil } ?? defaultCrossfade
        var low = Self.defaultSegmentSeconds.0, high = Self.defaultSegmentSeconds.1
        if let segment = spec.segmentSeconds, segment.count == 2, segment[0].isFinite, segment[1].isFinite {
            low = max(0.5, min(segment[0], segment[1]))
            high = max(low, max(segment[0], segment[1]))
        }
        crossfade = min(crossfade, low / 2)
        let crossfadeFrames = max(1, Int((crossfade * rate).rounded()))
        self.crossfadeFrames = crossfadeFrames
        segmentFrames = (Int(low * rate), Int(high * rate))
        let minimum = 2 * crossfadeFrames + Int(0.25 * rate)
        let kept = usable.filter { $0.end - $0.start >= minimum }
        spans = kept.isEmpty ? [(0, frames)] : kept
        let usableFrames = spans.reduce(0) { $0 + ($1.end - $1.start) }
        recencyFrames = max(Int(Self.recencySeconds * rate),
                            min(Int(Self.recencyFraction * Double(usableFrames)), Int(Self.maxRecencySeconds * rate)))

        // Cycles between adjacent cuts that lie inside one usable span.
        var found: [Cycle] = []
        if wantsCycles, let cuts = spec.cuts {
            let points = cuts.filter(\.isFinite).map(frame).sorted()
            if points.count >= 2 {
                for index in 0..<(points.count - 1) {
                    let c0 = points[index], c1 = points[index + 1]
                    let length = c1 - c0
                    guard length > crossfadeFrames,
                          let span = spans.first(where: { $0.start <= c0 && c1 <= $0.end }) else { continue }
                    var s = c0 - crossfadeFrames / 2
                    var e = s + length + crossfadeFrames
                    if s < span.start {
                        s = span.start
                        e = s + length + crossfadeFrames
                    }
                    if e > span.end {
                        e = span.end
                        s = max(span.start, e - length - crossfadeFrames)
                    }
                    guard e - s > 2 * crossfadeFrames else { continue }
                    found.append(Cycle(start: s, end: e, seconds: Double(length) / rate))
                }
            }
        }
        cycles = found
        isCycles = !found.isEmpty
        if wantsCycles && found.isEmpty {
            EngineLog.recordings.error("Recording \(spec.file, privacy: .public) has no usable cycles; playing it as texture")
        }
        recentCycleCount = min(max(0, found.count - 1), 2)
        // About 13 minutes of waves: no pair of cycles comes back sooner (the 10-minute no-repeat criterion).
        recentTransitionCount = min(96, found.count * max(0, found.count - 1) / 2)
    }

    /// The next segment, starting at `streamFrame` of this bed's output timeline (source frames).
    /// `preferredCycleSeconds` > 0 biases the choice of cycles toward that length.
    mutating func next(streamFrame: Int, preferredCycleSeconds: Double) -> Segment {
        isCycles ? nextCycle(preferredSeconds: preferredCycleSeconds) : nextTexture(streamFrame: streamFrame)
    }

    // MARK: - Texture

    private mutating func nextTexture(streamFrame: Int) -> Segment {
        played.removeAll { $0.streamEnd < streamFrame - recencyFrames }
        var length = segmentFrames.low + Int(uniform() * Double(segmentFrames.high - segmentFrames.low))
        var total = length + crossfadeFrames
        if !spans.contains(where: { $0.end - $0.start >= total }),
           let longest = spans.max(by: { $0.end - $0.start < $1.end - $1.start }) {
            total = longest.end - longest.start
            length = total - crossfadeFrames
        }
        // Free room: usable spans minus everything played within the recency window; pick a start uniformly in it.
        // When the full window leaves no gap long enough, shrink it step by step down to 30 s, so the most recent
        // audio is always the last to be reused.
        let floorFrames = min(recencyFrames, Int(Self.recencySeconds * sampleRate))
        var window = recencyFrames
        var fitting: [(start: Int, end: Int)] = []
        while true {
            fitting = freeRoom(since: streamFrame - window).filter { $0.end - $0.start >= total }
            if !fitting.isEmpty || window <= floorFrames { break }
            window = max(floorFrames, window * 3 / 4)
        }
        let segment: Segment
        if fitting.isEmpty {
            segment = leastOverlapping(total: total, since: streamFrame - floorFrames)
        } else {
            let room = fitting.map { Double($0.end - $0.start - total + 1) }
            var pick = uniform() * room.reduce(0, +)
            var index = 0
            while index < fitting.count - 1 && pick >= room[index] {
                pick -= room[index]
                index += 1
            }
            let start = fitting[index].start + min(Int(pick), fitting[index].end - fitting[index].start - total)
            segment = Segment(start: start, end: start + total, cycle: -1)
        }
        played.append(Played(start: segment.start, end: segment.end, streamEnd: streamFrame + segment.length))
        return segment
    }

    /// Usable spans minus the source played by segments that ended after `streamFrame`.
    private func freeRoom(since streamFrame: Int) -> [(start: Int, end: Int)] {
        let blocked = played.filter { $0.streamEnd >= streamFrame }
            .map { (start: $0.start, end: $0.end) }
            .sorted { $0.start < $1.start }
        var free: [(start: Int, end: Int)] = []
        for span in spans {
            var cursor = span.start
            for item in blocked where item.end > cursor && item.start < span.end {
                if item.start > cursor { free.append((cursor, item.start)) }
                cursor = max(cursor, item.end)
            }
            if cursor < span.end { free.append((cursor, span.end)) }
        }
        return free
    }

    /// When even the last 30 s cover too much of the file: the random candidate that overlaps them least.
    private mutating func leastOverlapping(total: Int, since streamFrame: Int) -> Segment {
        let recent = played.filter { $0.streamEnd >= streamFrame }
        let fitting = spans.filter { $0.end - $0.start >= total }
        let candidates = fitting.isEmpty ? [spans[0]] : fitting
        var best = Segment(start: candidates[0].start, end: candidates[0].start + total, cycle: -1)
        var bestOverlap = Int.max
        for _ in 0..<16 {
            let span = candidates[Int(uniform() * Double(candidates.count)) % candidates.count]
            let start = span.start + Int(uniform() * Double(max(0, span.end - span.start - total)))
            let candidate = Segment(start: start, end: start + total, cycle: -1)
            let overlap = recent.reduce(0) { sum, item in
                sum + max(0, min(item.end, candidate.end) - max(item.start, candidate.start))
            }
            if overlap < bestOverlap {
                best = candidate
                bestOverlap = overlap
            }
        }
        return best
    }

    // MARK: - Cycles

    private mutating func nextCycle(preferredSeconds: Double) -> Segment {
        let count = cycles.count
        var choice = 0
        if count > 1 {
            var candidates = (0..<count).filter { index in
                !recentCycles.contains(index) && !recentTransitions.contains(lastCycle * count + index)
            }
            if candidates.isEmpty { candidates = (0..<count).filter { !recentCycles.contains($0) } }
            if candidates.isEmpty { candidates = (0..<count).filter { $0 != lastCycle } }
            let weights = candidates.map { index -> Double in
                guard preferredSeconds > 0 else { return 1 }
                let deviation = (cycles[index].seconds - preferredSeconds) / (0.15 * preferredSeconds)
                return 0.02 + exp(-0.5 * deviation * deviation)
            }
            var pick = uniform() * weights.reduce(0, +)
            choice = candidates[candidates.count - 1]
            for (offset, weight) in weights.enumerated() {
                if pick < weight {
                    choice = candidates[offset]
                    break
                }
                pick -= weight
            }
        }
        if lastCycle >= 0 {
            recentTransitions.append(lastCycle * count + choice)
            if recentTransitions.count > recentTransitionCount { recentTransitions.removeFirst() }
        }
        recentCycles.append(choice)
        if recentCycles.count > recentCycleCount { recentCycles.removeFirst() }
        lastCycle = choice
        let cycle = cycles[choice]
        return Segment(start: cycle.start, end: cycle.end, cycle: choice)
    }

    /// Uniform in [0, 1) with 53-bit resolution (frame positions in long files).
    private mutating func uniform() -> Double {
        Double(rng.next() >> 11) * (1.0 / 9_007_199_254_740_992)
    }

    /// Cycle lengths in seconds (tests).
    var cycleSeconds: [Double] { cycles.map(\.seconds) }
}
