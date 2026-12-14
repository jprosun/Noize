import Foundation

/// Engine "insects": dế (crickets), ve sầu (cicadas) và côn trùng đêm (night). Docs/04b mục 1.
///
/// - Dế: mỗi con "rích rích" 3–5 xung sine có cửa sổ Hann, nhịp riêng, cao độ riêng, hướng và khoảng cách riêng,
///   thỉnh thoảng nghỉ vài giây. Pha sine chạy liên tục qua các xung của một chirp.
/// - Ve: nhiễu trắng qua bandpass × AM rè (120–380 Hz) × bao hình đợt (lên, giữ có tremolo, tắt, nghỉ).
/// - Night: vài con dế trầm + những chập rè ngắn + một tiếng ri ri liên tục rất nhỏ (nhiễu dải 0,7·p × AM 50 Hz).
/// Sự kiện lập lịch bằng mốc mẫu tuyệt đối; mỗi mẫu chỉ duyệt các giọng đang trong xung.
public final class InsectsEngine: SoundGenerator {
    private static let variantNames = ["crickets", "cicadas", "night"]
    private static let cricketPool = 12
    private static let cicadaPool = 8
    private static let raspPool = 3

    private struct Cricket {
        var osc: SineOsc
        var lp = OnePole()
        var ratio: Float = 1
        var rate: Float = 2.2                 // chirp mỗi giây
        var pulsesTypical = 4
        var amp: Float = 0.5
        var far = false
        var panL: Float = 0.7, panR: Float = 0.7
        var waiting = false
        var wakeAt: Int64 = 0
        var pulsesLeft = 0
        var pulsePos = 0
        var pulseLen = 1
        var invPulse: Float = 1
        var chirpStart: Int64 = 0
        var restClock: Float = 40             // giây dế còn kêu trước khi nghỉ
        var pulsing = false
    }

    private struct Cicada {
        var bp = Biquad()
        var lastCenter: Float = 0
        var ratio: Float = 1
        var amHz: Float = 200
        var amC: Float = 1, amS: Float = 0, amCr: Float = 1, amSr: Float = 0
        var tremPhase: Float = 0, tremHz: Float = 5
        var amp: Float = 0.5
        var panL: Float = 0.7, panR: Float = 0.7
        var phase = 0                         // 0 nghỉ, 1 lên, 2 giữ, 3 tắt
        var phaseT: Float = 0
        var phaseLen: Float = 1
        var restLeft: Float = 1
        var gain = LifeRamp()
        var active = false
        var enabledAfterRest = true
        var riseFrac: Float = 0
    }

    private struct Rasp {
        var bp = Biquad()
        var panL: Float = 0.7, panR: Float = 0.7
        var waiting = true
        var wakeAt: Int64 = 0
        var burstLeft: Float = 0              // giây còn trong chập
        var pulsePos = 0
        var pulsing = false
        var burstRate: Float = 10
        var amp: Float = 0.5
    }

    private struct State {
        var rng: Rng
        var ctl = 0
        var tick = 0
        var index: Int64 = 0
        var nextWake: Int64 = 0
        var pulsingCount = 0
        var noise: WhiteNoise
        var sharedNoise: WhiteNoise
        var pulseNoise: WhiteNoise                // hơi rè trong mỗi xung dế (nhiễu dải quanh cao độ)
        var pulseBp = Biquad()
        var hissBp = Biquad()
        var pitch: Smoother
        var comp: Smoother
        var walk: RandomWalk
        var hissC: Float = 1, hissS: Float = 0, hissCr: Float = 1, hissSr: Float = 0
        var hissLevel = LifeRamp()
        var chirps = 0
        var bursts = 0
        var rest: Float = 0
    }

