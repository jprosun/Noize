import Foundation

/// Engine "babble": tiếng người mô phỏng, không bao giờ ra chữ. cafe (quán cà phê), library (thì thầm khẽ), crowd (đám đông xa)
/// (docs/04b mục 10). Không có nguồn có cao độ: chỉ nhiễu hồng có phổ tiếng nói trộn với các dải formant, nhân bao hình
/// âm tiết 3–6 Hz ngẫu nhiên.
///
/// Để chi phí không phụ thuộc số người, mọi giọng dùng chung MỘT nguồn nhiễu "phổ tiếng nói" và MỘT dàn 4 bộ lọc bandpass
/// (2 dải cho F1 quanh 380–680 Hz, 2 dải cho F2 quanh 1,15–2 kHz). Mỗi giọng, ở khối điều khiển 32 mẫu, tính độ to (bao hình âm tiết,
/// lượt nói, khoảng cách), đưa formant F1/F2 hiện tại thành trọng số của các dải kề nhau và cộng độ lợi vào hai kênh theo pan.
/// Mỗi mẫu chỉ còn nhân độ lợi tổng với tín hiệu 5 dải. Nền đông (people > 12) là các độ lợi dải trôi ngẫu nhiên.
public final class BabbleEngine: SoundGenerator {
    private static let variantNames = ["cafe", "library", "crowd"]
    private static let voicePool = 12
    private static let bandCount = 4
    private static let bandCenters: [Float] = [380, 680, 1150, 2000]
    private static let gainCount = 10

    private struct Voice {
        var dormant = true
        var retiring = false
        var kv: Float = 1
        var dist: Float = 0.5
        var gain: Float = 0.7
        var panL: Float = 0.7, panR: Float = 0.7
        var join: Float = 0                       // 0…1, mức hòa vào (lên trong 1,5 s)
        var joinTarget: Float = 0
        var pauseLeft: Float = 1                  // đang chờ (giây); infinity = chờ được nhường lượt
        var speaking = false
        var turnLeft: Float = 0, turnLen: Float = 3
        var syllT: Float = 0, syllDur: Float = 0.2, gapLeft: Float = 0
        var syllAmp: Float = 0.8
        var syllCount = 0
        var f1: Smoother, f2: Smoother
        var f1Target: Float = 500, f2Target: Float = 1500
        var level: Float = 0
    }

    private struct State {
        var rng: Rng
        var ctl = 0
        var tick = 0
        var pink: PinkNoise
        var hp = OnePole(), lp = OnePole()
        var out1L = OnePole(), out1R = OnePole()
        var white: WhiteNoise
        var pageBp = Biquad()
        var pageLeft: Float = 0, pageLen: Float = 0.4, pageIn: Float = 30
        var pageAmp: Float = 0
        var clinkIn: Float = 2
        var stirLeft = 0
        var stirIn: Float = 0
        var people: Smoother
        var walk0: RandomWalk, walk1: RandomWalk, walk2: RandomWalk
        var walk3: RandomWalk
        var clinks = 0
        var speakingNow = 0
    }

    private let sr: Float
    private let sampleRate: Double
    private let seed: UInt64
    private let variant: Int
    private let targets: UnsafeMutablePointer<Float>      // 0 people
    private let voices: UnsafeMutablePointer<Voice>
    private let bank: UnsafeMutablePointer<Biquad>
    private let gains: UnsafeMutablePointer<Float>        // 10 độ lợi hiện tại: [kênh][base, 4 dải]
    private let steps: UnsafeMutablePointer<Float>
    private let steps4: UnsafeMutablePointer<Float>      // bước cho mỗi 4 mẫu (độ lợi cập nhật mỗi 4 mẫu)
    private let goals: UnsafeMutablePointer<Float>
    private let bandSignal: UnsafeMutablePointer<Float>
    private let rise: LifeTable
    private let room: LifeRoom
    private let clinkBank: PartialBank
    private let s: UnsafeMutablePointer<State>
    private let outputGain: Float
    private let maxVoices: Int
    private let voiceScale: Float                 // đám đông xa: giọng riêng nhỏ hơn, nền đông là chính
    private let bedScale: Float

    /// Số tiếng ly tách đã phát (mỗi lần `addPartial` nhóm 4 một lần; thìa khuấy tính từng tiếng nhỏ).
    var debugClinkCount: Int { s.pointee.clinks }
    var debugEventCount: Int { s.pointee.clinks }

