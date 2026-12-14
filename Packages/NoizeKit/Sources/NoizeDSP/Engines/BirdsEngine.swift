import Foundation

/// Engine "birds": chim buổi sáng (morning), chim rừng (forest) và cú đêm (owl). Âm mô phỏng: nghe ra là chim là đạt (docs/04b mục 3).
///
/// Mỗi con chim có một câu hót lưu sẵn (tối đa 10 âm tiết, sinh theo "mẫu loài" A–F) và hát lại câu đó kèm biến tấu (bỏ âm tiết cuối,
/// lặp một âm tiết, đổi cao độ và nhịp); thỉnh thoảng sinh câu mới vào đúng ô cũ. Mỗi âm tiết là sine có quỹ đạo tần số, vibrato,
/// họa âm bậc 2 và bao hình `sin²`/`cos²`, cộng một ít hơi thở. Bộ dao động là bộ quay (c, s) nên họa âm lấy từ `2·s·c`;
/// tần số, độ to và vibrato cập nhật ở khối điều khiển 32 mẫu.
public final class BirdsEngine: SoundGenerator {
    private static let variantNames = ["morning", "forest", "owl"]
    private static let birdPool = 10
    private static let owlPool = 2
    private static let voices = 12
    private static let sentenceMax = 10
    private static let orderMax = 12
    private static let logSize = 256

    private struct Syllable {
        var f0: Float = 3000, f1: Float = 3000, fMid: Float = 0
        var shape = 0                    // 0 tuyến tính, 1 hàm mũ, 2 lên rồi xuống, 3 xuống rồi lên
        var dur: Float = 0.1
        var vibHz: Float = 0, vibDepth: Float = 0
        var amp: Float = 1
        var gap: Float = 0.06            // nghỉ sau âm tiết
        var h2: Float = 0.1              // họa âm bậc 2
    }

    private struct Voice {
        var species = 0
        var owl = false
        var pitchK: Float = 1, tempoK: Float = 1
        var panL: Float = 0.7, panR: Float = 0.7
        var gain: Float = 0.7
        var lp = OnePole()
        var lpBq = Biquad()
        var state = 0                    // 0 im, 1 đang hát âm tiết, 2 nghỉ giữa âm tiết
        var timer: Float = 2
        var length = 0                   // số âm tiết của câu lưu
        var orderLen = 0
        var cursor = 0
        var syl = Syllable()
        var sylT: Float = 0
        var songPitch: Float = 1, songTempo: Float = 1
        var c: Float = 1, sn: Float = 0, cr: Float = 1, sr: Float = 0
        var env = LifeRamp()
        var vibPhase: Float = 0
        var hootIndex = 0
        var hootsLeft = 0
        var singing = false
        var phraseStart: Int64 = 0
        var listed = false
        var tail: Float = 0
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
        var breath: PinkNoise
        var breathLp = OnePole()
        var owlBreath: PinkNoise
        var owlBp = Biquad()
        var activeCount = 0
        var phrases = 0
        var regens = 0
        var logPos = 0
    }

    private let sr: Float
    private let sampleRate: Double
    private let seed: UInt64
    private let variant: Int
    private let targets: UnsafeMutablePointer<Float>      // 0 density
    private let voices: UnsafeMutablePointer<Voice>
    private let store: UnsafeMutablePointer<Syllable>     // voices × sentenceMax
    private let order: UnsafeMutablePointer<Int>          // voices × orderMax
    private let active: UnsafeMutablePointer<Int>
    private let log: UnsafeMutablePointer<LogEntry>
    private let rise: LifeTable                            // sin²(π·x/2)
    private let room: LifeRoom
    private let s: UnsafeMutablePointer<State>
    private let outputGain: Float

    /// Số câu hót (hoặc lần kêu của cú) đã bắt đầu.
    var debugPhraseCount: Int { s.pointee.phrases }
    /// Số lần sinh câu mới vào ô cũ.
    var debugPhraseRegenCount: Int { s.pointee.regens }
    var debugEventCount: Int { s.pointee.phrases }