    private let sr: Float
    private let sampleRate: Double
    private let seed: UInt64
    private let variant: Int
    private let targets: UnsafeMutablePointer<Float>      // 0 density, 1 pitchHz
    private let crickets: UnsafeMutablePointer<Cricket>
    private let cicadas: UnsafeMutablePointer<Cicada>
    private let rasps: UnsafeMutablePointer<Rasp>
    private let pulsing: UnsafeMutablePointer<Int>
    private let hann: LifeTable
    private let hann5: LifeTable
    private let room: LifeRoom
    private let s: UnsafeMutablePointer<State>
    private let outputGain: Float

    /// Số chirp (dế) hoặc đợt (ve) hoặc chập rè (night) đã bắt đầu.
    var debugChirpCount: Int { s.pointee.chirps }
    var debugBurstCount: Int { s.pointee.bursts }
    var debugEventCount: Int { algo?.debugEventCount ?? (s.pointee.chirps + s.pointee.bursts) }

    /// Variant đã nâng độ thật (noize-sound-algo) chạy ở engine riêng; nil với các variant giữ nguyên.
    private let algo: AlgoDelegate?

    public init(config: GeneratorConfig) {
        sampleRate = config.sampleRate
        sr = Float(config.sampleRate)
        seed = config.seed
        let index = InsectsEngine.variantNames.firstIndex(of: config.variant) ?? 0
        variant = index
        algo = index == 1 ? CicadaEngine(config: config) : nil
        outputGain = [0.45, 9.5, 0.77][index]
        targets = .allocate(capacity: 2)
        targets[0] = LifeMath.clamp(config.value("density", 0.5), 0, 1)
        targets[1] = LifeMath.clamp(config.value("pitchHz", 4500), 2000, 8000)
        crickets = .allocate(capacity: InsectsEngine.cricketPool)
        cicadas = .allocate(capacity: InsectsEngine.cicadaPool)
        rasps = .allocate(capacity: InsectsEngine.raspPool)
        pulsing = .allocate(capacity: InsectsEngine.cricketPool + InsectsEngine.raspPool)
        hann = LifeTable(count: 1024) { x in 0.5 - 0.5 * cosf(2 * Float.pi * x) }
        hann5 = LifeTable(count: 256) { x in 0.5 - 0.5 * cosf(2 * Float.pi * x) }
        let roomSpec: (Float, Float, Float, Float) = index == 1 ? (0.5, 0.8, 0.6, 0.1) : (0.6, 1.2, 0.5, 0.15)
        room = LifeRoom(sampleRate: config.sampleRate, size: roomSpec.0, decayS: roomSpec.1, damping: roomSpec.2,
                        mix: roomSpec.3, lowCutHz: 800)
        s = .allocate(capacity: 1)
        s.initialize(to: InsectsEngine.makeState(seed: seed, sampleRate: sampleRate, targets: targets))
        crickets.initialize(repeating: Cricket(osc: SineOsc(sampleRate: config.sampleRate)), count: InsectsEngine.cricketPool)
        cicadas.initialize(repeating: Cicada(), count: InsectsEngine.cicadaPool)
        rasps.initialize(repeating: Rasp(), count: InsectsEngine.raspPool)
        pulsing.initialize(repeating: 0, count: InsectsEngine.cricketPool + InsectsEngine.raspPool)
        setupVoices()
    }

    deinit {
        s.deinitialize(count: 1)
        s.deallocate()
        crickets.deinitialize(count: InsectsEngine.cricketPool)
        crickets.deallocate()
        cicadas.deinitialize(count: InsectsEngine.cicadaPool)
        cicadas.deallocate()
        rasps.deinitialize(count: InsectsEngine.raspPool)
        rasps.deallocate()
        pulsing.deallocate()
        targets.deallocate()
    }

    public func setParameter(_ key: String, value: Float) {
        if let a = algo { a.setParameter(key, value: value); return }
        guard value.isFinite else { return }
        switch key {
        case "density": targets[0] = LifeMath.clamp(value, 0, 1)
        case "pitchHz": targets[1] = LifeMath.clamp(value, 2000, 8000)
        default: break
        }
    }

