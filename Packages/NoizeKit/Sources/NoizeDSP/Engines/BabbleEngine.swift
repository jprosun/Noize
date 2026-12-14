import Foundation
import simd

/// Engine "babble": tiếng người nói không thành chữ. cafe (quán cà phê), library (thì thầm khẽ), crowd (đám đông xa)
/// (docs/04b mục 10, nâng độ thật ở noize-sound-algo). Mỗi người là một giọng riêng: nguồn thanh hầu răng cưa ở cao độ
/// riêng (nam 95–140 Hz, nữ 175–240 Hz; câu hạ giọng dần, âm tiết nhấn nhô lên, rung nhẹ) lẫn chút hơi, qua ba formant
/// riêng trượt giữa các nguyên âm thật (Peterson–Barney). Âm tiết 4–5 mỗi giây, có phụ âm đầu: tắc (lặng rồi bật hơi),
/// xát (chỉ có hơi, có khi xì), mũi, hoặc nguyên âm trơn; câu 3–12 âm tiết, cuối câu kéo dài, hạ giọng (đôi khi hỏi lên).
/// Người nói theo cặp, nhường lượt, đôi khi nói chồng. library thì thầm: chỉ có hơi qua formant, nặng phần cao.
/// Giọng chạy trong hai nhóm SIMD8 (tối đa 16 giọng); đông hơn thì thêm nền rì rầm lọc dải. Phòng: LifeRoom; cafe có
/// ly tách và thìa khuấy, library có lật trang.
public final class BabbleEngine: SoundGenerator {
    private static let variantNames = ["cafe", "library", "crowd"]
    private static let voicePool = 16
    private static let vowelCount = 10
    /// F1, F2, F3 (Hz) của mười nguyên âm, giọng nam (Peterson & Barney 1952).
    private static let vowels: [Float] = [270, 2290, 3010, 390, 1990, 2550, 530, 1840, 2480, 660, 1720, 2410,
                                          730, 1090, 2440, 570, 840, 2410, 440, 1020, 2240, 300, 870, 2240,
                                          640, 1190, 2390, 490, 1350, 1690]

    private struct Voice {
        var dormant = true
        var retiring = false
        var join: Float = 0
        var joinTarget: Float = 0
        var pauseLeft: Float = 1                  // đang chờ (giây); infinity = chờ được nhường lượt
        var speaking = false
        var turnLeft: Float = 0
        var turnLen: Float = 3
        var phraseLeft = 0
        var phraseLen = 1
        var phrasesInTurn = 0
        var question = false
        var seg = 0                               // 0 nghỉ, 1 tắc, 2 bật hơi, 3 xát, 4 mũi, 5 nguyên âm, 6 đuôi
        var segLeft: Float = 0
        var segLen: Float = 0
        var sibilant = false
        var stress: Float = 1
        var amp: Float = 1
        var accent: Float = 0
        var accentTarget: Float = 0
        var decl: Float = 1
        var declStep: Float = 0
        var jit: Float = 0
        var f0Base: Float = 120
        var f0: Float = 120
        var kv: Float = 1
        var f1: Float = 500, f2: Float = 1500, f3: Float = 2500
        var t1: Float = 500, t2: Float = 1500, t3: Float = 2500
        var gain: Float = 0.7
        var dist: Float = 0.5
    }

    /// Tám giọng trong một làn SIMD, chạy ở nửa tần số lấy mẫu: nguồn, hai formant (cực phức), pan.
    private struct Group {
        var phase = SIMD8<UInt32>()
        var inc = SIMD8<UInt32>(repeating: 21_474_836)
        var noise = SIMD8<UInt32>(repeating: 1)
        var nLP = SIMD8<Float>()
        var vAmp = SIMD8<Float>(), vStep = SIMD8<Float>()
        var nAmp = SIMD8<Float>(), nStep = SIMD8<Float>()
        var sAmp = SIMD8<Float>(), sStep = SIMD8<Float>()
        var r1 = SIMD8<Float>(), i1 = SIMD8<Float>(), p1r = SIMD8<Float>(), p1i = SIMD8<Float>()
        var r2 = SIMD8<Float>(), i2 = SIMD8<Float>(), p2r = SIMD8<Float>(), p2i = SIMD8<Float>()
        var g2 = SIMD8<Float>(repeating: 0.55)
        var gl = SIMD8<Float>(), gr = SIMD8<Float>()
        var d1: Float = 0, d2: Float = 0
    }

