import Foundation
import simd

/// Bọt khí trong chất lỏng theo mô hình van den Doel (2005, "Physically based models for liquid sounds"):
/// mỗi bọt là một sine tắt dần ở tần số Minnaert của bán kính, hệ số tắt `d = 0,043 f + 0,0014 f^1,5` (1/giây),
/// cao độ trượt lên `f(t) = f0 (1 + ξ d t)` khi bọt nổi và co lại. Tám bọt chạy song song trong một làn SIMD;
/// chirp tuyến tính đúng bằng cách quay bước quay mỗi mẫu (không gọi sin/cos trong render).
/// Bọt bắt đầu ở mẫu đầu tiên của lần `render` kế tiếp, nên engine muốn đúng mẫu thì chia đoạn render tại thời điểm sự kiện.
public final class BubbleBank {
    private let groups: Int
    private let fs: Float
    // Trạng thái từng làn: z = (re, im) là dao động đã nhân biên độ; s = bước quay (đã gồm hệ số tắt);
    // c = quay bước quay (chirp); att = phần còn lại của pha lên; gl, gr = độ lợi pan.
    private let re: UnsafeMutablePointer<SIMD8<Float>>
    private let im: UnsafeMutablePointer<SIMD8<Float>>
    private let sre: UnsafeMutablePointer<SIMD8<Float>>
    private let sim: UnsafeMutablePointer<SIMD8<Float>>
    private let cre: UnsafeMutablePointer<SIMD8<Float>>
    private let cim: UnsafeMutablePointer<SIMD8<Float>>
    private let att: UnsafeMutablePointer<SIMD8<Float>>
    private let attK: UnsafeMutablePointer<SIMD8<Float>>
    private let gl: UnsafeMutablePointer<SIMD8<Float>>
    private let gr: UnsafeMutablePointer<SIMD8<Float>>
    /// Mẫu tuyệt đối mà làn hết nghe được (dưới khoảng −90 dB so với lúc đầu).
    private let end: UnsafeMutablePointer<Int>
    private let live: UnsafeMutablePointer<Int>
    private let busL: UnsafeMutablePointer<SIMD8<Float>>
    private let busR: UnsafeMutablePointer<SIMD8<Float>>
    private static let chunk = 64
    private var time = 0

    /// Số bọt đang kêu.
    public private(set) var activeCount = 0

    /// `capacity` làm tròn lên bội của 8.
    public init(capacity: Int, sampleRate: Double) {
        groups = max(1, (capacity + 7) / 8)
        fs = Float(max(sampleRate, 1))
        func lanes() -> UnsafeMutablePointer<SIMD8<Float>> {
            let p = UnsafeMutablePointer<SIMD8<Float>>.allocate(capacity: max(1, (capacity + 7) / 8))
            p.initialize(repeating: SIMD8<Float>(), count: max(1, (capacity + 7) / 8))
            return p
        }
        re = lanes(); im = lanes(); sre = lanes(); sim = lanes(); cre = lanes(); cim = lanes()
        att = lanes(); attK = lanes(); gl = lanes(); gr = lanes()
        end = .allocate(capacity: groups * 8)
        end.initialize(repeating: 0, count: groups * 8)
        live = .allocate(capacity: groups)
        live.initialize(repeating: 0, count: groups)
        busL = .allocate(capacity: BubbleBank.chunk)
        busL.initialize(repeating: SIMD8<Float>(), count: BubbleBank.chunk)
        busR = .allocate(capacity: BubbleBank.chunk)
        busR.initialize(repeating: SIMD8<Float>(), count: BubbleBank.chunk)
    }

    deinit {
        for p in [re, im, sre, sim, cre, cim, att, attK, gl, gr] { p.deallocate() }
        end.deallocate()
        live.deallocate()
        busL.deallocate()
        busR.deallocate()
    }

    /// Tần số Minnaert (Hz) của bọt bán kính `radiusMM` (mm) trong nước ở áp suất khí quyển: 3,29 / r(m).
    @inline(__always)
    public static func minnaertHz(radiusMM: Float) -> Float { 3287 / max(radiusMM, 0.01) }

    /// Hệ số tắt biên độ (1/giây) của bọt kêu ở `frequencyHz`, theo van den Doel: 0,043 f + 0,0014 f^1,5.
    @inline(__always)
    public static func dampingPerSecond(frequencyHz f: Float) -> Float {
        let x = max(f, 1)
        return 0.043 * x + 0.0014 * x * x.squareRoot()
    }

    /// Bán kính rút từ luật lũy thừa p(r) ∝ r^(−exponent) trong [minMM, maxMM] bằng biến đều `u` ∈ [0, 1).
    @inline(__always)
    public static func powerLawRadius(minMM: Float, maxMM: Float, exponent: Float, u: Float) -> Float {
        let lo = max(minMM, 0.01), hi = max(maxMM, lo * 1.0001)
        if abs(exponent - 1) < 1e-3 { return lo * powf(hi / lo, u) }
        let k = 1 - exponent
        let a = powf(lo, k), b = powf(hi, k)
        return powf(a + u * (b - a), 1 / k)
    }

