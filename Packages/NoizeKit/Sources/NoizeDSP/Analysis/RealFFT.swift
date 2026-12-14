import Accelerate
import Foundation

// Owner: noize-dsp. Internal FFT helpers for Analysis (tests, scripts, spectrum tap). Allocates; never on the render thread.

/// Real FFT of a fixed power-of-two size using vDSP (packed split-complex format).
/// Scaling follows vDSP: forward = 2 × DFT; inverse(forward(x)) = 2N · x.
final class RealFFT {
    let size: Int
    let half: Int
    private let log2n: vDSP_Length
    private let setup: FFTSetup

    init(size: Int) {
        precondition(size >= 4 && size & (size - 1) == 0, "FFT size must be a power of two ≥ 4")
        self.size = size
        half = size / 2
        var bits: vDSP_Length = 0
        while (1 << bits) < size { bits += 1 }
        log2n = bits
        guard let made = vDSP_create_fftsetup(bits, FFTRadix(kFFTRadix2)) else {
            fatalError("vDSP_create_fftsetup failed for size \(size)")
        }
        setup = made
    }

    deinit {
        vDSP_destroy_fftsetup(setup)
    }

    /// Forward transform of `input` (`size` real samples) into `real`/`imag` (`half` values each).
    /// real[0] holds DC, imag[0] holds Nyquist (both × 2).
    func forward(_ input: UnsafePointer<Float>, real: UnsafeMutablePointer<Float>, imag: UnsafeMutablePointer<Float>) {
        var split = DSPSplitComplex(realp: real, imagp: imag)
        input.withMemoryRebound(to: DSPComplex.self, capacity: half) { complex in
            vDSP_ctoz(complex, 2, &split, 1, vDSP_Length(half))
        }
        vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
    }

    /// Inverse transform of a packed spectrum into `output` (`size` real samples). Destroys `real`/`imag`.
    func inverse(real: UnsafeMutablePointer<Float>, imag: UnsafeMutablePointer<Float>, output: UnsafeMutablePointer<Float>) {
        var split = DSPSplitComplex(realp: real, imagp: imag)
        vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_INVERSE))
        output.withMemoryRebound(to: DSPComplex.self, capacity: half) { complex in
            vDSP_ztoc(&split, 1, complex, 2, vDSP_Length(half))
        }
    }

    static func nextPowerOfTwo(_ n: Int) -> Int {
        var p = 1
        while p < n { p <<= 1 }
        return p
    }
}

/// Linear cross-correlation c[lag] = Σ a[i] · b[i + lag] by FFT.
enum Correlation {
    /// Returns c for lag in `-(a.count − 1) ... (b.count − 1)`, indexed `lag + a.count − 1`.
    static func full(_ a: UnsafeBufferPointer<Float>, _ b: UnsafeBufferPointer<Float>) -> [Float] {
        let na = a.count, nb = b.count
        guard na > 0, nb > 0 else { return [] }
        let n = RealFFT.nextPowerOfTwo(na + nb - 1)
        let fft = RealFFT(size: n)
        let half = n / 2
        let work = UnsafeMutablePointer<Float>.allocate(capacity: n)
        let ar = UnsafeMutablePointer<Float>.allocate(capacity: half)
        let ai = UnsafeMutablePointer<Float>.allocate(capacity: half)
        let br = UnsafeMutablePointer<Float>.allocate(capacity: half)
        let bi = UnsafeMutablePointer<Float>.allocate(capacity: half)
        defer {
            work.deallocate(); ar.deallocate(); ai.deallocate(); br.deallocate(); bi.deallocate()
        }
        work.initialize(repeating: 0, count: n)
        if let base = a.baseAddress { work.update(from: base, count: na) }
        fft.forward(work, real: ar, imag: ai)
        work.update(repeating: 0, count: n)
        if let base = b.baseAddress { work.update(from: base, count: nb) }
        fft.forward(work, real: br, imag: bi)
        multiplyConjugate(ar, ai, into: br, bi, half: half)
        fft.inverse(real: br, imag: bi, output: work)
        let scale = 1 / Float(4 * n)
        var result = [Float](repeating: 0, count: na + nb - 1)
        for lag in -(na - 1)...(nb - 1) {
            let index = lag >= 0 ? lag : n + lag
            result[lag + na - 1] = work[index] * scale
        }
        return result
    }

    /// (br + i·bi) ← conj(ar + i·ai) · (br + i·bi) in vDSP packed format (index 0 = DC and Nyquist, both real).
    static func multiplyConjugate(_ ar: UnsafePointer<Float>, _ ai: UnsafePointer<Float>,
                                  into br: UnsafeMutablePointer<Float>, _ bi: UnsafeMutablePointer<Float>, half: Int) {
        br[0] = ar[0] * br[0]
        bi[0] = ai[0] * bi[0]
        for k in 1..<half {
            let re = ar[k] * br[k] + ai[k] * bi[k]
            let im = ar[k] * bi[k] - ai[k] * br[k]
            br[k] = re
            bi[k] = im
        }
    }
}