    private struct State {
        var rng: Rng
        var ctl = 0
        var tick = 0
        var people: Smoother
        var bedNoise: AlgoKit.Pink2
        var bedA = AlgoKit.Biquad2()
        var bedB = AlgoKit.Biquad2()
        var bedDriftA: FlickerDrift
        var bedDriftB: FlickerDrift
        var bedGainA = AlgoKit.Ramp()
        var bedGainB = AlgoKit.Ramp()
        var hp = AlgoKit.OnePole2()
        var crowdLP = AlgoKit.Biquad2()
        var white: WhiteNoise
        var pageBp = Biquad()
        var pageLeft: Float = 0, pageLen: Float = 0.4, pageIn: Float = 30
        var pageAmp: Float = 0
        var clinkIn: Float = 2
        var stirLeft = 0
        var stirIn: Float = 0
        var clinks = 0
        var bedActive = false
        var parity = 0
        var prevV = SIMD2<Float>()
        var curV = SIMD2<Float>()
        var presence = AlgoKit.Biquad2()
    }

    private let sr: Float
    private let sampleRate: Double
    private let seed: UInt64
    private let variant: Int
    private let targets: UnsafeMutablePointer<Float>      // 0 people
    private let voices: UnsafeMutablePointer<Voice>
    private let groups: UnsafeMutablePointer<Group>
    private let table: UnsafeMutablePointer<Float>
    private let radius: (Float, Float)
    private let half: Float
    private let room: LifeRoom
    private let clinkBank: PartialBank
    private let s: UnsafeMutablePointer<State>
    private let outputGain: Float
    private let maxVoices: Int
    private let activeGroups: Int
    private let voiceScale: Float                 // đám đông xa: giọng riêng nhỏ hơn, nền đông là chính
    private let bedScale: Float

    /// Số tiếng ly tách đã phát (thìa khuấy tính từng tiếng nhỏ).
    var debugClinkCount: Int { s.pointee.clinks }
    var debugEventCount: Int { s.pointee.clinks }

    public init(config: GeneratorConfig) {
        sampleRate = config.sampleRate
        sr = Float(config.sampleRate)
        seed = config.seed
        let index = BabbleEngine.variantNames.firstIndex(of: config.variant) ?? 0
        variant = index
        outputGain = [1.93, 4.93, 3.2][index]
        maxVoices = [12, 6, 8][index]
        activeGroups = (maxVoices + 7) / 8
        voiceScale = index == 2 ? 0.42 : 1
        bedScale = index == 2 ? 2.7 : 1
        targets = .allocate(capacity: 1)
        targets[0] = LifeMath.clamp(config.value("people", [12, 4, 30][index]), 1, 30)
        voices = .allocate(capacity: BabbleEngine.voicePool)
        voices.initialize(repeating: Voice(), count: BabbleEngine.voicePool)
        groups = .allocate(capacity: 2)
        groups.initialize(repeating: Group(), count: 2)
        table = .allocate(capacity: 3 * BabbleEngine.vowelCount)
        for k in 0..<(3 * BabbleEngine.vowelCount) { table[k] = BabbleEngine.vowels[k] }
        half = Float(config.sampleRate) * 0.5
        radius = (expf(-Float.pi * 90 / half), expf(-Float.pi * 130 / half))
        let r: (Float, Float, Float, Float) = [(0.5, 0.8, 0.5, 0.22), (0.7, 1.5, 0.6, 0.25), (0.85, 1.8, 0.5, 0.3)][index]
        room = LifeRoom(sampleRate: config.sampleRate, size: r.0, decayS: r.1, damping: r.2, mix: r.3, lowCutHz: 120)
        clinkBank = PartialBank(capacity: 32, sampleRate: config.sampleRate)
        s = .allocate(capacity: 1)
        s.initialize(to: BabbleEngine.makeState(seed: seed, sampleRate: sampleRate, variant: index, targets: targets))
        setupVoices()
    }