    /// (mẫu bắt đầu, mẫu kết thúc) của tối đa 256 câu gần nhất, theo thứ tự kết thúc.
    var debugPhraseLog: [(start: Int64, end: Int64)] {
        let n = min(s.pointee.logPos, BirdsEngine.logSize)
        let first = s.pointee.logPos - n
        return (0..<n).map { i in
            let e = log[(first + i) % BirdsEngine.logSize]
            return (e.start, e.end)
        }
    }

    public init(config: GeneratorConfig) {
        sampleRate = config.sampleRate
        sr = Float(config.sampleRate)
        seed = config.seed
        let index = BirdsEngine.variantNames.firstIndex(of: config.variant) ?? 0
        variant = index
        outputGain = [0.43, 1.3, 0.35][index]
        targets = .allocate(capacity: 1)
        targets[0] = LifeMath.clamp(config.value("density", [0.6, 0.35, 0.2][index]), 0, 1)
        voices = .allocate(capacity: BirdsEngine.voices)
        voices.initialize(repeating: Voice(), count: BirdsEngine.voices)
        store = .allocate(capacity: BirdsEngine.voices * BirdsEngine.sentenceMax)
        store.initialize(repeating: Syllable(), count: BirdsEngine.voices * BirdsEngine.sentenceMax)
        order = .allocate(capacity: BirdsEngine.voices * BirdsEngine.orderMax)
        order.initialize(repeating: 0, count: BirdsEngine.voices * BirdsEngine.orderMax)
        active = .allocate(capacity: BirdsEngine.voices)
        active.initialize(repeating: 0, count: BirdsEngine.voices)
        log = .allocate(capacity: BirdsEngine.logSize)
        log.initialize(repeating: LogEntry(), count: BirdsEngine.logSize)
        rise = LifeTable(count: 512) { x in let v = sinf(0.5 * Float.pi * x); return v * v }
        let r: (Float, Float, Float, Float) = [(0.5, 1.0, 0.5, 0.15), (0.8, 2.5, 0.5, 0.35), (0.8, 2.0, 0.6, 0.3)][index]
        room = LifeRoom(sampleRate: config.sampleRate, size: r.0, decayS: r.1, damping: r.2, mix: r.3, lowCutHz: 150)
        s = .allocate(capacity: 1)
        s.initialize(to: BirdsEngine.makeState(seed: seed, sampleRate: sampleRate))
        setupVoices()
    }

    deinit {
        s.deinitialize(count: 1)
        s.deallocate()
        voices.deinitialize(count: BirdsEngine.voices)
        voices.deallocate()
        store.deinitialize(count: BirdsEngine.voices * BirdsEngine.sentenceMax)
        store.deallocate()
        order.deallocate()
        active.deallocate()
        log.deinitialize(count: BirdsEngine.logSize)
        log.deallocate()
        targets.deallocate()
    }

    public func setParameter(_ key: String, value: Float) {
        guard value.isFinite else { return }
        if key == "density" { targets[0] = LifeMath.clamp(value, 0, 1) }
    }

    public func reset() {
        s.pointee = BirdsEngine.makeState(seed: seed, sampleRate: sampleRate)
        voices.update(repeating: Voice(), count: BirdsEngine.voices)
        log.update(repeating: LogEntry(), count: BirdsEngine.logSize)
        room.reset()
        setupVoices()
    }

    func debugSmoothed(_ key: String) -> Float { key == "density" ? targets[0] : 0 }

    private static func makeState(seed: UInt64, sampleRate: Double) -> State {
        var st = State(rng: Rng(seed: Rng.derive(seed, 0)), breath: PinkNoise(seed: Rng.derive(seed, 1)),
                       owlBreath: PinkNoise(seed: Rng.derive(seed, 2)))
        st.breathLp.setLowpass(cutoffHz: 6000, sampleRate: sampleRate)
        return st
    }

    // MARK: Cài đặt từng con

    private func birdCount(_ density: Float) -> Int {
        switch variant {
        case 0: return 2 + Int((8 * density).rounded())
        case 1: return 1 + Int((5 * density).rounded())
        default: return density < 0.5 ? 1 : 2
        }
    }