    public func reset() {
        if let a = algo { a.reset(); return }
        s.pointee = InsectsEngine.makeState(seed: seed, sampleRate: sampleRate, targets: targets)
        crickets.update(repeating: Cricket(osc: SineOsc(sampleRate: sampleRate)), count: InsectsEngine.cricketPool)
        cicadas.update(repeating: Cicada(), count: InsectsEngine.cicadaPool)
        rasps.update(repeating: Rasp(), count: InsectsEngine.raspPool)
        room.reset()
        setupVoices()
    }

    func debugSmoothed(_ key: String) -> Float {
        if let a = algo { return a.debugSmoothed(key) }
        switch key {
        case "pitchHz": return s.pointee.pitch.current
        case "density": return targets[0]
        default: return 0
        }
    }

    private static func makeState(seed: UInt64, sampleRate: Double, targets: UnsafeMutablePointer<Float>) -> State {
        let cr = sampleRate / Double(LifeConst.controlBlock)
        var st = State(
            rng: Rng(seed: Rng.derive(seed, 0)),
            noise: WhiteNoise(seed: Rng.derive(seed, 1)),
            sharedNoise: WhiteNoise(seed: Rng.derive(seed, 2)),
            pulseNoise: WhiteNoise(seed: Rng.derive(seed, 4)),
            pitch: Smoother(timeMs: 300, sampleRate: cr, initial: targets[1]),
            comp: Smoother(timeMs: 500, sampleRate: cr, initial: 1),
            walk: RandomWalk(seed: Rng.derive(seed, 3), sampleRate: cr, minPeriodS: 5, maxPeriodS: 15))
        st.hissC = 1
        return st
    }

    /// Khởi tạo thuộc tính cố định của từng con (theo seed con riêng) và lịch bắt đầu.
    private func setupVoices() {
        let st = s
        let density = targets[0]
        for i in 0..<InsectsEngine.cricketPool {
            var rng = Rng(seed: Rng.derive(seed, UInt64(100 + i)))
            var c = Cricket(osc: SineOsc(sampleRate: sampleRate, phase: rng.uniform()))
            c.ratio = variant == 0 ? rng.range(0.94, 1.06) : 1 + 0.03 * rng.bipolar()
            c.rate = variant == 2 ? rng.range(1.2, 2.0) : rng.range(1.6, 2.8)
            c.pulsesTypical = [3, 4, 5][Int(rng.uniform() * 3) % 3]
            let dist = rng.uniform()
            c.amp = 0.3 + 0.7 * powf(1 - dist, 1.5)
            c.far = dist > 0.6
            let g = Panner.gains(pan: rng.range(-0.8, 0.8))
            c.panL = g.left
            c.panR = g.right
            if c.far { c.lp.setLowpass(cutoffHz: 5000, sampleRate: sampleRate) }
            c.restClock = rng.range(20, 60)
            c.waiting = false
            crickets[i] = c
            st.pointee.rng = Rng(seed: Rng.derive(seed, 99))
        }
        for i in 0..<InsectsEngine.cicadaPool {
            var rng = Rng(seed: Rng.derive(seed, UInt64(200 + i)))
            var c = Cicada()
            c.ratio = rng.range(0.85, 1.15)
            c.amHz = rng.range(120, 380)
            let w = 2 * Double.pi * Double(c.amHz) / sampleRate
            c.amCr = Float(cos(w)); c.amSr = Float(sin(w))
            let phase = 2 * Float.pi * rng.uniform()
            c.amC = cosf(phase); c.amS = sinf(phase)
            c.tremHz = rng.range(4, 8)
            let dist = rng.uniform()
            c.amp = 0.3 + 0.7 * powf(1 - dist, 1.5)
            let g = Panner.gains(pan: rng.range(-0.8, 0.8))
            c.panL = g.left
            c.panR = g.right
            c.phase = 0
            c.restLeft = rng.range(0, 6)
            c.active = false
            cicadas[i] = c
        }
        for i in 0..<InsectsEngine.raspPool {
            var rng = Rng(seed: Rng.derive(seed, UInt64(300 + i)))
            var r = Rasp()
            let g = Panner.gains(pan: rng.range(-0.8, 0.8))
            r.panL = g.left
            r.panR = g.right
            r.amp = rng.range(0.5, 1.0)
            r.waiting = true
            r.wakeAt = Int64(rng.range(1, 12) * sr)
            rasps[i] = r
        }
        // dế: con nào trong số N đầu thì có lịch bắt đầu ngẫu nhiên 0–2 giây
        let n = cricketCount(density)
        for i in 0..<min(n, InsectsEngine.cricketPool) {
            crickets[i].waiting = true
            crickets[i].wakeAt = Int64(Double(st.pointee.rng.range(0, 2)) * sampleRate)
        }
        st.pointee.nextWake = 0
        st.pointee.pulsingCount = 0
    }

