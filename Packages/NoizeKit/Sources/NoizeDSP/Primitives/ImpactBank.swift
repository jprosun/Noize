import Foundation
import simd

/// Va chạm ngắn: tràng ồn (lên, tắt T60) cộng một xung, đi qua bộ cộng hưởng hai cực (một cực phức) ở tần số và Q
/// cho trước rồi pan. Dùng cho tiếng giọt chạm bề mặt, tóe nước, gõ kính, tiếng ly tách, tiếng bánh xe chạm ray.
/// Tám va chạm chạy song song trong một làn SIMD; ồn của từng làn là xorshift32 riêng, xác định theo seed.
/// Đầu ra là phần ảo của bộ cộng hưởng nên tiếng ngân bắt đầu từ 0 (không lách cách khi kích bằng xung).
public final class ImpactBank {
    private let groups: Int
    private let fs: Float
    private let zr: UnsafeMutablePointer<SIMD8<Float>>
    private let zi: UnsafeMutablePointer<SIMD8<Float>>
    private let pr: UnsafeMutablePointer<SIMD8<Float>>
    private let pi: UnsafeMutablePointer<SIMD8<Float>>
    private let env: UnsafeMutablePointer<SIMD8<Float>>
    private let envK: UnsafeMutablePointer<SIMD8<Float>>
    private let att: UnsafeMutablePointer<SIMD8<Float>>
    private let attK: UnsafeMutablePointer<SIMD8<Float>>
    private let gl: UnsafeMutablePointer<SIMD8<Float>>
    private let gr: UnsafeMutablePointer<SIMD8<Float>>
    private let noise: UnsafeMutablePointer<SIMD8<UInt32>>
    private let end: UnsafeMutablePointer<Int>
    private let live: UnsafeMutablePointer<Int>
    private let busL: UnsafeMutablePointer<SIMD8<Float>>
    private let busR: UnsafeMutablePointer<SIMD8<Float>>
    private let seed: UInt64
    private static let chunk = 64
    private var time = 0

    /// Số va chạm đang kêu.
    public private(set) var activeCount = 0

    /// `capacity` làm tròn lên bội của 8.
    public init(capacity: Int, sampleRate: Double, seed: UInt64) {
        groups = max(1, (capacity + 7) / 8)
        fs = Float(max(sampleRate, 1))
        self.seed = seed
        let count = groups
        func lanes() -> UnsafeMutablePointer<SIMD8<Float>> {
            let p = UnsafeMutablePointer<SIMD8<Float>>.allocate(capacity: count)
            p.initialize(repeating: SIMD8<Float>(), count: count)
            return p
        }
        zr = lanes(); zi = lanes(); pr = lanes(); pi = lanes(); env = lanes(); envK = lanes()
        att = lanes(); attK = lanes(); gl = lanes(); gr = lanes()
        noise = .allocate(capacity: groups)
        noise.initialize(repeating: SIMD8<UInt32>(), count: groups)
        end = .allocate(capacity: groups * 8)
        end.initialize(repeating: 0, count: groups * 8)
        live = .allocate(capacity: groups)
        live.initialize(repeating: 0, count: groups)
        busL = .allocate(capacity: ImpactBank.chunk)
        busL.initialize(repeating: SIMD8<Float>(), count: ImpactBank.chunk)
        busR = .allocate(capacity: ImpactBank.chunk)
        busR.initialize(repeating: SIMD8<Float>(), count: ImpactBank.chunk)
        seedNoise()
    }

    deinit {
        for p in [zr, zi, pr, pi, env, envK, att, attK, gl, gr] { p.deallocate() }
        noise.deallocate()
        end.deallocate()
        live.deallocate()
        busL.deallocate()
        busR.deallocate()
    }