    private func setupVoices() {
        let pool = variant == 2 ? BirdsEngine.owlPool : BirdsEngine.birdPool
        for i in 0..<pool {
            var rng = Rng(seed: Rng.derive(seed, UInt64(100 + i)))
            var v = Voice()
            v.owl = variant == 2
            v.pitchK = 1 + 0.06 * rng.bipolar()
            v.tempoK = 1 + 0.1 * rng.bipolar()
            let dist: Float
            switch variant {
            case 0: dist = rng.uniform()
            case 1: dist = rng.range(0.4, 1)
            default: dist = 0
            }
            switch variant {
            case 0:
                v.gain = 0.4 + 0.6 * (1 - dist)
                v.lp.setLowpass(cutoffHz: 9000 - 4000 * dist, sampleRate: sampleRate)
            case 1:
                v.gain = 0.25 + 0.5 * (1 - dist)
                v.lp.setLowpass(cutoffHz: 5000, sampleRate: sampleRate)
            default:
                v.gain = 1
                v.lpBq.setLowpass(1200, q: 0.707, sampleRate: sampleRate)
            }
            let g = Panner.gains(pan: variant == 2 ? rng.range(-0.6, 0.6) : rng.range(-0.8, 0.8))
            v.panL = g.left
            v.panR = g.right
            // chọn mẫu loài theo xác suất
            let p = rng.uniform()
            switch variant {
            case 0: v.species = p < 0.30 ? 0 : (p < 0.60 ? 1 : (p < 0.85 ? 2 : 3))
            case 1: v.species = p < 0.30 ? 0 : (p < 0.60 ? 2 : (p < 0.85 ? 4 : 5))
            default: v.species = 6
            }
            v.state = 0
            v.timer = variant == 2 ? rng.range(2, 6) : rng.range(0, 3)
            v.c = cosf(2 * Float.pi * rng.uniform())
            v.sn = sqrtf(max(1 - v.c * v.c, 0))
            voices[i] = v
            generateSentence(i)
        }
        s.pointee.activeCount = 0
    }

    // MARK: Sinh câu

    /// Thêm một âm tiết vào câu đang sinh (ghi vào kho cấp phát sẵn).
    private func put(_ n: inout Int, base: Int, k: Float, _ f0: Float, _ f1: Float, mid: Float = 0, shape: Int = 0,
                     dur: Float, vib: Float = 0, depth: Float = 0, gap: Float, h2: Float = 0.1) {
        guard n < BirdsEngine.sentenceMax else { return }
        var syl = Syllable()
        syl.f0 = f0 * k; syl.f1 = f1 * k; syl.fMid = mid * k
        syl.shape = shape; syl.dur = dur
        syl.vibHz = vib; syl.vibDepth = depth
        syl.amp = s.pointee.rng.range(0.6, 1)
        syl.gap = gap
        syl.h2 = h2
        store[base + n] = syl
        n += 1
    }

    /// Ghi câu hót của con `i` vào kho cấp phát sẵn (không cấp phát).
    private func generateSentence(_ i: Int) {
        let st = s
        let base = i * BirdsEngine.sentenceMax
        let species = voices[i].species
        let k = voices[i].pitchK * (variant == 1 && (species == 0 || species == 2) ? 0.9 : 1)
        var n = 0
        switch species {
        case 0:       // A huýt: lên, xuống, láy
            let count = 4 + Int(st.pointee.rng.range(0, 4))
            for _ in 0..<count {
                let t = st.pointee.rng.uniform()
                let gap = st.pointee.rng.range(0.04, 0.08)
                if t < 0.33 { put(&n, base: base, k: k, 2200, 3400, dur: 0.12, gap: gap) }
                else if t < 0.66 { put(&n, base: base, k: k, 3800, 2600, dur: 0.09, gap: gap) }
                else { put(&n, base: base, k: k, 3000, 3000, dur: 0.25, vib: 35, depth: 0.08, gap: gap) }
            }
        case 1:       // B ríu rít
            let count = 3 + Int(st.pointee.rng.range(0, 6))
            let gap = max(1 / st.pointee.rng.range(6, 9) - 0.04, 0.02)
            for _ in 0..<count { put(&n, base: base, k: k, 3500, 5500, dur: 0.04, gap: gap) }
        case 2:       // C líu lo
            let count = 3 + Int(st.pointee.rng.range(0, 3))
            for j in 0..<count {
                let gap = st.pointee.rng.range(0.04, 0.08)
                if j % 2 == 0 { put(&n, base: base, k: k, 1800, 2200, mid: 2800, shape: 2, dur: 0.18, gap: gap) }
                else { put(&n, base: base, k: k, 2500, 2500, dur: 0.06, gap: gap) }
            }
        case 3:       // D láy cao
            let count = 1 + Int(st.pointee.rng.range(0, 3))
            for _ in 0..<count {
                let f = st.pointee.rng.range(4500, 6000)
                put(&n, base: base, k: k, f, f, dur: 0.4, vib: 60, depth: 0.06, gap: st.pointee.rng.range(0.06, 0.12))
            }
        case 4:       // E cu gáy
            let count = 2 + Int(st.pointee.rng.range(0, 2))
            for _ in 0..<count {
                let f = st.pointee.rng.range(500, 700)
                put(&n, base: base, k: k, f, f, dur: 0.3, gap: 0.25, h2: 0.2)
            }
        case 5:       // F hai nốt
            put(&n, base: base, k: k, 650, 650, dur: 0.25, gap: 0.02, h2: 0.15)
            put(&n, base: base, k: k, 520, 520, dur: 0.25, gap: 0.02, h2: 0.15)
        default:      // cú: một tiếng hú (số tiếng chọn lúc kêu)
            let f = st.pointee.rng.range(350, 450)
            put(&n, base: base, k: k, f, f, dur: 0.32, gap: 0.75, h2: 0.25)
        }
        voices[i].length = n
    }