    private func cricketCount(_ density: Float) -> Int {
        switch variant {
        case 0: return 2 + Int((10 * density).rounded())
        case 2: return 1 + Int((3 * density).rounded())
        default: return 0
        }
    }

    private func cicadaCount(_ density: Float) -> Int { 1 + Int((7 * density).rounded()) }

    public func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        if let a = algo { a.render(left: left, right: right, frameCount: frameCount); return }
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

    // MARK: Control

    private func control() {
        let st = s
        let dt = Float(LifeConst.controlBlock) / sr
        let density = targets[0]
        let pitch = st.pointee.pitch.next(targets[1])
        let tick = st.pointee.tick
        st.pointee.tick = tick &+ 1
        let nTarget: Int
        var nRef: Float
        switch variant {
        case 0: nTarget = cricketCount(density); nRef = 7
        case 1: nTarget = cicadaCount(density); nRef = 6
        default: nTarget = cricketCount(density) + Int((3 * density).rounded()); nRef = 4
        }
        let comp = min(max(powf(nRef / Float(max(nTarget, 1)), 0.35), 0.6), 1.6)
        _ = st.pointee.comp.next(comp)

        switch variant {
        case 0, 2:
            controlCrickets(pitch: variant == 2 ? 0.85 * pitch : pitch, nTarget: cricketCount(density), dt: dt)
            if tick & 7 == 7 {
                st.pointee.pulseBp.setBandpass(variant == 2 ? 0.85 * pitch : pitch, q: 4, sampleRate: sampleRate)
            }
            if variant == 2 {
                controlRasps(pitch: pitch, tick: tick)
                // ri ri
                let wobble = LifeMath.db((2 * st.pointee.walk.next() - 1) * 3)
                let level = density >= 0.2 ? 0.08 * (0.3 + 0.7 * density) * wobble : 0
                st.pointee.hissLevel.set(level, over: LifeConst.controlBlock)
                if tick & 7 == 3 { st.pointee.hissBp.setBandpass(0.7 * pitch, q: 5, sampleRate: sampleRate) }
                let w = 2 * Float.pi * 50 / sr
                st.pointee.hissCr = cosf(w); st.pointee.hissSr = sinf(w)
            }
        default:
            controlCicadas(pitch: pitch, nTarget: cicadaCount(density), density: density, dt: dt, tick: tick)
        }
    }

    private func controlCrickets(pitch: Float, nTarget: Int, dt: Float) {
        let st = s
        // dế mới được bật (chỉ số < N) vào sau 0–2 giây; dế thừa tự về hưu sau chirp hiện tại
        for i in 0..<min(nTarget, InsectsEngine.cricketPool) where !crickets[i].waiting && !crickets[i].pulsing {
            crickets[i].waiting = true
            crickets[i].wakeAt = st.pointee.index + Int64(st.pointee.rng.range(0, 2) * sr)
            st.pointee.nextWake = min(st.pointee.nextWake, crickets[i].wakeAt)
        }
        // tần số trượt trong xung đang kêu
        for j in 0..<st.pointee.pulsingCount {
            let i = pulsing[j]
            if i < InsectsEngine.cricketPool {
                let x = Float(crickets[i].pulsePos) * crickets[i].invPulse
                crickets[i].osc.setFrequency(pitch * crickets[i].ratio * (1.01 - 0.02 * x))
            }
        }
    }

