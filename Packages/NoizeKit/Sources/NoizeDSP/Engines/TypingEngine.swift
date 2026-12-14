import Foundation

/// Engine "typing" (keyboard): một người gõ bàn phím đều tay — từng cụm phím theo nhịp từ, phím cách đục và dài hơn, thỉnh thoảng
/// xóa vài phím, có lúc dừng nghĩ vài giây (docs/04b mục 9).
///
/// Mỗi phím trong bảng 30 phím có bộ cộng hưởng riêng (tần số, Q, độ tắt, pan) nên nghe hơi khác nhau; một lần nhấn gồm tiếng click
/// (nhiễu × Hann 2 ms qua highpass), thân (nhiễu × bao hình ngắn qua bandpass) và tiếng chạm đáy (sine trầm); 50–90 ms sau là tiếng nhả
/// nhỏ hơn nhiều. Khoảng giữa hai phím theo phân phối log-chuẩn nên không đều như máy.
public final class TypingEngine: SoundGenerator {
    private static let keyCount = 30
    private static let spaceKey = 28
    private static let backspaceKey = 29
    private static let voicePool = 12

    private struct Key {
        var f: Float = 2000
        var q: Float = 6
        var decay: Float = 0.008
        var pan: Float = 0
        var thumpHz: Float = 220
    }

    private struct Hit {
        var bp = Biquad()
        var hp = Biquad()
        var body = ExpDecay()
        var thump = SineOsc(sampleRate: 48_000)
        var thumpEnv = ExpDecay()
        var clickPos = 0
        var clickLen = 1
        var click2At = -1                    // phím cách: tiếng click thứ hai
        var clickAmp: Float = 0.5
        var bodyAmp: Float = 1
        var thumpAmp: Float = 0.3
        var releaseKind = false              // tiếng nhả: chỉ có click qua bandpass
        var panL: Float = 0.7, panR: Float = 0.7
        var left = 0                         // số mẫu còn chạy
        var amp: Float = 1
        // lịch nhả
        var releaseIn: Float = -1
        var key = 0
        var pressAmp: Float = 1
    }

    private struct State {
        var rng: Rng
        var ctl = 0
        var tick = 0
        var noise: WhiteNoise
        var timer: Float = 0.5               // giây tới phím kế
        var wordLeft = 0
        var lastKey = 10
        var backspacesLeft = 0
        var mode = 0                         // 0 đang gõ từ, 1 chờ phím cách, 2 xóa, 3 nghỉ sau từ
        var thinkIn: Float = 15
        var keys = 0
        var activeVoices = 0
    }

    private let sr: Float
    private let sampleRate: Double
    private let seed: UInt64
    private let targets: UnsafeMutablePointer<Float>      // 0 pace
    private let table: UnsafeMutablePointer<Key>
    private let hits: UnsafeMutablePointer<Hit>
    private let hann: LifeTable
    private let room: LifeRoom
    private let s: UnsafeMutablePointer<State>
    private let outputGain: Float = 1.3
    /// Âm gõ phím lấy đỉnh −3 dBFS làm mục tiêu: tiếng nào to hơn thì bị ép mềm về trần −3 dBFS (0,708) nên đỉnh các seed sát nhau.
    private let ceiling: Float = 0.708

    /// Số lần nhấn phím (kể cả phím cách và xóa).
    var debugKeyCount: Int { s.pointee.keys }
    var debugEventCount: Int { s.pointee.keys }

    public init(config: GeneratorConfig) {
        sampleRate = config.sampleRate
        sr = Float(config.sampleRate)
        seed = config.seed
        targets = .allocate(capacity: 1)
        targets[0] = LifeMath.clamp(config.value("pace", 0.5), 0, 1)
        table = .allocate(capacity: TypingEngine.keyCount)
        table.initialize(repeating: Key(), count: TypingEngine.keyCount)
        hits = .allocate(capacity: TypingEngine.voicePool)
        hits.initialize(repeating: Hit(), count: TypingEngine.voicePool)
        hann = LifeTable(count: 128) { x in 0.5 - 0.5 * cosf(2 * Float.pi * x) }
        room = LifeRoom(sampleRate: config.sampleRate, size: 0.2, decayS: 0.3, damping: 0.6, mix: 0.1, lowCutHz: 300)
        s = .allocate(capacity: 1)
        s.initialize(to: State(rng: Rng(seed: Rng.derive(config.seed, 0)), noise: WhiteNoise(seed: Rng.derive(config.seed, 1))))
        setup()
    }

    deinit {
        s.deinitialize(count: 1)
        s.deallocate()
        table.deallocate()
        hits.deinitialize(count: TypingEngine.voicePool)
        hits.deallocate()
        targets.deallocate()
    }

    public func setParameter(_ key: String, value: Float) {
        guard value.isFinite else { return }
        if key == "pace" { targets[0] = LifeMath.clamp(value, 0, 1) }
    }