    public init(config: GeneratorConfig) {
        sampleRate = config.sampleRate
        sr = Float(config.sampleRate)
        seed = config.seed
        let index = BabbleEngine.variantNames.firstIndex(of: config.variant) ?? 0
        variant = index
        outputGain = [3.7, 7.3, 1.65][index]
        maxVoices = index == 1 ? 6 : BabbleEngine.voicePool
        voiceScale = index == 2 ? 0.6 : 1
        bedScale = index == 2 ? 2 : 1
        targets = .allocate(capacity: 1)
        targets[0] = LifeMath.clamp(config.value("people", [12, 4, 30][index]), 1, 30)
        voices = .allocate(capacity: BabbleEngine.voicePool)
        let cr = config.sampleRate / Double(LifeConst.controlBlock)
        for i in 0..<BabbleEngine.voicePool {
            voices.advanced(by: i).initialize(to: Voice(f1: Smoother(timeMs: 40, sampleRate: cr, initial: 500),
                                                       f2: Smoother(timeMs: 40, sampleRate: cr, initial: 1500)))
        }
        bank = .allocate(capacity: BabbleEngine.bandCount)
        bank.initialize(repeating: Biquad(), count: BabbleEngine.bandCount)
        gains = .allocate(capacity: 14)
        gains.initialize(repeating: 0, count: BabbleEngine.gainCount)
        steps = .allocate(capacity: 14)
        steps.initialize(repeating: 0, count: BabbleEngine.gainCount)
        steps4 = .allocate(capacity: 14)
        steps4.initialize(repeating: 0, count: BabbleEngine.gainCount)
        goals = .allocate(capacity: 14)
        goals.initialize(repeating: 0, count: BabbleEngine.gainCount)
        bandSignal = .allocate(capacity: 8)
        bandSignal.initialize(repeating: 0, count: 8)
        rise = LifeTable(count: 256) { x in let v = sinf(0.5 * Float.pi * x); return v * v }
        let r: (Float, Float, Float, Float) = [(0.5, 0.8, 0.5, 0.2), (0.7, 1.5, 0.6, 0.25), (0.85, 1.8, 0.5, 0.3)][index]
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
        bank.deinitialize(count: BabbleEngine.bandCount)
        bank.deallocate()
        gains.deallocate()
        steps.deallocate()
        steps4.deallocate()
        goals.deallocate()
        bandSignal.deallocate()
        targets.deallocate()
    }

    public func setParameter(_ key: String, value: Float) {
        guard value.isFinite else { return }
        if key == "people" { targets[0] = LifeMath.clamp(value, 1, 30) }
    }

    public func reset() {
        s.pointee = BabbleEngine.makeState(seed: seed, sampleRate: sampleRate, variant: variant, targets: targets)
        let cr = sampleRate / Double(LifeConst.controlBlock)
        for i in 0..<BabbleEngine.voicePool {
            voices[i] = Voice(f1: Smoother(timeMs: 40, sampleRate: cr, initial: 500),
                              f2: Smoother(timeMs: 40, sampleRate: cr, initial: 1500))
        }
        for i in 0..<BabbleEngine.gainCount { gains[i] = 0; steps[i] = 0; steps4[i] = 0; goals[i] = 0 }
        for b in 0..<BabbleEngine.bandCount { bank[b].reset() }
        room.reset()
        clinkBank.reset()
        setupVoices()
    }

    func debugSmoothed(_ key: String) -> Float { key == "people" ? s.pointee.people.current : 0 }

    private static func makeState(seed: UInt64, sampleRate: Double, variant: Int, targets: UnsafeMutablePointer<Float>) -> State {
        let cr = sampleRate / Double(LifeConst.controlBlock)
        func walk(_ k: UInt64) -> RandomWalk {
            RandomWalk(seed: Rng.derive(seed, 50 + k), sampleRate: cr, minPeriodS: 0.5, maxPeriodS: 2)
        }
        var st = State(rng: Rng(seed: Rng.derive(seed, 0)), pink: PinkNoise(seed: Rng.derive(seed, 1)),
                       white: WhiteNoise(seed: Rng.derive(seed, 2)),
                       people: Smoother(timeMs: 1500, sampleRate: cr, initial: targets[0]),
                       walk0: walk(0), walk1: walk(1), walk2: walk(2), walk3: walk(3))
        // phổ tiếng nói: highpass 120 Hz, lowpass 1 kHz (thì thầm: highpass 900 Hz)
        st.hp.setHighpass(cutoffHz: variant == 1 ? 900 : 120, sampleRate: sampleRate)
        st.lp.setLowpass(cutoffHz: variant == 1 ? 6000 : 1000, sampleRate: sampleRate)
        if variant == 2 {
            st.out1L.setLowpass(cutoffHz: 2500, sampleRate: sampleRate)
            st.out1R.setLowpass(cutoffHz: 2500, sampleRate: sampleRate)
        }
        st.clinkIn = st.rng.range(1, 4)
        st.pageIn = st.rng.range(10, 40)
        return st
    }