    private func buildOrder(_ i: Int) {
        let st = s
        let base = i * BirdsEngine.orderMax
        var len = voices[i].length
        var count = len
        // xác suất 0,3 bỏ 1–2 âm tiết cuối
        if len > 3 && st.pointee.rng.chance(0.3) { count -= 1 + Int(st.pointee.rng.range(0, 2)) }
        for j in 0..<count { order[base + j] = j }
        // xác suất 0,2 lặp lại một âm tiết
        if count < BirdsEngine.orderMax && st.pointee.rng.chance(0.2) {
            let r = Int(st.pointee.rng.range(0, Float(count)))
            var j = count
            while j > r { order[base + j] = order[base + j - 1]; j -= 1 }
            count += 1
        }
        len = count
        voices[i].orderLen = len
        voices[i].cursor = 0
    }

    // MARK: Render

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

    private func singingCount() -> Int {
        var c = 0
        for i in 0..<BirdsEngine.voices where voices[i].singing { c += 1 }
        return c
    }

    private func startPhrase(_ i: Int) {
        let st = s
        if variant == 2 {
            voices[i].hootsLeft = st.pointee.rng.chance(0.75) ? 2 : 3
            voices[i].hootIndex = 0
            voices[i].singing = true
            voices[i].phraseStart = st.pointee.index
            st.pointee.phrases += 1
            startSyllable(i)
            return
        }
        // quá đông: hoãn 0,5–1,5 giây
        if singingCount() > 3 {
            voices[i].timer = st.pointee.rng.range(0.5, 1.5)
            return
        }
        // xác suất 0,1 sinh câu mới vào đúng ô cũ
        if st.pointee.rng.chance(0.1) {
            generateSentence(i)
            st.pointee.regens += 1
        }
        buildOrder(i)
        voices[i].songPitch = 1 + 0.04 * st.pointee.rng.bipolar()
        voices[i].songTempo = 1 + 0.1 * st.pointee.rng.bipolar()
        voices[i].singing = true
        voices[i].phraseStart = st.pointee.index
        st.pointee.phrases += 1
        startSyllable(i)
    }

    private func startSyllable(_ i: Int) {
        let st = s
        if variant == 2 {
            // tiếng hú: tiếng sau thấp hơn 3%, biên độ ×0,9; dài 0,25–0,4 s; tiếng cuối câu kéo dài 0,6–1 s và rung
            var syl = store[i * BirdsEngine.sentenceMax]
            let k = powf(0.97, Float(voices[i].hootIndex))
            syl.f0 *= k; syl.f1 *= k
            let last = voices[i].hootIndex == voices[i].hootsLeft - 1
            syl.dur = last ? st.pointee.rng.range(0.6, 1.0) : st.pointee.rng.range(0.25, 0.4)
            syl.amp = powf(0.9, Float(voices[i].hootIndex))
            voices[i].syl = syl
            voices[i].sylT = 0
            voices[i].state = 1
            voices[i].listed = true
            st.pointee.owlBp.setBandpass(2 * syl.f0, q: 2, sampleRate: sampleRate)
            return
        }
        let idx = order[i * BirdsEngine.orderMax + voices[i].cursor]
        var syl = store[i * BirdsEngine.sentenceMax + idx]
        syl.f0 *= voices[i].songPitch; syl.f1 *= voices[i].songPitch; syl.fMid *= voices[i].songPitch
        voices[i].syl = syl
        voices[i].sylT = 0
        voices[i].state = 1
        voices[i].listed = true
        voices[i].vibPhase = st.pointee.rng.uniform()
    }

