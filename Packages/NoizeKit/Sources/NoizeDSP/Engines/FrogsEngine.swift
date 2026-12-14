import Foundation

/// Engine "frogs" (paddy): cánh đồng sau mưa, vài con ếch "ộp… ộp ộp" trầm ở nhiều hướng, con này dứt con kia đáp, xen một hai
/// con nhái "rét rét" cao hơn, có khoảng lặng và nền đêm rất mỏng (docs/04b mục 2).
///
/// Mỗi tiếng ộp là chuỗi xung đơn mẫu (20–80 Hz, jitter ±3%) đi qua hai bộ cộng hưởng (F1 và 2,3·F1) cộng chút hơi thở;
/// F1 quét lên rồi xuống trong tiếng ộp. Lịch gọi/đáp xử lý ở khối điều khiển 32 mẫu (độ phân giải 0,7 ms).
public final class FrogsEngine: SoundGenerator {
    private static let frogPool = 10
    private static let treePool = 2
    private static let logSize = 256

    private struct Frog {
        var bp1 = Biquad(), bp2 = Biquad()
        var lp = OnePole()
        var noise: WhiteNoise
        var size: Float = 0.5
        var ratio: Float = 1
        var pulseHz: Float = 40
        var croakBase: Float = 0.2
        var dist: Float = 0.5
        var panL: Float = 0.7, panR: Float = 0.7
        var gain: Float = 0.6
        var phase: Float = 0
        var inc: Float = 0.001
        var incBase: Float = 0.001
        var state = 0                    // 0 im, 1 đang ộp, 2 chờ tiếng kế trong lượt
        var timer: Float = 1
        var croakT: Float = 0
        var croakDur: Float = 0.2
        var croaksLeft = 0
        var croakIndex = 0
        var amp: Float = 1
        var pulseAmp: Float = 6
        var envNow: Float = 0
        var env = LifeRamp()
        var f1: Float = 420
        var listed = false
        var boutStart: Int64 = 0
    }

    private struct Tree {
        var osc: SineOsc
        var panL: Float = 0.7, panR: Float = 0.7
        var state = 0                    // 0 nghỉ, 1 trong chuỗi
        var timer: Float = 5
        var trainLeft: Float = 0
        var pulseTimer: Float = 0
        var pulsePos = -1
        var pulseLen = 1
        var amp: Float = 0.4
        var rate: Float = 20
    }

    private struct LogEntry {
        var start: Int64 = 0
        var end: Int64 = 0
    }

    private struct State {
        var rng: Rng
        var ctl = 0
        var tick = 0
        var index: Int64 = 0
        var pink: PinkNoise
        var floorLp = OnePole()
        var pitch: Smoother
        var activeCount = 0
        var bouts = 0
        var logPos = 0
    }

    private let sr: Float
    private let sampleRate: Double
    private let seed: UInt64
    private let targets: UnsafeMutablePointer<Float>      // 0 density, 1 pitchHz
    private let frogs: UnsafeMutablePointer<Frog>
    private let trees: UnsafeMutablePointer<Tree>
    private let active: UnsafeMutablePointer<Int>
    private let log: UnsafeMutablePointer<LogEntry>
    private let hann: LifeTable
    private let room: LifeRoom
    private let s: UnsafeMutablePointer<State>
    private let outputGain: Float = 2.0
    private let floorGain: Float = 0.035            // nền đêm ≈ −52 dBFS: dưới cổng −50 dBFS và dưới −45 dBFS

    /// Số lượt gọi (bout) đã bắt đầu.
    var debugBoutCount: Int { s.pointee.bouts }
    var debugEventCount: Int { s.pointee.bouts }

    /// (mẫu bắt đầu, mẫu kết thúc) của tối đa 256 lượt gần nhất, theo thời gian bắt đầu.
    var debugBoutLog: [(start: Int64, end: Int64)] {
        let n = min(s.pointee.logPos, FrogsEngine.logSize)
        let first = s.pointee.logPos - n
        return (0..<n).map { i in
            let e = log[(first + i) % FrogsEngine.logSize]
            return (e.start, e.end)
        }
    }