    deinit {
        s.deinitialize(count: 1)
        s.deallocate()
        voices.deinitialize(count: BabbleEngine.voicePool)
        voices.deallocate()
        groups.deinitialize(count: 2)
        groups.deallocate()
        table.deallocate()
        targets.deallocate()
    }

    public func setParameter(_ key: String, value: Float) {
        guard value.isFinite else { return }
        if key == "people" { targets[0] = LifeMath.clamp(value, 1, 30) }
    }

    public func reset() {
        s.pointee = BabbleEngine.makeState(seed: seed, sampleRate: sampleRate, variant: variant, targets: targets)
        for i in 0..<BabbleEngine.voicePool { voices[i] = Voice() }
        groups[0] = Group()
        groups[1] = Group()
        room.reset()
        clinkBank.reset()
        setupVoices()
    }

    func debugSmoothed(_ key: String) -> Float { key == "people" ? s.pointee.people.current : 0 }

    private static func makeState(seed: UInt64, sampleRate: Double, variant: Int, targets: UnsafeMutablePointer<Float>) -> State {
        let cr = sampleRate / Double(LifeConst.controlBlock)
        let tick = Float(cr)
        var st = State(rng: Rng(seed: Rng.derive(seed, 0)),
                       people: Smoother(timeMs: 1500, sampleRate: cr, initial: targets[0]),
                       bedNoise: AlgoKit.Pink2(seed: Rng.derive(seed, 1)),
                       bedDriftA: FlickerDrift(seed: Rng.derive(seed, 3), tickRate: tick, shortestPeriodS: 1.5, octaves: 3),
                       bedDriftB: FlickerDrift(seed: Rng.derive(seed, 4), tickRate: tick, shortestPeriodS: 1.8, octaves: 3),
                       white: WhiteNoise(seed: Rng.derive(seed, 2)))
        // nền, đỉnh F3 và lọc đám đông chạy cùng giọng ở nửa tần số lấy mẫu
        let halfRate = sampleRate * 0.5
        st.bedA.setBandpass(520, q: 0.9, sampleRate: halfRate)
        st.bedB.setBandpass(1450, q: 0.9, sampleRate: halfRate)
        st.hp.setCutoff(variant == 1 ? 500 : 140, sampleRate: sampleRate)
        st.crowdLP.setLowpass(2600, q: 0.707, sampleRate: halfRate)
        // F3 gần như cố định giữa các nguyên âm: một đỉnh chung thay cho formant thứ ba của từng giọng.
        st.presence.setPeak(variant == 1 ? 3000 : 2600, q: 1.1, gainDb: variant == 1 ? 9 : 5, sampleRate: halfRate)
        st.clinkIn = st.rng.range(1, 4)
        st.pageIn = st.rng.range(10, 40)
        return st
    }