    private func setupVoices() {
        for b in 0..<BabbleEngine.bandCount {
            bank[b].setBandpass(BabbleEngine.bandCenters[b], q: 1.8, sampleRate: sampleRate)
        }
        for i in 0..<BabbleEngine.voicePool {
            var rng = Rng(seed: Rng.derive(seed, UInt64(100 + i)))
            voices[i].kv = rng.range(0.85, 1.15)
            switch variant {
            case 0:
                voices[i].dist = rng.uniform()
                voices[i].gain = 0.3 + 0.7 * (1 - voices[i].dist)
            case 2:
                voices[i].dist = rng.range(0.5, 1)
                voices[i].gain = 0.3 + 0.7 * (1 - voices[i].dist)
            default:
                voices[i].dist = 0.3
                voices[i].gain = rng.range(0.4, 0.8)
            }
            let g = Panner.gains(pan: rng.range(-0.9, 0.9))
            voices[i].panL = g.left
            voices[i].panR = g.right
            voices[i].pauseLeft = rng.range(0.3, 3)
        }
        let n = peopleCount(targets[0])
        for i in 0..<min(n, BabbleEngine.voicePool) {
            voices[i].dormant = false
            voices[i].joinTarget = 1
            voices[i].join = 1                    // lúc bắt đầu: có mặt ngay
            let g = Float(s.pointee.rng.range(0, 3))
            voices[i].pauseLeft = g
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

    private func startTurn(_ i: Int) {
        let st = s
        voices[i].speaking = true
        voices[i].turnLen = st.pointee.rng.range(1.5, 6)
        voices[i].turnLeft = voices[i].turnLen
        voices[i].syllT = 0
        voices[i].syllDur = 0
        voices[i].gapLeft = 0
        voices[i].syllCount = 0
        voices[i].pauseLeft = 0
    }

    private func partnerIndex(_ i: Int) -> Int? {
        let p = i ^ 1
        guard p < BabbleEngine.voicePool, !voices[p].dormant, !voices[p].retiring else { return nil }
        return p
    }

    private func endTurn(_ i: Int) {
        let st = s
        voices[i].speaking = false
        if voices[i].retiring {
            voices[i].dormant = true
            voices[i].joinTarget = 0
            voices[i].retiring = false
            return
        }
        if let p = partnerIndex(i) {
            if st.pointee.rng.chance(0.7) {
                voices[p].pauseLeft = st.pointee.rng.range(0.1, 0.5)       // nhường lượt
                voices[i].pauseLeft = Float.infinity
                if !voices[p].speaking { voices[p].pauseLeft = st.pointee.rng.range(0.1, 0.5) }
            } else {
                voices[i].pauseLeft = st.pointee.rng.range(0.3, 1)        // nói tiếp sau khi nghỉ
            }
            if st.pointee.rng.chance(0.15) && !voices[p].speaking {
                voices[p].pauseLeft = st.pointee.rng.range(0.2, 1)        // hai người nói chồng lên nhau
            }
        } else {
            voices[i].pauseLeft = st.pointee.rng.range(1.5, 5)             // giọng lẻ nói một mình, nghỉ dài hơn
        }
    }

    private func nextSyllable(_ i: Int) {
        let st = s
        voices[i].syllDur = st.pointee.rng.range(0.12, 0.3)
        voices[i].syllT = 0
        voices[i].gapLeft = st.pointee.rng.range(0, 0.04)
        voices[i].syllAmp = st.pointee.rng.range(0.5, 1)
        voices[i].syllCount += 1
        if voices[i].syllCount % (2 + Int(st.pointee.rng.range(0, 2))) == 0 { voices[i].syllAmp *= 1.3 }
        let f1 = st.pointee.rng.range(300, 800)
        var f2 = st.pointee.rng.range(900, 2500)
        if f2 < f1 + 400 { f2 = f1 + 400 }
        voices[i].f1Target = f1 * voices[i].kv
        voices[i].f2Target = f2 * voices[i].kv
    }

    // MARK: Điều khiển

    private func control() {
        let st = s
        let dt = Float(LifeConst.controlBlock) / sr
        let people = st.pointee.people.next(targets[0])
        let wanted = peopleCount(targets[0])
        let tick = st.pointee.tick
        st.pointee.tick = tick &+ 1
        for k in 0..<BabbleEngine.gainCount { goals[k] = 0 }
        var speaking = 0
        let whisper = variant == 1

        for i in 0..<BabbleEngine.voicePool {
            // vào / ra theo số người
            if i < wanted {
                if voices[i].dormant {
                    voices[i].dormant = false
                    voices[i].retiring = false
                    voices[i].joinTarget = 1
                    voices[i].pauseLeft = st.pointee.rng.range(0, 2)         // vào sau 0–2 giây
                } else {
                    voices[i].retiring = false
                    voices[i].joinTarget = 1
                }
            } else if !voices[i].dormant {
                voices[i].retiring = true                                    // nói hết câu rồi về hưu
                if !voices[i].speaking { voices[i].dormant = true; voices[i].retiring = false; voices[i].joinTarget = 0 }
            }
            // mức hòa vào: lên trong 1,5 s, xuống trong 0,5 s
            let rate: Float = voices[i].joinTarget > voices[i].join ? dt / 1.5 : dt / 0.5
            if voices[i].join < voices[i].joinTarget { voices[i].join = min(voices[i].join + rate, voices[i].joinTarget) }
            else if voices[i].join > voices[i].joinTarget { voices[i].join = max(voices[i].join - rate, voices[i].joinTarget) }
            if voices[i].dormant && voices[i].join <= 0 { continue }

            // máy trạng thái lượt nói
            if voices[i].pauseLeft == Float.infinity && partnerIndex(i) == nil { voices[i].pauseLeft = st.pointee.rng.range(1, 4) }
            if !voices[i].speaking {
                voices[i].pauseLeft -= dt
                if voices[i].pauseLeft <= 0 && !voices[i].dormant && !voices[i].retiring { startTurn(i) }
            }
            var level: Float = 0
            if voices[i].speaking {
                speaking += 1
                voices[i].turnLeft -= dt
                if voices[i].gapLeft > 0 {
                    voices[i].gapLeft -= dt
                } else {
                    if voices[i].syllDur == 0 || voices[i].syllT >= voices[i].syllDur { nextSyllable(i) }
                    voices[i].syllT += dt
                    let x = min(voices[i].syllT / max(voices[i].syllDur, 0.05), 1)
                    let envelope = x < 0.3 ? rise.at(x / 0.3) : rise.at((1 - x) / 0.7)
                    // cuối câu biên độ giảm dần 30%
                    let fade = voices[i].turnLeft < 0.3 * voices[i].turnLen ? 0.7 + 0.3 * max(voices[i].turnLeft, 0) / (0.3 * voices[i].turnLen) : 1
                    level = envelope * voices[i].syllAmp * fade
                }
                if voices[i].turnLeft <= 0 { endTurn(i) }
            }
            let f1 = voices[i].f1.next(voices[i].f1Target)
            let f2 = voices[i].f2.next(voices[i].f2Target)
            voices[i].level = level
            let amp = level * voices[i].gain * voices[i].join * voiceScale
            if amp < 1e-5 { continue }
            // trọng số 3 dải kề cho F1 (0…2) và F2 (3…5) theo thang log
            addFormant(amp: 0.55 * amp, f: f1, from: 0, voice: i, low: 380, high: 680, darkening: 0)
            if !whisper {
                addFormant(amp: 0.55 * 0.7 * amp * (1 - 0.5 * voices[i].dist), f: f2, from: 2, voice: i, low: 1150, high: 2000, darkening: 0)
            } else {
                addFormant(amp: 0.55 * 1.4 * amp, f: f2, from: 2, voice: i, low: 1150, high: 2000, darkening: 0)
            }
            let base = 0.45 * amp * (whisper ? 1.4 : 1)
            goals[0] += base * voices[i].panL
            goals[5] += base * voices[i].panR
        }
        st.pointee.speakingNow = speaking

        // nền đông: độ lợi các dải trôi ngẫu nhiên, mức 0,12·√(people − 12)
        if people > 12 {
            let level = 0.12 * sqrtf(people - 12) * bedScale
            let w0 = st.pointee.walk0.next(), w1 = st.pointee.walk1.next(), w2 = st.pointee.walk2.next()
            let w3 = st.pointee.walk3.next()
            goals[0] += level * 0.5; goals[5] += level * 0.5
            goals[1] += level * 0.6 * (0.5 + w0); goals[6] += level * 0.6 * (1.5 - w0)
            goals[2] += level * 0.8 * (0.5 + w1); goals[7] += level * 0.8 * (1.5 - w1)
            goals[3] += level * 0.6 * (0.5 + w2); goals[8] += level * 0.6 * (1.5 - w2)
            goals[4] += level * 0.4 * (0.5 + w3); goals[9] += level * 0.4 * (1.5 - w3)
        }
        let n = Float(LifeConst.controlBlock)
        for k in 0..<BabbleEngine.gainCount { steps[k] = (goals[k] - gains[k]) / n; steps4[k] = 4 * steps[k] }

        // ly tách và lật trang
        events(dt: dt, people: people)
    }

    /// Cộng độ lợi của một formant vào hai dải của nó (nội suy tuyến tính giữa hai tần số tâm) cho cả hai kênh.
    private func addFormant(amp: Float, f: Float, from first: Int, voice i: Int, low: Float, high: Float, darkening: Float) {
        let frac = min(max((f - low) / (high - low), 0), 1)
        let w0 = amp * (1 - frac), w1 = amp * frac
        let l = voices[i].panL, r = voices[i].panR
        goals[1 + first] += w0 * l
        goals[2 + first] += w1 * l
        goals[6 + first] += w0 * r
        goals[7 + first] += w1 * r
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
        let freqs: (Float, Float, Float, Float) = (1800, 3900, 5600, 7400)
        let amps: (Float, Float, Float, Float) = (0.5, 0.3, 0.2, 0.1)
        let decays: (Float, Float, Float, Float) = (0.4, 0.25, 0.18, 0.12)
        clinkBank.addPartial(frequencyHz: freqs.0 * r, amplitude: amps.0 * velocity, decayS: decays.0, beatHz: 0, pan: pan)
        clinkBank.addPartial(frequencyHz: freqs.1 * r, amplitude: amps.1 * velocity, decayS: decays.1, beatHz: 0, pan: pan)
        clinkBank.addPartial(frequencyHz: freqs.2 * r, amplitude: amps.2 * velocity, decayS: decays.2, beatHz: 0, pan: pan)
        clinkBank.addPartial(frequencyHz: freqs.3 * r, amplitude: amps.3 * velocity, decayS: decays.3, beatHz: 0, pan: pan)
        st.pointee.clinks += 1
    }

    // MARK: Per-sample

    private func process(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        let st = s
        let crowd = variant == 2
        let paging = variant == 1 && st.pointee.pageAmp > 0
        let hasClinks = variant == 0
        for i in 0..<n {
            // nguồn dùng chung: nhiễu hồng có phổ tiếng nói
            let base = st.pointee.lp.process(st.pointee.hp.process(st.pointee.pink.next()))
            for b in 0..<BabbleEngine.bandCount { bandSignal[b] = bank[b].process(base) }
            if i & 3 == 0 { for k in 0..<BabbleEngine.gainCount { gains[k] += steps4[k] } }
            var l = gains[0] * base, r = gains[5] * base
            for b in 0..<BabbleEngine.bandCount {
                l += gains[1 + b] * bandSignal[b]
                r += gains[6 + b] * bandSignal[b]
            }
            if paging {
                let page = st.pointee.pageBp.process(st.pointee.white.next()) * st.pointee.pageAmp * 4
                l += page * 0.7
                r += page * 0.7
            }
            if crowd {
                l = st.pointee.out1L.process(l)
                r = st.pointee.out1R.process(r)
            }
            left[i] = l * outputGain
            right[i] = r * outputGain
        }
        if hasClinks { clinkBank.render(addingTo: left, right: right, frameCount: n) }
        for i in 0..<n {
            let (wl, wr) = room.process(left[i], right[i])
            left[i] = LifePeak.limit(wl)
            right[i] = LifePeak.limit(wr)
        }
    }
}