    /// Chập rè: tâm bandpass 1,3·p; đặt lại mỗi 8 khối (một con mỗi lần) cho rẻ.
    private func controlRasps(pitch: Float, tick: Int) {
        let i = tick & 7
        if i < InsectsEngine.raspPool {
            rasps[i].bp.setBandpass(1.3 * pitch, q: 3, sampleRate: sampleRate)
        }
    }

    private func controlCicadas(pitch: Float, nTarget: Int, density: Float, dt: Float, tick: Int) {
        let st = s
        let n = LifeConst.controlBlock
        for i in 0..<InsectsEngine.cicadaPool {
            if cicadas[i].phase == 0 {
                // nghỉ: tới lúc thì vào đợt mới nếu con này còn nằm trong số N
                cicadas[i].restLeft -= dt
                if cicadas[i].restLeft <= 0 && i < nTarget {
                    cicadas[i].phase = 1
                    cicadas[i].phaseT = 0
                    cicadas[i].phaseLen = st.pointee.rng.range(0.8, 2)
                    cicadas[i].active = true
                    st.pointee.bursts += 1
                } else if cicadas[i].restLeft <= 0 {
                    cicadas[i].restLeft = 1                // con thừa: chờ tiếp
                }
                cicadas[i].gain.set(0, over: n)
                continue
            }
            cicadas[i].phaseT += dt
            var level: Float = 0
            var riseAmount: Float = 0
            switch cicadas[i].phase {
            case 1:
                let e = min(cicadas[i].phaseT / cicadas[i].phaseLen, 1)
                level = e * e
                riseAmount = e
                if cicadas[i].phaseT >= cicadas[i].phaseLen {
                    cicadas[i].phase = 2
                    cicadas[i].phaseT = 0
                    cicadas[i].phaseLen = st.pointee.rng.range(3, 15)
                }
            case 2:
                level = 1
                cicadas[i].tremPhase += cicadas[i].tremHz * dt
                cicadas[i].tremPhase -= cicadas[i].tremPhase.rounded(.down)
                level -= 0.2 * (0.5 + 0.5 * sinf(2 * Float.pi * cicadas[i].tremPhase))
                riseAmount = 1
                if cicadas[i].phaseT >= cicadas[i].phaseLen {
                    cicadas[i].phase = 3
                    cicadas[i].phaseT = 0
                    cicadas[i].phaseLen = st.pointee.rng.range(1, 3)
                }
            default:
                let tau = cicadas[i].phaseLen / 4.6            // tắt theo hàm mũ
                level = expf(-cicadas[i].phaseT / tau)
                riseAmount = 1
                if cicadas[i].phaseT >= cicadas[i].phaseLen {
                    cicadas[i].phase = 0
                    cicadas[i].active = false
                    cicadas[i].restLeft = st.pointee.rng.range(2, 15) * max(1.5 - density, 0.2)
                    level = 0
                }
            }
            cicadas[i].gain.set(level * cicadas[i].amp, over: n)
            // tâm bandpass tăng 5% trong pha lên; so le theo chỉ số, chỉ đặt lại khi đổi đáng kể
            if tick & 7 == i & 7 {
                let center = pitch * cicadas[i].ratio * (1 + 0.05 * riseAmount)
                if abs(center - cicadas[i].lastCenter) > 0.002 * center {
                    cicadas[i].bp.setBandpass(center, q: 5, sampleRate: sampleRate)
                    cicadas[i].lastCenter = center
                }
            }
        }
    }

    // MARK: Chirp scheduling (dế)

    private func startChirp(_ i: Int) {
        let st = s
        let k = min(max(crickets[i].pulsesTypical + Int(st.pointee.rng.range(-1, 2)), 3), 5)
        crickets[i].pulsesLeft = k
        crickets[i].chirpStart = st.pointee.index
        st.pointee.chirps += 1
        startPulse(i)
    }