    private func setupVoices() {
        let whisper = variant == 1
        for i in 0..<BabbleEngine.voicePool {
            var rng = Rng(seed: Rng.derive(seed, UInt64(100 + i)))
            var v = Voice()
            let female = rng.chance(0.5)
            v.kv = female ? rng.range(1.12, 1.22) : rng.range(0.95, 1.05)
            v.f0Base = female ? rng.range(175, 240) : rng.range(95, 140)
            v.f0 = v.f0Base
            switch variant {
            case 0:
                v.dist = rng.uniform()
                v.gain = 0.3 + 0.7 * (1 - v.dist)
            case 2:
                v.dist = rng.range(0.5, 1)
                v.gain = 0.3 + 0.7 * (1 - v.dist)
            default:
                v.dist = 0.3
                v.gain = rng.range(0.4, 0.8)
            }
            v.pauseLeft = rng.range(0.3, 3)
            let (gl, gr) = FastMath.pan(rng.range(-0.9, 0.9))
            let g = i >> 3, l = i & 7
            groups[g].gl[l] = gl
            groups[g].gr[l] = gr
            groups[g].g2[l] = whisper ? 1.6 : 0.55 * (1 - 0.45 * v.dist)
            groups[g].noise[l] = UInt32(truncatingIfNeeded: rng.next() >> 17) | 1
            groups[g].phase[l] = UInt32(truncatingIfNeeded: rng.next() >> 32)
            voices[i] = v
        }
        for g in 0..<2 {
            groups[g].d1 = 1 - radius.0
            groups[g].d2 = 1 - radius.1
        }
        let n = peopleCount(targets[0])
        for i in 0..<n {
            voices[i].dormant = false
            voices[i].joinTarget = 1
            voices[i].join = 1                    // lúc bắt đầu: có mặt ngay
            voices[i].pauseLeft = s.pointee.rng.range(0, 3)
        }
    }

    private func peopleCount(_ people: Float) -> Int { min(Int(people.rounded()), maxVoices) }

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

    // MARK: Lượt nói

    private func startTurn(_ v: inout Voice) {
        v.speaking = true
        v.turnLen = s.pointee.rng.range(1.5, 6)
        v.turnLeft = v.turnLen
        v.seg = 0
        v.segLeft = 0
        v.phraseLeft = 0
        v.phrasesInTurn = 0
        v.pauseLeft = 0
    }

    private func partnerIndex(_ i: Int) -> Int? {
        let p = i ^ 1
        guard p < maxVoices, !voices[p].dormant, !voices[p].retiring else { return nil }
        return p
    }

    private func endTurn(_ i: Int, _ v: inout Voice) {
        let st = s
        v.speaking = false
        v.seg = 0
        if v.retiring {
            v.dormant = true
            v.joinTarget = 0
            v.retiring = false
            return
        }
        if let p = partnerIndex(i) {
            if st.pointee.rng.chance(0.7) {
                v.pauseLeft = Float.infinity                                 // nhường lượt
                if !voices[p].speaking { voices[p].pauseLeft = st.pointee.rng.range(0.1, 0.5) }
            } else {
                v.pauseLeft = st.pointee.rng.range(0.3, 1)                   // nói tiếp sau khi nghỉ
            }
            if st.pointee.rng.chance(0.15) && !voices[p].speaking {
                voices[p].pauseLeft = st.pointee.rng.range(0.2, 1)           // hai người nói chồng lên nhau
            }
        } else {
            v.pauseLeft = st.pointee.rng.range(1.5, 5)                        // giọng lẻ nói một mình, nghỉ dài hơn
        }
    }

    private func startPhrase(_ v: inout Voice) {
        let st = s
        v.phraseLen = 3 + Int(st.pointee.rng.uniform() * 10)
        v.phraseLeft = v.phraseLen
        v.decl = st.pointee.rng.range(1.06, 1.16)
        v.declStep = (v.decl - st.pointee.rng.range(0.84, 0.92)) / Float(v.phraseLen)
        v.question = st.pointee.rng.chance(0.1)
    }

    private func startVowel(_ v: inout Voice) {
        let st = s
        let k = min(Int(st.pointee.rng.uniform() * Float(BabbleEngine.vowelCount)), BabbleEngine.vowelCount - 1)
        v.t1 = table[3 * k] * v.kv * st.pointee.rng.range(0.95, 1.05)
        v.t2 = table[3 * k + 1] * v.kv * st.pointee.rng.range(0.95, 1.05)
        v.t3 = table[3 * k + 2] * v.kv * st.pointee.rng.range(0.97, 1.03)
        let last = v.phraseLeft <= 1
        let stressed = st.pointee.rng.chance(0.35)
        v.stress = stressed ? 1.2 : st.pointee.rng.range(0.75, 0.95)
        v.amp = st.pointee.rng.range(0.8, 1)
        v.accentTarget = stressed ? st.pointee.rng.range(0.08, 0.2) : st.pointee.rng.range(-0.02, 0.03)
        if last { v.accentTarget = v.question ? 0.25 : -0.06 }
        v.seg = 5
        v.segLen = st.pointee.rng.range(0.07, 0.18) * (last ? 1.5 : 1)
        v.segLeft = v.segLen
    }