    private func control() {
        let st = s
        let dt = Float(LifeConst.controlBlock) / sr
        let density = targets[0]
        let n = LifeConst.controlBlock
        let count = birdCount(density)
        let pool = variant == 2 ? BirdsEngine.owlPool : BirdsEngine.birdPool
        for i in 0..<pool {
            // bỏ qua con thừa khi nó đã im; con thừa đang hát hát nốt câu hiện tại
            switch voices[i].state {
            case 0:
                voices[i].timer -= dt
                if voices[i].timer <= 0 {
                    if i < count { startPhrase(i) } else { voices[i].timer = 1 }
                }
                voices[i].env.set(0, over: n)
            case 1:
                voices[i].sylT += dt
                let syl = voices[i].syl
                let dur = syl.dur * (variant == 2 ? 1 : voices[i].songTempo * voices[i].tempoK)
                let x = min(voices[i].sylT / dur, 1)
                // quỹ đạo tần số
                var f: Float
                if variant == 2 {
                    // lên ~3,5% trong 20% đầu rồi trượt xuống (cuối ≈ −5,5%); tiếng cuối câu run ±1,5% ở nửa sau
                    let up = 1 - min(x / 0.2, 1)
                    f = syl.f0 * (1 + 0.035 * (1 - up * up) - 0.09 * x * x)
                    if voices[i].hootIndex == voices[i].hootsLeft - 1 && x > 0.4 {
                        f *= 1 + 0.015 * sinf(2 * Float.pi * 10.5 * voices[i].sylT)
                    }
                } else {
                    switch syl.shape {
                    case 1: f = syl.f0 * powf(max(syl.f1 / syl.f0, 0.1), x)
                    case 2: f = x < 0.5 ? syl.f0 + (syl.fMid - syl.f0) * (x / 0.5) : syl.fMid + (syl.f1 - syl.fMid) * ((x - 0.5) / 0.5)
                    case 3: f = x < 0.5 ? syl.f0 + (syl.fMid - syl.f0) * (x / 0.5) : syl.fMid + (syl.f1 - syl.fMid) * ((x - 0.5) / 0.5)
                    default: f = syl.f0 + (syl.f1 - syl.f0) * x
                    }
                    if syl.vibDepth > 0 {
                        voices[i].vibPhase += syl.vibHz * dt
                        voices[i].vibPhase -= voices[i].vibPhase.rounded(.down)
                        f *= 1 + syl.vibDepth * sinf(2 * Float.pi * voices[i].vibPhase)
                    }
                }
                f = min(max(f, 60), 0.45 * sr / 2.2)
                let w = 2 * Float.pi * f / sr
                voices[i].cr = cosf(w)
                voices[i].sr = sinf(w)
                // bao hình: owl lên 60 ms (sin²), giữ, tắt 150 ms (cos²); chim: 20% đầu sin², 80% sau cos²
                var level: Float
                if variant == 2 {
                    let up = rise.at(min(voices[i].sylT / 0.06, 1))
                    let down = rise.at(min(max((dur - voices[i].sylT) / 0.15, 0), 1))
                    level = up * down
                    if voices[i].hootIndex == voices[i].hootsLeft - 1 && x > 0.4 {
                        // "hoooo-o-o-o": biên độ rung ~10 Hz, sâu dần về cuối
                        let depth = 0.5 * min((x - 0.4) / 0.3, 1)
                        level *= 1 - depth * (0.5 + 0.5 * sinf(2 * Float.pi * 10.5 * voices[i].sylT))
                    }
                } else {
                    level = x < 0.2 ? rise.at(x / 0.2) : rise.at((1 - x) / 0.8)
                }
                voices[i].env.set(level * syl.amp * voices[i].gain, over: n)
                if voices[i].sylT >= dur {
                    // hết âm tiết
                    if variant == 2 {
                        voices[i].hootIndex += 1
                        if voices[i].hootIndex < voices[i].hootsLeft {
                            voices[i].state = 2
                            voices[i].timer = st.pointee.rng.range(0.6, 0.9)
                        } else {
                            endPhrase(i, density: density)
                        }
                    } else {
                        voices[i].cursor += 1
                        if voices[i].cursor < voices[i].orderLen {
                            voices[i].state = 2
                            voices[i].timer = syl.gap * voices[i].songTempo
                        } else {
                            endPhrase(i, density: density)
                        }
                    }
                }
            default:
                voices[i].timer -= dt
                voices[i].env.set(0, over: n)
                if voices[i].timer <= 0 { startSyllable(i) }
            }
            // giọng còn chạy (đang hát hoặc bao hình còn dư) nằm trong danh sách xử lý theo mẫu
            voices[i].listed = voices[i].state != 0 || voices[i].env.value > 1e-4
        }
        var c = 0
        for i in 0..<pool where voices[i].listed {
            active[c] = i
            c += 1
        }
        st.pointee.activeCount = c
    }