    private func startPulse(_ i: Int) {
        let st = s
        let len = 0.018 * (1 + 0.1 * st.pointee.rng.bipolar())
        crickets[i].pulseLen = max(Int(len * sr), 2)
        crickets[i].invPulse = 1 / Float(crickets[i].pulseLen)
        crickets[i].pulsePos = 0
        crickets[i].pulsing = true
        crickets[i].waiting = false
        let pitch = st.pointee.pitch.current * (variant == 2 ? 0.85 : 1)
        crickets[i].osc.setFrequency(pitch * crickets[i].ratio * 1.01)
        pulsing[st.pointee.pulsingCount] = i
        st.pointee.pulsingCount += 1
    }

    /// Xung kết thúc: nghỉ 14 ms rồi xung kế, hoặc xong chirp thì hẹn chirp sau (hoặc về hưu nếu chỉ số ≥ N).
    private func endPulse(_ i: Int, position j: Int) {
        let st = s
        crickets[i].pulsing = false
        st.pointee.pulsingCount -= 1
        pulsing[j] = pulsing[st.pointee.pulsingCount]
        crickets[i].pulsesLeft -= 1
        if crickets[i].pulsesLeft > 0 {
            crickets[i].waiting = true
            crickets[i].wakeAt = st.pointee.index + Int64(0.014 * sr)
        } else {
            let n = cricketCount(targets[0])
            if i >= n {
                crickets[i].waiting = false             // về hưu
                return
            }
            var interval = (1 / crickets[i].rate) * (1 + 0.08 * st.pointee.rng.bipolar())
            crickets[i].restClock -= interval
            if crickets[i].restClock <= 0 {
                interval += st.pointee.rng.range(2, 8)
                crickets[i].restClock = st.pointee.rng.range(20, 60)
            }
            crickets[i].waiting = true
            crickets[i].wakeAt = crickets[i].chirpStart + Int64(interval * sr)
            if crickets[i].wakeAt <= st.pointee.index { crickets[i].wakeAt = st.pointee.index + 1 }
        }
        st.pointee.nextWake = min(st.pointee.nextWake, crickets[i].waiting ? crickets[i].wakeAt : Int64.max)
    }

    private func serviceWake() {
        let st = s
        var next = Int64.max
        for i in 0..<InsectsEngine.cricketPool where crickets[i].waiting {
            if crickets[i].wakeAt <= st.pointee.index {
                if crickets[i].pulsesLeft > 0 { startPulse(i) } else { startChirp(i) }
            } else {
                next = min(next, crickets[i].wakeAt)
            }
        }
        for i in 0..<InsectsEngine.raspPool where rasps[i].waiting {
            if rasps[i].wakeAt <= st.pointee.index {
                // bắt đầu một chập rè 2–4 giây, 8–12 xung mỗi giây
                rasps[i].waiting = false
                rasps[i].burstLeft = st.pointee.rng.range(2, 4)
                rasps[i].burstRate = st.pointee.rng.range(8, 12)
                rasps[i].pulsePos = -Int(sr / rasps[i].burstRate)          // xung đầu sau một khoảng
                rasps[i].pulsing = false
                st.pointee.bursts += 1
            } else {
                next = min(next, rasps[i].wakeAt)
            }
        }
        st.pointee.nextWake = next
    }

    // MARK: Per-sample