    /// Sang đoạn kế của âm tiết; có thể kết thúc lượt nói.
    private func advance(_ i: Int, _ v: inout Voice) {
        let st = s
        switch v.seg {
        case 0:
            if v.turnLeft <= 0 {
                endTurn(i, &v)
                return
            }
            if v.phraseLeft <= 0 {
                startPhrase(&v)
                v.phrasesInTurn += 1
                if v.phrasesInTurn > 1 {
                    v.seg = 0
                    v.segLen = st.pointee.rng.range(0.25, 0.7)              // nghỉ lấy hơi giữa hai câu
                    v.segLeft = v.segLen
                    return
                }
            }
            let r = st.pointee.rng.uniform()
            if r < 0.3 {
                v.seg = 1
                v.segLen = st.pointee.rng.range(0.015, 0.03)
            } else if r < 0.55 {
                v.seg = 3
                v.segLen = st.pointee.rng.range(0.04, 0.09)
                v.sibilant = st.pointee.rng.chance(0.4)
            } else if r < 0.68 {
                v.seg = 4
                v.segLen = st.pointee.rng.range(0.035, 0.06)
                v.t1 = 260 * v.kv
                v.t2 = 1050 * v.kv
                v.t3 = 2300 * v.kv
            } else {
                startVowel(&v)
                return
            }
            v.segLeft = v.segLen
        case 1:
            v.seg = 2
            v.segLen = st.pointee.rng.range(0.008, 0.016)
            v.segLeft = v.segLen
        case 2, 3, 4:
            startVowel(&v)
        case 5:
            v.seg = 6
            v.segLen = st.pointee.rng.range(0, 0.05)
            v.segLeft = v.segLen
            if v.phraseLeft > 1 { v.accentTarget = 0 }
        default:
            v.phraseLeft -= 1
            v.decl -= v.declStep
            v.seg = 0
            v.segLen = 0
            v.segLeft = 0
        }
    }

    // MARK: Điều khiển

    private func control() {
        let st = s
        let dt = Float(LifeConst.controlBlock) / sr
        let people = st.pointee.people.next(targets[0])
        let wanted = peopleCount(targets[0])
        st.pointee.tick &+= 1
        for i in 0..<maxVoices { voiceControl(i, wanted: wanted, dt: dt) }
        // nền đông: người vượt số giọng riêng thành rì rầm hai dải trôi chậm
        let extra = max(people - Float(maxVoices), 0)
        let bed = variant == 1 ? 0 : 0.05 * sqrtf(extra) * bedScale
        let da = st.pointee.bedDriftA.next(), db = st.pointee.bedDriftB.next()
        st.pointee.bedGainA.aim(bed * (1 + 0.25 * da))
        st.pointee.bedGainB.aim(bed * 0.7 * (1 + 0.25 * db))
        st.pointee.bedActive = bed > 0 || abs(st.pointee.bedGainA.value) > 1e-7 || abs(st.pointee.bedGainB.value) > 1e-7
        events(dt: dt, people: people)
    }