    private func endPhrase(_ i: Int, density: Float) {
        let st = s
        voices[i].state = 0
        voices[i].singing = false
        log[st.pointee.logPos % BirdsEngine.logSize] = LogEntry(start: voices[i].phraseStart, end: st.pointee.index)
        st.pointee.logPos += 1
        switch variant {
        case 0: voices[i].timer = st.pointee.rng.range(1, 6) * (1.6 - density)
        case 1: voices[i].timer = st.pointee.rng.range(3, 12) * (1.6 - density)
        default:
            voices[i].timer = min(max(st.pointee.rng.exponential(mean: 30 - 22 * density), 8), 45)
        }
        if variant != 2 && voices[i].species == 5 {
            voices[i].timer = max(voices[i].timer, st.pointee.rng.range(6, 15))      // F: hai nốt, 6–15 giây một lần
        }
    }

    // MARK: Per-sample

    private func process(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        let st = s
        let isOwl = variant == 2
        for i in 0..<n {
            var l: Float = 0, r: Float = 0
            let count = st.pointee.activeCount
            if count > 0 {
                // hơi thở: nhiễu hồng lowpass 6 kHz (chim) hoặc bandpass 2·f0 (cú), cùng bao hình âm tiết
                let air = isOwl ? st.pointee.owlBp.process(st.pointee.owlBreath.next())
                                : st.pointee.breathLp.process(st.pointee.breath.next())
                for k in 0..<count {
                    let v = active[k]
                    let c = voices[v].c, sn = voices[v].sn
                    let nc = c * voices[v].cr - sn * voices[v].sr
                    let ns = c * voices[v].sr + sn * voices[v].cr
                    voices[v].c = nc
                    voices[v].sn = ns
                    let h2 = voices[v].syl.h2
                    var y: Float
                    if isOwl {
                        let s3 = 3 * ns - 4 * ns * ns * ns
                        y = ns + 0.25 * (2 * ns * nc) + 0.08 * s3
                    } else {
                        y = ns + h2 * (2 * ns * nc)
                    }
                    let e = voices[v].env.next()
                    y = (y + (isOwl ? 12.0 : 3.0) * air) * e
                    if isOwl { y = voices[v].lpBq.process(y) } else { y = voices[v].lp.process(y) }
                    l += y * voices[v].panL
                    r += y * voices[v].panR
                }
            }
            let (wl, wr) = room.process(l * outputGain, r * outputGain)
            st.pointee.index += 1
            left[i] = LifePeak.limit(wl)
            right[i] = LifePeak.limit(wr)
        }
        // chuẩn hóa lại bộ quay mỗi khối
        let count = st.pointee.activeCount
        for k in 0..<count {
            let v = active[k]
            let c = voices[v].c, sn = voices[v].sn
            let g = 1.5 - 0.5 * (c * c + sn * sn)
            voices[v].c = c * g
            voices[v].sn = sn * g
        }
    }
}