    private func process(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        let st = s
        let gc = st.pointee.comp.current
        let rampDensity = targets[0]
        let rasping = variant == 2
        let raspCount = variant == 2 ? Int((3 * rampDensity).rounded()) : 0
        for i in 0..<n {
            if st.pointee.index >= st.pointee.nextWake { serviceWake() }
            var l: Float = 0, r: Float = 0
            switch variant {
            case 1:
                let x = st.pointee.sharedNoise.next()
                for v in 0..<InsectsEngine.cicadaPool where cicadas[v].active {
                    let c = cicadas[v].amC, sn = cicadas[v].amS
                    cicadas[v].amC = c * cicadas[v].amCr - sn * cicadas[v].amSr
                    cicadas[v].amS = c * cicadas[v].amSr + sn * cicadas[v].amCr
                    let am = sn > 0 ? sn * sn : 0
                    let y = cicadas[v].bp.process(x) * am * cicadas[v].gain.next()
                    l += y * cicadas[v].panL
                    r += y * cicadas[v].panR
                }
            default:
                var j = 0
                // hơi rè của xung: nhiễu dải quanh cao độ, mức ~35% biên độ sine; chỉ tính khi có xung
                let rasp = st.pointee.pulsingCount > 0 ? 15 * 0.35 * st.pointee.pulseBp.process(st.pointee.pulseNoise.next()) : 0
                while j < st.pointee.pulsingCount {
                    let v = pulsing[j]
                    let pos = crickets[v].pulsePos
                    let w = hann.at(Float(pos) * crickets[v].invPulse)
                    var y = (crickets[v].osc.next() + rasp) * w * crickets[v].amp
                    if crickets[v].far { y = crickets[v].lp.process(y) }
                    l += y * crickets[v].panL
                    r += y * crickets[v].panR
                    crickets[v].pulsePos = pos + 1
                    if pos + 1 >= crickets[v].pulseLen {
                        endPulse(v, position: j)
                    } else {
                        j += 1
                    }
                }
                if rasping {
                    // chập rè: xung nhiễu 5 ms có cửa sổ Hann qua bandpass
                    for q in 0..<min(raspCount, InsectsEngine.raspPool) where !rasps[q].waiting {
                        let period = max(Int(sr / rasps[q].burstRate), 1)
                        if rasps[q].pulsePos >= 0 && rasps[q].pulsePos < Int(0.005 * sr) {
                            let w = hann5.at(Float(rasps[q].pulsePos) / (0.005 * sr))
                            let y = rasps[q].bp.process(st.pointee.noise.next() * w) * rasps[q].amp * 2.5
                            l += y * rasps[q].panL
                            r += y * rasps[q].panR
                        } else {
                            _ = rasps[q].bp.process(0)
                        }
                        rasps[q].pulsePos += 1
                        if rasps[q].pulsePos >= period { rasps[q].pulsePos = 0 }
                        rasps[q].burstLeft -= 1 / sr
                        if rasps[q].burstLeft <= 0 {
                            rasps[q].waiting = true
                            rasps[q].wakeAt = st.pointee.index + Int64(st.pointee.rng.range(6, 20) * sr)
                            st.pointee.nextWake = min(st.pointee.nextWake, rasps[q].wakeAt)
                        }
                    }
                    // ri ri liên tục: sine × (0,5 + 0,5·sin 2π·50t)²
                    let hc = st.pointee.hissC, hs = st.pointee.hissS
                    st.pointee.hissC = hc * st.pointee.hissCr - hs * st.pointee.hissSr
                    st.pointee.hissS = hc * st.pointee.hissSr + hs * st.pointee.hissCr
                    let a = 0.5 + 0.5 * hs
                    let y = st.pointee.hissBp.process(st.pointee.noise.next()) * 52 * a * a * st.pointee.hissLevel.next()
                    l += y
                    r += y
                }
            }
            st.pointee.index += 1
            let (wl, wr) = room.process(l * gc * outputGain, r * gc * outputGain)
            left[i] = LifePeak.limit(wl)
            right[i] = LifePeak.limit(wr)
        }
        // chuẩn hóa lại bộ quay AM
        if variant == 1 {
            for v in 0..<InsectsEngine.cicadaPool {
                let c = cicadas[v].amC, sn = cicadas[v].amS
                let k = 1.5 - 0.5 * (c * c + sn * sn)
                cicadas[v].amC = c * k
                cicadas[v].amS = sn * k
            }
        } else if variant == 2 {
            let c = st.pointee.hissC, sn = st.pointee.hissS
            let k = 1.5 - 0.5 * (c * c + sn * sn)
            st.pointee.hissC = c * k
            st.pointee.hissS = sn * k
        }
    }
}