    public init(config: GeneratorConfig) {
        sampleRate = config.sampleRate
        sr = Float(config.sampleRate)
        seed = config.seed
        targets = .allocate(capacity: 2)
        targets[0] = LifeMath.clamp(config.value("density", 0.5), 0, 1)
        targets[1] = LifeMath.clamp(config.value("pitchHz", 420), 150, 900)
        frogs = .allocate(capacity: FrogsEngine.frogPool)
        for i in 0..<FrogsEngine.frogPool {
            frogs.advanced(by: i).initialize(to: Frog(noise: WhiteNoise(seed: Rng.derive(config.seed, UInt64(10 + i)))))
        }
        trees = .allocate(capacity: FrogsEngine.treePool)
        trees.initialize(repeating: Tree(osc: SineOsc(sampleRate: config.sampleRate)), count: FrogsEngine.treePool)
        active = .allocate(capacity: FrogsEngine.frogPool)
        active.initialize(repeating: 0, count: FrogsEngine.frogPool)
        log = .allocate(capacity: FrogsEngine.logSize)
        log.initialize(repeating: LogEntry(), count: FrogsEngine.logSize)
        hann = LifeTable(count: 256) { x in 0.5 - 0.5 * cosf(2 * Float.pi * x) }
        room = LifeRoom(sampleRate: config.sampleRate, size: 0.5, decayS: 0.9, damping: 0.6, mix: 0.18)
        s = .allocate(capacity: 1)
        s.initialize(to: FrogsEngine.makeState(seed: seed, sampleRate: sampleRate, targets: targets))
        setupVoices()
    }

    deinit {
        s.deinitialize(count: 1)
        s.deallocate()
        frogs.deinitialize(count: FrogsEngine.frogPool)
        frogs.deallocate()
        trees.deinitialize(count: FrogsEngine.treePool)
        trees.deallocate()
        active.deallocate()
        log.deinitialize(count: FrogsEngine.logSize)
        log.deallocate()
        targets.deallocate()
    }

    public func setParameter(_ key: String, value: Float) {
        guard value.isFinite else { return }
        switch key {
        case "density": targets[0] = LifeMath.clamp(value, 0, 1)
        case "pitchHz": targets[1] = LifeMath.clamp(value, 150, 900)
        default: break
        }
    }

    public func reset() {
        s.pointee = FrogsEngine.makeState(seed: seed, sampleRate: sampleRate, targets: targets)
        for i in 0..<FrogsEngine.frogPool {
            frogs[i] = Frog(noise: WhiteNoise(seed: Rng.derive(seed, UInt64(10 + i))))
        }
        trees.update(repeating: Tree(osc: SineOsc(sampleRate: sampleRate)), count: FrogsEngine.treePool)
        log.update(repeating: LogEntry(), count: FrogsEngine.logSize)
        room.reset()
        setupVoices()
    }

    func debugSmoothed(_ key: String) -> Float {
        switch key {
        case "pitchHz": return s.pointee.pitch.current
        case "density": return targets[0]
        default: return 0
        }
    }

    private static func makeState(seed: UInt64, sampleRate: Double, targets: UnsafeMutablePointer<Float>) -> State {
        let cr = sampleRate / Double(LifeConst.controlBlock)
        var st = State(rng: Rng(seed: Rng.derive(seed, 0)), pink: PinkNoise(seed: Rng.derive(seed, 1)),
                       pitch: Smoother(timeMs: 200, sampleRate: cr, initial: targets[1]))
        st.floorLp.setLowpass(cutoffHz: 1500, sampleRate: sampleRate)
        return st
    }

    private func setupVoices() {
        let st = s
        let density = targets[0]
        let meanGap = 8 - 6.5 * density
        for i in 0..<FrogsEngine.frogPool {
            var rng = Rng(seed: Rng.derive(seed, UInt64(100 + i)))
            frogs[i].size = rng.uniform()
            frogs[i].ratio = 0.7 + 0.7 * (1 - frogs[i].size)
            frogs[i].pulseHz = 20 + 60 * (1 - frogs[i].size)
            frogs[i].croakBase = 0.12 + 0.23 * frogs[i].size
            frogs[i].dist = rng.uniform()
            let g = Panner.gains(pan: rng.range(-0.9, 0.9))
            frogs[i].panL = g.left
            frogs[i].panR = g.right
            frogs[i].gain = 0.35 + 0.65 * powf(1 - frogs[i].dist, 1.3)
            frogs[i].lp.setLowpass(cutoffHz: 4000 - 2500 * frogs[i].dist, sampleRate: sampleRate)
            frogs[i].timer = rng.range(0, meanGap)               // lượt đầu ngẫu nhiên trong [0, G]
        }
        for i in 0..<FrogsEngine.treePool {
            var rng = Rng(seed: Rng.derive(seed, UInt64(200 + i)))
            let g = Panner.gains(pan: rng.range(-0.8, 0.8))
            trees[i].panL = g.left
            trees[i].panR = g.right
            trees[i].timer = rng.range(2, 12)
            trees[i].amp = rng.range(0.3, 0.5)
        }
        st.pointee.activeCount = 0
    }