    private func voiceControl(_ i: Int, wanted: Int, dt: Float) {
        let st = s
        var v = voices[i]
        // vào / ra theo số người
        if i < wanted {
            if v.dormant {
                v.dormant = false
                v.retiring = false
                v.joinTarget = 1
                v.pauseLeft = st.pointee.rng.range(0, 2)                     // vào sau 0–2 giây
            } else {
                v.retiring = false
                v.joinTarget = 1
            }
        } else if !v.dormant {
            v.retiring = true                                                // nói hết câu rồi về hưu
            if !v.speaking { v.dormant = true; v.retiring = false; v.joinTarget = 0 }
        }
        let rate: Float = v.joinTarget > v.join ? dt / 1.5 : dt / 0.5
        if v.join < v.joinTarget { v.join = min(v.join + rate, v.joinTarget) } else if v.join > v.joinTarget { v.join = max(v.join - rate, v.joinTarget) }
        var vEnv: Float = 0, nEnv: Float = 0, sEnv: Float = 0
        if !(v.dormant && v.join <= 0) {
            if v.pauseLeft == Float.infinity && partnerIndex(i) == nil { v.pauseLeft = st.pointee.rng.range(1, 4) }
            if !v.speaking {
                v.pauseLeft -= dt
                if v.pauseLeft <= 0 && !v.dormant && !v.retiring { startTurn(&v) }
            }
            if v.speaking {
                v.turnLeft -= dt
                v.segLeft -= dt
                if v.segLeft <= 0 { advance(i, &v) }
                if v.speaking {
                    let t = v.segLen - v.segLeft
                    switch v.seg {
                    case 2: nEnv = 0.55
                    case 3:
                        nEnv = v.sibilant ? 0.1 : 0.3
                        sEnv = v.sibilant ? 0.12 : 0.02
                    case 4: vEnv = 0.3
                    case 5:
                        let e = min(1, t / 0.025) * min(1, max(v.segLeft, 0) / 0.045)
                        vEnv = e * v.stress
                        nEnv = 0.03 * vEnv
                    default: break
                    }
                    vEnv *= v.amp
                    nEnv *= v.amp
                    sEnv *= v.amp
                    // cuối lượt giọng nhỏ dần 30%
                    if v.turnLeft < 0.3 * v.turnLen {
                        let fade = 0.7 + 0.3 * max(v.turnLeft, 0) / (0.3 * v.turnLen)
                        vEnv *= fade
                        nEnv *= fade
                        sEnv *= fade
                    }
                }
            }
        }
        if variant == 1 {
            nEnv += 0.85 * vEnv
            vEnv = 0
            sEnv *= 3
        }
        // cao độ: hạ dần theo câu, nhấn ở âm tiết mạnh, rung rất nhẹ
        v.accent += (v.accentTarget - v.accent) * 0.04
        v.jit = 0.95 * v.jit + 0.05 * (st.pointee.rng.uniform() * 2 - 1)
        v.f0 += (v.f0Base * v.decl - v.f0) * 0.05
        let f0 = v.f0 * (1 + v.accent) * (1 + 0.06 * v.jit)
        // formant trượt (đồng cấu âm ~35 ms)
        v.f1 += (v.t1 - v.f1) * 0.02
        v.f2 += (v.t2 - v.f2) * 0.02
        v.f3 += (v.t3 - v.f3) * 0.02
        let a = v.gain * v.join * voiceScale
        let g = i >> 3, l = i & 7
        let k = 2 / Float(LifeConst.controlBlock)
        let grp = groups + g
        grp.pointee.vStep[l] = (vEnv * a - grp.pointee.vAmp[l]) * k
        grp.pointee.nStep[l] = (nEnv * a - grp.pointee.nAmp[l]) * k
        grp.pointee.sStep[l] = (sEnv * a - grp.pointee.sAmp[l]) * k
        grp.pointee.inc[l] = UInt32(min(f0 / half, 0.49) * 4_294_967_296)
        let w = 2 * Float.pi / half
        let (c1, s1) = FastMath.unitRotor(v.f1 * w)
        let (c2, s2) = FastMath.unitRotor(v.f2 * w)
        grp.pointee.p1r[l] = radius.0 * c1
        grp.pointee.p1i[l] = radius.0 * s1
        grp.pointee.p2r[l] = radius.1 * c2
        grp.pointee.p2i[l] = radius.1 * s2
        voices[i] = v
    }