    public func reset() {
        s.pointee = State(rng: Rng(seed: Rng.derive(seed, 0)), noise: WhiteNoise(seed: Rng.derive(seed, 1)))
        hits.update(repeating: Hit(), count: TypingEngine.voicePool)
        room.reset()
        setup()
    }

    func debugSmoothed(_ key: String) -> Float { key == "pace" ? targets[0] : 0 }

    private func setup() {
        var rng = Rng(seed: Rng.derive(seed, 2))
        for k in 0..<TypingEngine.keyCount {
            table[k].f = rng.range(1000, 3000)
            table[k].q = rng.range(4, 8)
            table[k].decay = rng.range(0.006, 0.012)
            table[k].pan = -0.3 + 0.6 * Float(k) / 29
            table[k].thumpHz = rng.range(180, 260)
        }
        table[TypingEngine.spaceKey].f = rng.range(700, 900)
        table[TypingEngine.spaceKey].q = 2.5
        table[TypingEngine.spaceKey].decay = 0.025
        table[TypingEngine.backspaceKey].decay = 0.009
        let st = s
        st.pointee.timer = rng.range(0.3, 1.2)
        st.pointee.thinkIn = rng.range(10, 30)
        st.pointee.wordLeft = 0
        st.pointee.mode = 0
        for i in 0..<TypingEngine.voicePool { hits[i].thump = SineOsc(sampleRate: sampleRate, phase: rng.uniform()) }
    }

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

    // MARK: Nhịp gõ

    private func nextInterval(pace: Float) -> Float {
        let st = s
        let median = (300 - 190 * pace) / 1000
        return median * expf(0.35 * st.pointee.rng.gaussian())
    }

    private func pickKey() -> Int {
        let st = s
        var key: Int
        if st.pointee.rng.chance(0.6) {
            key = st.pointee.lastKey + Int(st.pointee.rng.range(-8, 9))
            key = min(max(key, 0), 27)
        } else {
            key = Int(st.pointee.rng.range(0, 28))
        }
        st.pointee.lastKey = key
        return key
    }

    private func newWordLength() -> Int {
        let lengths = (3, 4, 4, 5, 5, 5, 6, 7, 8)
        let pick = Int(s.pointee.rng.range(0, 9))
        switch pick {
        case 0: return lengths.0
        case 1: return lengths.1
        case 2: return lengths.2
        case 3: return lengths.3
        case 4: return lengths.4
        case 5: return lengths.5
        case 6: return lengths.6
        case 7: return lengths.7
        default: return lengths.8
        }
    }

    private func control() {
        let st = s
        let dt = Float(LifeConst.controlBlock) / sr
        let pace = targets[0]
        // tiếng nhả của các phím đã nhấn
        for i in 0..<TypingEngine.voicePool where hits[i].releaseIn >= 0 {
            hits[i].releaseIn -= dt
            if hits[i].releaseIn < 0 { releaseHit(i) }
        }
        st.pointee.thinkIn -= dt
        st.pointee.timer -= dt
        while st.pointee.timer <= 0 {
            switch st.pointee.mode {
            case 0:           // gõ các phím trong từ
                if st.pointee.wordLeft == 0 { st.pointee.wordLeft = newWordLength() }
                press(pickKey(), pace: pace)
                st.pointee.wordLeft -= 1
                if st.pointee.wordLeft == 0 { st.pointee.mode = 1 }
                st.pointee.timer += nextInterval(pace: pace)
            case 1:           // phím cách
                press(TypingEngine.spaceKey, pace: pace)
                if st.pointee.rng.chance(0.08) {
                    st.pointee.mode = 2
                    st.pointee.backspacesLeft = 2 + Int(st.pointee.rng.range(0, 3))
                    st.pointee.timer += 0.2
                } else {
                    st.pointee.mode = 3
                    st.pointee.timer += nextInterval(pace: pace)
                }
            case 2:           // xóa liên tiếp, cách khoảng 90 ms
                press(TypingEngine.backspaceKey, pace: pace)
                st.pointee.backspacesLeft -= 1
                if st.pointee.backspacesLeft <= 0 { st.pointee.mode = 3 }
                st.pointee.timer += 0.09 * (1 + 0.15 * st.pointee.rng.bipolar())
            default:          // nghỉ sau từ, thỉnh thoảng nghỉ nghĩ 2–6 giây
                var pause = st.pointee.rng.range(0.2, 0.5) * (1.3 - 0.6 * pace)
                if st.pointee.thinkIn <= 0 {
                    pause += st.pointee.rng.range(2, 6)
                    st.pointee.thinkIn = st.pointee.rng.range(10, 30)
                }
                st.pointee.mode = 0
                st.pointee.timer += pause
            }
        }
    }

    private func setLeft(_ v: Int, _ n: Int) {
        if hits[v].left == 0 { s.pointee.activeVoices += 1 }
        hits[v].left = n
    }