    /// Một va chạm. `amplitude`: mức đỉnh của tràng ồn sau cộng hưởng (xấp xỉ); `click` −1…1: biên độ xung kích thêm, dấu là chiều xung
    /// (tỉ lệ với `amplitude`), cho tiếng ngân rõ cao độ; `attackMs`, `decayMs` (T60) là bao hình tràng ồn.
    public func trigger(frequencyHz: Float, q: Float, amplitude: Float, attackMs: Float, decayMs: Float,
                        click: Float, pan: Float) {
        guard amplitude.isFinite, frequencyHz.isFinite, q.isFinite, amplitude > 1e-6 else { return }
        let f = min(max(frequencyHz, 20), 0.45 * fs)
        let qq = min(max(q, 0.3), 400)
        var slot = -1
        var earliest = Int.max
        for k in 0..<(groups * 8) {
            let e = end[k]
            if e <= time { slot = k; break }
            if e < earliest { earliest = e; slot = k }
        }
        guard slot >= 0 else { return }
        let g = slot >> 3, l = slot & 7
        if end[slot] == 0 {
            live[g] += 1
            activeCount += 1
        }
        let r = expf(-Float.pi * f / (qq * fs))
        let (cw, sw) = FastMath.unitRotor(2 * Float.pi * f / fs)
        pr[g][l] = r * cw
        pi[g][l] = r * sw
        // Phần ảo của cực phức: độ lợi đỉnh xấp xỉ 1 / (2 (1 − r)) → bù để tràng ồn có mức gần `amplitude`.
        let norm = min(1, 2 * (1 - r))
        let c = min(max(click, -1), 1)
        zr[g][l] += amplitude * c
        env[g][l] = amplitude * norm * 1.7
        let burst = max(decayMs, 0.05)
        envK[g][l] = expf(-6.907_755 / (burst * 1e-3 * fs))
        if attackMs > 0.01 {
            att[g][l] = 1
            attK[g][l] = expf(-1000 / (attackMs * fs))
        } else {
            att[g][l] = 0
            attK[g][l] = 0
        }
        let p = FastMath.pan(pan)
        gl[g][l] = p.left
        gr[g][l] = p.right
        let ringT60 = 6.91 * qq / (Float.pi * f)
        let life = max(attackMs, 0) * 3e-3 + burst * 1e-3 + ringT60 * 1.5
        end[slot] = time + max(1, Int(min(life, 4) * fs))
    }

    /// CỘNG va chạm vào `left`, `right`.
    public func render(addingTo left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        var done = 0
        while done < frameCount {
            // Dọn làn hết giờ chỉ ở mốc tuyệt đối bội 64: đầu ra không phụ thuộc cách chia khối.
            if time & (ImpactBank.chunk - 1) == 0 { retire() }
            let n = min(ImpactBank.chunk - (time & (ImpactBank.chunk - 1)), frameCount - done)
            if activeCount > 0 {
                renderChunk(left + done, right + done, n)
            }
            time += n
            done += n
        }
    }

    /// Về trạng thái như mới tạo (gieo lại ồn từng làn).
    public func reset() {
        for g in 0..<groups {
            zr[g] = SIMD8(); zi[g] = SIMD8(); env[g] = SIMD8(); att[g] = SIMD8(); gl[g] = SIMD8(); gr[g] = SIMD8()
            live[g] = 0
        }
        end.update(repeating: 0, count: groups * 8)
        activeCount = 0
        time = 0
        seedNoise()
    }

    private func seedNoise() {
        var rng = Rng(seed: seed)
        for g in 0..<groups {
            var v = SIMD8<UInt32>()
            for l in 0..<8 { v[l] = UInt32(truncatingIfNeeded: rng.next() >> 17) | 1 }
            noise[g] = v
        }
    }

    private func retire() {
        guard activeCount > 0 else { return }
        for g in 0..<groups where live[g] > 0 {
            for l in 0..<8 {
                let k = g * 8 + l
                if end[k] > 0 && end[k] <= time {
                    end[k] = 0
                    zr[g][l] = 0
                    zi[g][l] = 0
                    env[g][l] = 0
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
        let scale = SIMD8<Float>(repeating: 1 / 2_147_483_648)
        for g in 0..<groups where live[g] > 0 {
            var a = zr[g], b = zi[g], e = env[g], t = att[g], x = noise[g]
            let cr = pr[g], ci = pi[g], k = envK[g], tk = attK[g], pl = gl[g], pp = gr[g]
            for i in 0..<n {
                x ^= x &<< 13
                x ^= x &>> 17
                x ^= x &<< 5
                let w = SIMD8<Float>(SIMD8<Int32>(truncatingIfNeeded: x)) * scale
                t *= tk
                e *= k
                let drive = w * (e - e * t)
                let na = a * cr - b * ci + drive
                let nb = a * ci + b * cr
                a = na
                b = nb
                busL[i] += nb * pl
                busR[i] += nb * pp
            }
            // Bao hình đã tắt hẳn thì về 0, tránh số dưới chuẩn khi tiếng ngân còn kéo dài.
            e.replace(with: 0, where: e .< 1e-12)
            t.replace(with: 0, where: t .< 1e-12)
            zr[g] = a; zi[g] = b; env[g] = e; att[g] = t; noise[g] = x
        }
        for i in 0..<n {
            let a = busL[i].lowHalf + busL[i].highHalf
            left[i] += (a.lowHalf + a.highHalf).sum()
            let b = busR[i].lowHalf + busR[i].highHalf
            right[i] += (b.lowHalf + b.highHalf).sum()
        }
    }
}
