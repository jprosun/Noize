import Accelerate
import AVFoundation
import os

/// 64-band spectrum of the limiter output for the frequency graph (docs/03 mục 17).
/// Mono mix into a 2048-sample window, Hann, vDSP FFT, log bands 20 Hz…20 kHz clamped to −90…0 dB,
/// rise 0.3 / fall 0.1 smoothing, at most 30 updates per second of audio. All buffers are preallocated.
// Not NoizeDSP.SpectrumAnalyzer: its `magnitudesDb`/`logBands` return new arrays, and the tap thread must not
// allocate continuously (docs/03 mục 2). The math is the same.
final class SpectrumTap: @unchecked Sendable {
    static let bandCount = 64
    static let fftSize = 2048
    static let floorDb: Float = -90
    static let minHz: Float = 20
    static let maxHz: Float = 20_000
    static let maxUpdatesPerSecond = 30.0

    private let log2n: vDSP_Length = 11
    private let half = SpectrumTap.fftSize / 2
    private let setup: FFTSetup?
    private let window: UnsafeMutablePointer<Float>
    private let history: UnsafeMutablePointer<Float>
    private let windowed: UnsafeMutablePointer<Float>
    private let real: UnsafeMutablePointer<Float>
    private let imag: UnsafeMutablePointer<Float>
    private let magnitudes: UnsafeMutablePointer<Float>
    private let smoothed: UnsafeMutablePointer<Float>
    private let bandLow: UnsafeMutablePointer<Int>
    private let bandHigh: UnsafeMutablePointer<Int>
    private let output = OSAllocatedUnfairLock(initialState: [Float](repeating: SpectrumTap.floorDb, count: SpectrumTap.bandCount))
    // Tap thread only (configured on the control queue while no tap is installed).
    private var framesSinceUpdate = 0
    private var minFramesBetweenUpdates = 1600

    init() {
        let n = Self.fftSize
        setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))
        window = Self.allocate(n)
        history = Self.allocate(n)
        windowed = Self.allocate(n)
        real = Self.allocate(n / 2)
        imag = Self.allocate(n / 2)
        magnitudes = Self.allocate(n / 2)
        smoothed = Self.allocate(Self.bandCount)
        smoothed.update(repeating: Self.floorDb, count: Self.bandCount)
        bandLow = UnsafeMutablePointer<Int>.allocate(capacity: Self.bandCount)
        bandLow.initialize(repeating: 1, count: Self.bandCount)
        bandHigh = UnsafeMutablePointer<Int>.allocate(capacity: Self.bandCount)
        bandHigh.initialize(repeating: 1, count: Self.bandCount)
        for index in 0..<n {
            window[index] = Float(0.5 - 0.5 * cos(2 * Double.pi * Double(index) / Double(n)))
        }
    }

    deinit {
        if let setup { vDSP_destroy_fftsetup(setup) }
        for pointer in [window, history, windowed, real, imag, magnitudes, smoothed] {
            pointer.deallocate()
        }
        bandLow.deallocate()
        bandHigh.deallocate()
    }

    /// Control queue. Installs the tap on bus 0 of `node`.
    func install(on node: AVAudioNode, sampleRate: Double) {
        configure(sampleRate: sampleRate)
        node.installTap(onBus: 0, bufferSize: AVAudioFrameCount(Self.fftSize), format: nil) { [weak self] buffer, _ in
            self?.process(buffer)
        }
    }

    /// Control queue.
    func remove(from node: AVAudioNode) {
        node.removeTap(onBus: 0)
    }

    /// Any thread. A copy of the latest 64 bands; −90 everywhere before the first update.
    func current() -> [Float] {
        output.withLock { $0 }
    }

    private func configure(sampleRate: Double) {
        let n = Self.fftSize
        framesSinceUpdate = 0
        minFramesBetweenUpdates = max(1, Int(sampleRate / Self.maxUpdatesPerSecond))
        history.update(repeating: 0, count: n)
        let binHz = Float(sampleRate) / Float(n)
        let ratio = Self.maxHz / Self.minHz
        for band in 0..<Self.bandCount {
            let lower = Self.minHz * powf(ratio, Float(band) / Float(Self.bandCount))
            let upper = Self.minHz * powf(ratio, Float(band + 1) / Float(Self.bandCount))
            var low = Int(ceilf(lower / binHz))
            var high = Int(ceilf(upper / binHz)) - 1
            low = max(1, low)
            high = min(half - 1, high)
            if low > high {
                let center = sqrtf(lower * upper)
                let nearest = min(half - 1, max(1, Int((center / binHz).rounded())))
                low = nearest
                high = nearest
            }
            bandLow[band] = low
            bandHigh[band] = high
        }
    }

    /// Tap thread.
    private func process(_ buffer: AVAudioPCMBuffer) {
        guard let setup, let data = buffer.floatChannelData else { return }
        let n = Self.fftSize
        let frames = Int(buffer.frameLength)
        guard frames > 0 else { return }
        let left = data[0]
        let right = buffer.format.channelCount > 1 ? data[1] : data[0]
        if frames >= n {
            let offset = frames - n
            for index in 0..<n {
                history[index] = 0.5 * (left[offset + index] + right[offset + index])
            }
        } else {
            history.update(from: history + frames, count: n - frames)
            let start = n - frames
            for index in 0..<frames {
                history[start + index] = 0.5 * (left[index] + right[index])
            }
        }
        framesSinceUpdate += frames
        guard framesSinceUpdate >= minFramesBetweenUpdates else { return }
        framesSinceUpdate = 0

        vDSP_vmul(history, 1, window, 1, windowed, 1, vDSP_Length(n))
        var split = DSPSplitComplex(realp: real, imagp: imag)
        windowed.withMemoryRebound(to: DSPComplex.self, capacity: half) { complex in
            vDSP_ctoz(complex, 2, &split, 1, vDSP_Length(half))
        }
        vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
        vDSP_zvmags(&split, 1, magnitudes, 1, vDSP_Length(half))

        // A[k] = 2·√m[k]/n (a bin-centred sine of amplitude 1 reads 0 dB through the Hann window), power = A².
        let scale = 4 / Float(n * n)
        for band in 0..<Self.bandCount {
            let low = bandLow[band]
            let high = bandHigh[band]
            var power: Float = 0
            for bin in low...high {
                power += magnitudes[bin] * scale
            }
            power /= Float(high - low + 1)
            let level = min(0, max(Self.floorDb, 10 * log10f(max(power, 1e-18))))
            let old = smoothed[band]
            let rate: Float = level > old ? 0.3 : 0.1
            smoothed[band] = old + rate * (level - old)
        }
        let bands = smoothed
        output.withLockUnchecked { values in
            for band in 0..<SpectrumTap.bandCount {
                values[band] = bands[band]
            }
        }
    }

    private static func allocate(_ count: Int) -> UnsafeMutablePointer<Float> {
        let pointer = UnsafeMutablePointer<Float>.allocate(capacity: count)
        pointer.initialize(repeating: 0, count: count)
        return pointer
    }
}