    private func events(dt: Float, people: Float) {
        let st = s
        if variant == 0 {
            // ly tách: tần suất 0,1 + 0,2·people/30 lần mỗi giây; xác suất 0,2 là thìa khuấy (3–6 tiếng nhỏ)
            st.pointee.clinkIn -= dt
            if st.pointee.clinkIn <= 0 {
                let rate = 0.1 + 0.2 * people / 30
                st.pointee.clinkIn = st.pointee.rng.exponential(mean: 1 / rate)
                if st.pointee.rng.chance(0.2) {
                    st.pointee.stirLeft = 3 + Int(st.pointee.rng.range(0, 4))
                    st.pointee.stirIn = 0
                } else {
                    clink(velocity: st.pointee.rng.range(0.2, 0.5))
                }
            }
            if st.pointee.stirLeft > 0 {
                st.pointee.stirIn -= dt
                if st.pointee.stirIn <= 0 {
                    clink(velocity: st.pointee.rng.range(0.1, 0.2))
                    st.pointee.stirLeft -= 1
                    st.pointee.stirIn = st.pointee.rng.range(0.12, 0.18)
                }
            }
        } else if variant == 1 {
            // lật trang: nhiễu trắng qua bandpass quét 2 → 5 kHz trong 0,3–0,6 s, bao hình sin², mức 0,3
            if st.pointee.pageLeft > 0 {
                st.pointee.pageLeft -= dt
                let x = 1 - max(st.pointee.pageLeft, 0) / st.pointee.pageLen
                let center = 2000 * powf(2.5, x)
                if st.pointee.tick & 1 == 0 { st.pointee.pageBp.setBandpass(center, q: 1.5, sampleRate: sampleRate) }
                let e = sinf(Float.pi * min(x, 1))
                st.pointee.pageAmp = e * e * 0.3
                if st.pointee.pageLeft <= 0 { st.pointee.pageAmp = 0; st.pointee.pageIn = st.pointee.rng.range(20, 60) }
            } else {
                st.pointee.pageIn -= dt
                if st.pointee.pageIn <= 0 {
                    st.pointee.pageLen = st.pointee.rng.range(0.3, 0.6)
                    st.pointee.pageLeft = st.pointee.pageLen
                }
            }
        }
    }

    private func clink(velocity: Float) {
        let st = s
        let r = st.pointee.rng.range(0.9, 1.1)
        let pan = st.pointee.rng.range(-0.7, 0.7)
        clinkBank.addPartial(frequencyHz: 1800 * r, amplitude: 0.5 * velocity, decayS: 0.4, beatHz: 0, pan: pan)
        clinkBank.addPartial(frequencyHz: 3900 * r, amplitude: 0.3 * velocity, decayS: 0.25, beatHz: 0, pan: pan)
        clinkBank.addPartial(frequencyHz: 5600 * r, amplitude: 0.2 * velocity, decayS: 0.18, beatHz: 0, pan: pan)
        clinkBank.addPartial(frequencyHz: 7400 * r, amplitude: 0.1 * velocity, decayS: 0.12, beatHz: 0, pan: pan)
        st.pointee.clinks += 1
    }

    // MARK: Per-sample