    /// Bọt bán kính `radiusMM`: tần số Minnaert, tắt theo van den Doel, cao độ trượt lên với hệ số `rise` (ξ, 0 = không trượt).
    public func trigger(radiusMM: Float, amplitude: Float, pan: Float, rise: Float = 0.1, attackMs: Float = 0.3) {
        let f = BubbleBank.minnaertHz(radiusMM: radiusMM)
        trigger(frequencyHz: f, dampingPerSecond: BubbleBank.dampingPerSecond(frequencyHz: f),
                amplitude: amplitude, pan: pan, rise: rise, attackMs: attackMs)
    }

    /// Dạng tổng quát: sine tắt dần `e^(−d t)` ở `frequencyHz`, trượt lên `f (1 + rise · d · t)`.
    public func trigger(frequencyHz: Float, dampingPerSecond: Float, amplitude: Float, pan: Float,
                        rise: Float = 0.1, attackMs: Float = 0.3) {
        guard amplitude.isFinite, frequencyHz.isFinite, amplitude > 1e-6 else { return }
        let f0 = min(max(frequencyHz, 20), 0.42 * fs)
        let d = min(max(dampingPerSecond, 0.5), fs)
        // Làn trống; hết thì lấy làn sắp tắt nhất.
        var slot = -1
        var earliest = Int.max
        for k in 0..<(groups * 8) {
            let e = end[k]
            if e <= time { slot = k; break }
            if e < earliest { earliest = e; slot = k }
        }
        guard slot >= 0 else { return }
        let g = slot >> 3, l = slot & 7
        if end[slot] == 0 {   // làn trống thật (làn đã hết giờ mà chưa dọn vẫn đang được đếm)
            live[g] += 1
            activeCount += 1
        }
        let w0 = 2 * Float.pi * f0 / fs
        let m = expf(-d / fs)
        let sigma = max(rise, 0) * d
        let dw = 2 * Float.pi * f0 * sigma / (fs * fs)
        let (c0, s0) = FastMath.unitRotor(w0)
        let ck = 1 / (1 + dw * dw).squareRoot()
        re[g][l] = amplitude
        im[g][l] = 0
        sre[g][l] = m * c0
        sim[g][l] = m * s0
        cre[g][l] = ck
        cim[g][l] = dw * ck
        if attackMs > 0 {
            att[g][l] = 1
            attK[g][l] = expf(-1000 / (attackMs * fs))
        } else {
            att[g][l] = 0
            attK[g][l] = 0
        }
        let p = FastMath.pan(pan)
        gl[g][l] = p.left
        gr[g][l] = p.right
        // Sống tới khi biên độ xuống 6e-5 tuyệt đối (khoảng −84 dBFS), tối đa 3 giây.
        let life = logf(max(amplitude, 6.1e-5) / 6e-5) / d
        end[slot] = time + max(1, Int(min(life, 3) * fs))
    }

    /// CỘNG bọt vào `left`, `right`.
    public func render(addingTo left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        var done = 0
        while done < frameCount {
            // Dọn làn hết giờ chỉ ở mốc tuyệt đối bội 64: đầu ra không phụ thuộc cách chia khối.
            if time & (BubbleBank.chunk - 1) == 0 { retire() }
            let n = min(BubbleBank.chunk - (time & (BubbleBank.chunk - 1)), frameCount - done)
            if activeCount > 0 {
                renderChunk(left + done, right + done, n)
            }
            time += n
            done += n
        }
    }

    /// Tắt mọi bọt, về trạng thái như mới tạo.
    public func reset() {
        for g in 0..<groups {
            re[g] = SIMD8(); im[g] = SIMD8(); gl[g] = SIMD8(); gr[g] = SIMD8(); att[g] = SIMD8()
            live[g] = 0
        }
        end.update(repeating: 0, count: groups * 8)
        activeCount = 0
        time = 0
    }

    private func retire() {
        guard activeCount > 0 else { return }
        for g in 0..<groups where live[g] > 0 {
            for l in 0..<8 {
                let k = g * 8 + l
                if end[k] > 0 && end[k] <= time {
                    end[k] = 0
                    re[g][l] = 0
                    im[g][l] = 0
                    gl[g][l] = 0
                    gr[g][l] = 0
                    live[g] -= 1
                    activeCount -= 1
                }
            }
        }
    }

    @inline(__always)
    private func renderChunk(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        let zero = SIMD8<Float>()
        for i in 0..<n {
            busL[i] = zero
            busR[i] = zero
        }
        for g in 0..<groups where live[g] > 0 {
            var zr = re[g], zi = im[g], sr = sre[g], si = sim[g]
            let cr = cre[g], ci = cim[g], k = attK[g], pl = gl[g], pr = gr[g]
            var a = att[g]
            for i in 0..<n {
                let nr = zr * sr - zi * si
                let ni = zr * si + zi * sr
                zr = nr
                zi = ni
                let tr = sr * cr - si * ci
                let ti = sr * ci + si * cr
                sr = tr
                si = ti
                a *= k
                let v = ni - ni * a
                busL[i] += v * pl
                busR[i] += v * pr
            }
            a.replace(with: 0, where: a .< 1e-12)
            re[g] = zr; im[g] = zi; sre[g] = sr; sim[g] = si; att[g] = a
        }
        for i in 0..<n {
            let a = busL[i].lowHalf + busL[i].highHalf
            left[i] += (a.lowHalf + a.highHalf).sum()
            let b = busR[i].lowHalf + busR[i].highHalf
            right[i] += (b.lowHalf + b.highHalf).sum()
        }
    }
}