    /// Chọn giọng: rảnh trước, hết thì cướp giọng còn ít mẫu nhất.
    private func takeVoice() -> Int {
        var best = 0
        var fewest = Int.max
        for i in 0..<TypingEngine.voicePool {
            if hits[i].left == 0 && hits[i].releaseIn < 0 { return i }
            let score = hits[i].left
            if score < fewest { fewest = score; best = i }
        }
        return best
    }

    private func press(_ key: Int, pace: Float) {
        let st = s
        let v = takeVoice()
        let k = table[key]
        let amp = 1 + 0.15 * st.pointee.rng.bipolar()
        let gains = Panner.gains(pan: k.pan)
        hits[v].key = key
        hits[v].panL = gains.left
        hits[v].panR = gains.right
        hits[v].amp = amp
        hits[v].releaseKind = false
        hits[v].bp.setBandpass(k.f, q: k.q, sampleRate: sampleRate)
        hits[v].bp.reset()
        hits[v].hp.setHighpass(2000, q: 0.707, sampleRate: sampleRate)
        hits[v].hp.reset()
        hits[v].body.trigger(attackMs: 0.3, decayS: k.decay, peak: 1, sampleRate: sampleRate)
        hits[v].bodyAmp = 24
        hits[v].thump.setFrequency(k.thumpHz)
        hits[v].thumpEnv.trigger(attackMs: 1, decayS: 0.01, peak: 1, sampleRate: sampleRate)
        hits[v].thumpAmp = key == TypingEngine.spaceKey ? 0.2 : 0.12
        hits[v].clickPos = 0
        hits[v].clickLen = max(Int(0.002 * sr), 2)
        hits[v].clickAmp = 0.15
        hits[v].click2At = key == TypingEngine.spaceKey ? Int(0.008 * sr) : -1
        setLeft(v, Int((key == TypingEngine.spaceKey ? 0.12 : 0.045) * sr))
        hits[v].releaseIn = st.pointee.rng.range(0.05, 0.09)
        st.pointee.keys += 1
    }

    private func releaseHit(_ v: Int) {
        let st = s
        let k = table[hits[v].key]
        hits[v].releaseKind = true
        hits[v].bp.setBandpass(1.3 * k.f, q: k.q, sampleRate: sampleRate)
        hits[v].bp.reset()
        hits[v].clickPos = 0
        hits[v].clickLen = max(Int(0.002 * sr), 2)
        hits[v].clickAmp = 1.75
        hits[v].click2At = -1
        setLeft(v, Int(0.02 * sr))
        hits[v].releaseIn = -1
        hits[v].amp = 1 + 0.15 * st.pointee.rng.bipolar()
    }

    @inline(__always) private func softLimit(_ x: Float) -> Float {
        let a = abs(x)
        let knee = ceiling * 0.6
        if a <= knee { return x }
        let y = knee + (ceiling - knee) * SoftClip.process((a - knee) / (ceiling - knee))
        return x < 0 ? -y : y
    }

    // MARK: Per-sample

    private func process(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        let st = s
        for i in 0..<n {
            var l: Float = 0, r: Float = 0
            if st.pointee.activeVoices > 0 {
                let x = st.pointee.noise.next()
                for v in 0..<TypingEngine.voicePool where hits[v].left > 0 {
                    var y: Float = 0
                    // click: nhiễu × Hann 2 ms (phím cách có thêm click thứ hai sau 8 ms)
                    var cp = hits[v].clickPos
                    if hits[v].click2At >= 0 && hits[v].clickPos == hits[v].clickLen && hits[v].click2At > 0 {
                        hits[v].click2At -= 1
                        if hits[v].click2At == 0 { cp = 0; hits[v].clickPos = 0; hits[v].click2At = -1 }
                    }
                    if cp < hits[v].clickLen {
                        let c = x * hann.at(Float(cp) / Float(hits[v].clickLen)) * hits[v].clickAmp * 3
                        y += hits[v].releaseKind ? hits[v].bp.process(c) : hits[v].hp.process(c)
                        hits[v].clickPos = cp + 1
                    } else if hits[v].releaseKind {
                        _ = hits[v].bp.process(0)
                    }
                    if !hits[v].releaseKind {
                        // thân: nhiễu × bao hình ngắn qua bandpass; chạm đáy: sine trầm
                        y += hits[v].bp.process(x * hits[v].body.next()) * hits[v].bodyAmp
                        y += hits[v].thump.next() * hits[v].thumpEnv.next() * hits[v].thumpAmp
                    }
                    y *= hits[v].amp
                    l += y * hits[v].panL
                    r += y * hits[v].panR
                    hits[v].left -= 1
                    if hits[v].left == 0 { st.pointee.activeVoices -= 1 }
                }
            }
            let (wl, wr) = room.process(l * outputGain, r * outputGain)
            left[i] = LifePeak.limit(softLimit(wl))
            right[i] = LifePeak.limit(softLimit(wr))
        }
    }
}