    private func frogCount(_ density: Float) -> Int { 2 + Int((8 * density).rounded()) }

    public func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        var done = 0
        while done < frameCount {
            if s.pointee.ctl == 0 {
                control()
                s.pointee.ctl = LifeConst.controlBlock
            }
            let n = min(s.pointee.ctl, frameCount - done)
            process(left + done, right + done, n)
            s.pointee.ctl -= n
            done += n
        }
    }

    // MARK: Lịch gọi đáp

    private func startCroak(_ i: Int) {
        let st = s
        let later = frogs[i].croakIndex > 0
        frogs[i].state = 1
        frogs[i].croakT = 0
        frogs[i].croakDur = frogs[i].croakBase * (1 + 0.15 * st.pointee.rng.bipolar())
        frogs[i].amp = (1 + 0.12 * st.pointee.rng.bipolar()) * (later ? 0.85 : 1)
        frogs[i].croakIndex += 1
        frogs[i].incBase = frogs[i].pulseHz * (1 + 0.05 * st.pointee.rng.bipolar()) / sr
        frogs[i].inc = frogs[i].incBase * 1.1
        frogs[i].phase = 0.9
        frogs[i].listed = true
    }

    private func control() {
        let st = s
        let dt = Float(LifeConst.controlBlock) / sr
        let density = targets[0]
        let pitch = st.pointee.pitch.next(targets[1])
        let tick = st.pointee.tick
        st.pointee.tick = tick &+ 1
        let n = frogCount(density)
        let meanGap = 8 - 6.5 * density
        let steps = LifeConst.controlBlock

        for i in 0..<FrogsEngine.frogPool {
            switch frogs[i].state {
            case 0:
                frogs[i].timer -= dt
                if frogs[i].timer <= 0 {
                    if i < n {
                        frogs[i].croaksLeft = 2 + Int(st.pointee.rng.range(0, 4))        // 2–5 tiếng
                        frogs[i].croakIndex = 0
                        frogs[i].boutStart = st.pointee.index
                        st.pointee.bouts += 1
                        startCroak(i)
                    } else {
                        frogs[i].timer = 1                  // con thừa: nằm im
                    }
                }
            case 1:
                frogs[i].croakT += dt
                if frogs[i].croakT >= frogs[i].croakDur {
                    frogs[i].croaksLeft -= 1
                    if frogs[i].croaksLeft > 0 {
                        frogs[i].state = 2
                        frogs[i].timer = st.pointee.rng.range(0.15, 0.4)
                    } else {
                        endBout(i, meanGap: meanGap, n: n)
                    }
                }
            default:
                frogs[i].timer -= dt
                if frogs[i].timer <= 0 { startCroak(i) }
            }
            // bao hình: lên tuyến tính 15 ms, giữ, tắt hàm mũ τ = 60 ms
            let targetEnv: Float
            if frogs[i].state == 1 {
                let up = min(frogs[i].croakT / 0.015, 1)
                targetEnv = up
                frogs[i].envNow = up
            } else {
                frogs[i].envNow *= expf(-dt / 0.06)
                targetEnv = frogs[i].envNow
            }
            frogs[i].env.set(targetEnv, over: steps)
            let running = frogs[i].state == 1 || frogs[i].envNow > 1e-3
            if running && frogs[i].listed == false { frogs[i].listed = true }
            if !running { frogs[i].listed = false; frogs[i].envNow = 0 }
            // F1 trượt trong tiếng ộp: +8% trong 30% đầu rồi về −5%; cập nhật hệ số lọc mỗi 4 khối
            if running && (tick + i) & 3 == 0 {
                let x = min(frogs[i].croakT / max(frogs[i].croakDur, 0.01), 1)
                let trajectory: Float = x < 0.3 ? 1 + 0.08 * (x / 0.3) : 1.08 - 0.13 * ((x - 0.3) / 0.7)
                let f1 = pitch * frogs[i].ratio * trajectory
                frogs[i].f1 = f1
                // nhịp xung chậm dần trong tiếng ộp (túi kêu xẹp dần): +10% đầu → −10% cuối (noize-sound-algo)
                frogs[i].inc = frogs[i].incBase * (1.1 - 0.2 * x)
                frogs[i].bp1.setBandpass(f1, q: 6, sampleRate: sampleRate)
                frogs[i].bp2.setBandpass(min(2.3 * f1, 0.45 * sr), q: 8, sampleRate: sampleRate)
                frogs[i].pulseAmp = 6 * sqrtf(420 / max(f1, 50))
            }
        }
        // danh sách giọng đang chạy
        var count = 0
        for i in 0..<FrogsEngine.frogPool where frogs[i].listed {
            active[count] = i
            count += 1
        }
        st.pointee.activeCount = count

        // nhái: chuỗi chớp 6 ms ở 3·p
        let treeCount = density >= 0.7 ? 2 : (density >= 0.3 ? 1 : 0)
        for i in 0..<FrogsEngine.treePool {
            if trees[i].state == 0 {
                trees[i].timer -= dt
                if trees[i].timer <= 0 && i < treeCount {
                    trees[i].state = 1
                    trees[i].trainLeft = st.pointee.rng.range(0.5, 2)
                    trees[i].rate = st.pointee.rng.range(15, 25)
                    trees[i].pulseTimer = 0
                } else if trees[i].timer <= 0 {
                    trees[i].timer = 1
                }
            } else {
                trees[i].trainLeft -= dt
                trees[i].pulseTimer -= dt
                if trees[i].pulseTimer <= 0 {
                    trees[i].pulseTimer += 1 / trees[i].rate
                    trees[i].pulsePos = 0
                    trees[i].pulseLen = max(Int(0.006 * sr), 2)
                    trees[i].osc.setFrequency(min(3 * pitch, 2600))
                }
                if trees[i].trainLeft <= 0 {
                    trees[i].state = 0
                    trees[i].timer = st.pointee.rng.range(6, 15)
                }
            }
        }
    }

    private func endBout(_ i: Int, meanGap: Float, n: Int) {
        let st = s
        frogs[i].state = 0
        frogs[i].timer = min(max(st.pointee.rng.exponential(mean: meanGap), 0.4), 20)
        // ghi nhật ký (bắt đầu, kết thúc)
        log[st.pointee.logPos % FrogsEngine.logSize] = LogEntry(start: frogs[i].boutStart, end: st.pointee.index)
        st.pointee.logPos += 1
        // gọi đáp: xác suất 0,6 một ếch khác đang im đáp lại sau 0,3–1,0 giây
        if st.pointee.rng.chance(0.6) {
            var candidates = 0
            for j in 0..<min(n, FrogsEngine.frogPool) where j != i && frogs[j].state == 0 { candidates += 1 }
            if candidates > 0 {
                var pick = Int(st.pointee.rng.range(0, Float(candidates)))
                for j in 0..<min(n, FrogsEngine.frogPool) where j != i && frogs[j].state == 0 {
                    if pick == 0 {
                        let answer = st.pointee.rng.range(0.3, 1.0)
                        if frogs[j].timer > answer { frogs[j].timer = answer }
                        break
                    }
                    pick -= 1
                }
            }
        }
    }

    // MARK: Per-sample

    private func process(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        let st = s
        for i in 0..<n {
            var l: Float = 0, r: Float = 0
            for k in 0..<st.pointee.activeCount {
                let v = active[k]
                // chuỗi xung đơn mẫu (jitter ±3% chu kỳ) + hơi thở, chỉ đi qua bộ cộng hưởng
                frogs[v].phase += frogs[v].inc
                var x = frogs[v].noise.next() * 10
                if frogs[v].phase >= 1 {
                    frogs[v].phase -= 1
                    x += frogs[v].pulseAmp * (1 + 0.1 * st.pointee.rng.bipolar()) * frogs[v].amp
                    frogs[v].inc = frogs[v].pulseHz * (1 + 0.03 * st.pointee.rng.bipolar()) / sr
                }
                var y = frogs[v].bp1.process(x) + 0.45 * frogs[v].bp2.process(x)
                y = frogs[v].lp.process(y) * frogs[v].env.next() * frogs[v].gain
                l += y * frogs[v].panL
                r += y * frogs[v].panR
            }
            // nhái
            for q in 0..<FrogsEngine.treePool where trees[q].pulsePos >= 0 {
                let w = hann.at(Float(trees[q].pulsePos) / Float(trees[q].pulseLen))
                let y = trees[q].osc.next() * w * trees[q].amp
                l += y * trees[q].panL
                r += y * trees[q].panR
                trees[q].pulsePos += 1
                if trees[q].pulsePos >= trees[q].pulseLen { trees[q].pulsePos = -1 }
            }
            let (wl, wr) = room.process(l * outputGain, r * outputGain)
            let floor = st.pointee.floorLp.process(st.pointee.pink.next()) * floorGain
            st.pointee.index += 1
            left[i] = LifePeak.limit(wl + floor)
            right[i] = LifePeak.limit(wr + floor)
        }
    }
}