    @inline(__always)
    private static func renderGroup(_ g: inout Group) -> SIMD2<Float> {
        let mant = SIMD8<UInt32>(repeating: 0x3F80_0000)
        g.phase &+= g.inc                          // pha số nguyên tự quay vòng: răng cưa không cần so sánh
        let saw = (unsafeBitCast((g.phase &>> 9) | mant, to: SIMD8<Float>.self) - 1.5) * 2
        var x = g.noise
        x ^= x &<< 13
        x ^= x &>> 17
        x ^= x &<< 5
        g.noise = x
        // bit → số thực [1, 2) bằng cách gắn số mũ (không cần đổi kiểu từng phần tử)
        let wn = (unsafeBitCast((x &>> 9) | mant, to: SIMD8<Float>.self) - 1.5) * 2
        g.nLP += (wn - g.nLP) * 0.3
        let hiss = wn - g.nLP                      // hơi: ồn trắng bỏ phần dưới ~1 kHz
        g.vAmp += g.vStep
        g.nAmp += g.nStep
        g.sAmp += g.sStep
        let src = saw * g.vAmp + hiss * g.nAmp
        let a1 = g.r1 * g.p1r - g.i1 * g.p1i + src * g.d1 + 1e-20
        let b1 = g.r1 * g.p1i + g.i1 * g.p1r
        let a2 = g.r2 * g.p2r - g.i2 * g.p2i + src * g.d2 + 1e-20
        let b2 = g.r2 * g.p2i + g.i2 * g.p2r
        g.r1 = a1
        g.i1 = b1
        g.r2 = a2
        g.i2 = b2
        let y = b1 + b2 * g.g2 + hiss * g.sAmp
        let l = y * g.gl, r = y * g.gr
        let hl = l.lowHalf + l.highHalf, hr = r.lowHalf + r.highHalf
        return SIMD2(hl.sum(), hr.sum())
    }

    private func process(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        let st = s
        let crowd = variant == 2
        let paging = variant == 1 && st.pointee.pageAmp > 0
        let bedOn = st.pointee.bedActive
        let two = activeGroups > 1
        var ga = groups[0]
        var gb = groups[1]
        let k = outputGain
        // Trạng thái dùng mỗi mẫu chép ra biến cục bộ (cùng phép tính, khớp từng bit), ghi lại sau vòng lặp.
        var parity = st.pointee.parity
        var prevV = st.pointee.prevV, curV = st.pointee.curV
        var bedNoise = st.pointee.bedNoise
        var bedA = st.pointee.bedA, bedB = st.pointee.bedB
        var bedGainA = st.pointee.bedGainA, bedGainB = st.pointee.bedGainB
        var presence = st.pointee.presence, crowdLP = st.pointee.crowdLP
        var pageBp = st.pointee.pageBp, white = st.pointee.white
        let pageAmp = st.pointee.pageAmp
        var hp = st.pointee.hp
        for i in 0..<n {
            // Giọng ở nửa tần số lấy mẫu, nội suy tuyến tính (trễ 2 mẫu); chẵn lẻ theo mẫu tuyệt đối.
            var y: SIMD2<Float>
            if parity == 0 {
                var v = BabbleEngine.renderGroup(&ga)
                if two { v += BabbleEngine.renderGroup(&gb) }
                if bedOn {
                    let nz = bedNoise.next()
                    v += bedA.process(nz) * bedGainA.next() + bedB.process(nz) * bedGainB.next()
                }
                v = presence.process(v)
                if crowd { v = crowdLP.process(v) }
                prevV = curV
                curV = v
                y = prevV
            } else {
                y = 0.5 * (prevV + curV)
            }
            parity ^= 1
            if paging {
                let page = pageBp.process(white.next()) * pageAmp * 2.8
                y += SIMD2(page, page)
            }
            y -= hp.lowpass(y)
            left[i] = y.x * k
            right[i] = y.y * k
        }
        st.pointee.parity = parity
        st.pointee.prevV = prevV
        st.pointee.curV = curV
        st.pointee.bedNoise = bedNoise
        st.pointee.bedA = bedA
        st.pointee.bedB = bedB
        st.pointee.bedGainA = bedGainA
        st.pointee.bedGainB = bedGainB
        st.pointee.presence = presence
        st.pointee.crowdLP = crowdLP
        st.pointee.pageBp = pageBp
        st.pointee.white = white
        st.pointee.hp = hp
        groups[0] = ga
        groups[1] = gb
        if variant == 0 { clinkBank.render(addingTo: left, right: right, frameCount: n) }
        room.process(left: left, right: right, frameCount: n)
        for i in 0..<n {
            left[i] = LifePeak.limit(left[i])
            right[i] = LifePeak.limit(right[i])
        }
    }
}
