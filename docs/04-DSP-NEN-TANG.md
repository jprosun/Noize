# Noize · Nền tảng DSP

<!-- Mục "API bắt buộc" do lead viết và là hợp đồng giữa noize-dsp và ba agent âm: giữ nguyên tên và chữ ký. -->

## API bắt buộc

noize-dsp viết các kiểu dưới đây trong `Sources/NoizeDSP/Primitives/`, `Chain/`, `Analysis/`. Ba agent âm chỉ dùng các kiểu này (cộng code riêng trong file engine của mình). Mọi kiểu dùng trong `render` đều là `struct` hoặc `final class` cấp phát sẵn, không cấp phát khi xử lý.

```swift
// Primitives/Random.swift
public struct Rng {                                   // xoshiro256**, xác định theo seed
    public init(seed: UInt64)
    public mutating func next() -> UInt64
    public mutating func uniform() -> Float           // [0, 1)
    public mutating func bipolar() -> Float           // [−1, 1)
    public mutating func gaussian() -> Float          // trung bình 0, độ lệch 1
    public mutating func exponential(mean: Float) -> Float
    public mutating func range(_ lo: Float, _ hi: Float) -> Float
    public mutating func chance(_ probability: Float) -> Bool
    /// Seed con thứ `index` cho từng nguồn ngẫu nhiên, từng giọng: splitmix64(seed &+ index &* 0x9E3779B97F4A7C15).
    public static func derive(_ seed: UInt64, _ index: UInt64) -> UInt64
}
public func fnv1a64(_ text: String) -> UInt64           // FNV-1a 64 bit trên byte UTF-8; dùng tạo seed của lớp

// Primitives/Noise.swift — đầu ra xấp xỉ RMS −20 dBFS
public struct WhiteNoise  { public init(seed: UInt64); public mutating func next() -> Float }
public struct PinkNoise   { public init(seed: UInt64); public mutating func next() -> Float }   // −3 dB/quãng tám
public struct BrownNoise  { public init(seed: UInt64); public mutating func next() -> Float }   // −6 dB/quãng tám
public struct VelvetNoise { public init(seed: UInt64, density: Float, sampleRate: Double); public mutating func setDensity(_ density: Float); public mutating func next() -> Float }

// Primitives/Filters.swift
public struct OnePole {
    public init()
    public mutating func setLowpass(cutoffHz: Float, sampleRate: Double)
    public mutating func setHighpass(cutoffHz: Float, sampleRate: Double)
    public mutating func process(_ x: Float) -> Float
}
public struct Biquad {                                // RBJ cookbook, Direct Form II transposed
    public init()
    public mutating func setLowpass(_ hz: Float, q: Float, sampleRate: Double)
    public mutating func setHighpass(_ hz: Float, q: Float, sampleRate: Double)
    public mutating func setBandpass(_ hz: Float, q: Float, sampleRate: Double)   // đỉnh 0 dB
    public mutating func setNotch(_ hz: Float, q: Float, sampleRate: Double)
    public mutating func setPeak(_ hz: Float, q: Float, gainDb: Float, sampleRate: Double)
    public mutating func setLowShelf(_ hz: Float, gainDb: Float, sampleRate: Double)
    public mutating func setHighShelf(_ hz: Float, gainDb: Float, sampleRate: Double)
    public mutating func process(_ x: Float) -> Float
    public mutating func reset()
}
public struct SVF {                                   // Simper/Cytomic, an toàn khi điều biến nhanh
    public init()
    public mutating func set(cutoffHz: Float, q: Float, sampleRate: Double)
    public mutating func process(_ x: Float) -> (lp: Float, bp: Float, hp: Float)
}
public struct DCBlocker { public init(); public mutating func process(_ x: Float) -> Float }

// Primitives/Control.swift
public struct Smoother {                              // làm mượt tham số một cực
    public init(timeMs: Float, sampleRate: Double, initial: Float)
    public mutating func next(_ target: Float) -> Float
    public mutating func snap(_ value: Float)
}
public struct SineLFO {
    public init(rateHz: Float, sampleRate: Double, phase: Float = 0)
    public mutating func setRate(_ hz: Float)
    public mutating func next() -> Float              // −1…1
}
public struct RandomWalk {                            // đường cong ngẫu nhiên mượt (nội suy cosine)
    public init(seed: UInt64, sampleRate: Double, minPeriodS: Float, maxPeriodS: Float)
    public mutating func next() -> Float              // 0…1
}
public struct ExpDecay {                              // bao hình: lên tuyến tính, xuống hàm mũ
    public init()
    public mutating func trigger(attackMs: Float, decayS: Float, peak: Float, sampleRate: Double)
    public mutating func next() -> Float
    public mutating func release(timeMs: Float)       // tắt nhanh không lách cách (giọng bị dùng lại)
    public var isActive: Bool { get }
}
public struct PoissonClock {                          // sự kiện ngẫu nhiên với tần suất trung bình cho trước
    public init(seed: UInt64, sampleRate: Double)
    public mutating func setRate(_ eventsPerSecond: Float)
    public mutating func tick() -> Bool               // true nếu có sự kiện ở mẫu này
    public mutating func nextIntervalSamples() -> Int  // khoảng cách tới sự kiện kế (đếm ngược, rẻ hơn tick mỗi mẫu)
}

// Primitives/Oscillators.swift
public struct SineOsc {                               // pha Double; khoảng 2 ns mỗi mẫu
    public init(sampleRate: Double, phase: Float = 0) // phase 0…1
    public mutating func setFrequency(_ hz: Float)
    public mutating func next() -> Float
}
public final class PartialBank {                      // tổng hợp cộng cho chuông, kalimba, hộp nhạc
    public init(capacity: Int, sampleRate: Double)
    /// An toàn thời gian thực: ghi vào ô trống; hết ô thì thay partial yếu nhất.
    /// decayS là T60; beatHz > 0 = hai sine f ± beatHz/2, mỗi cái nửa biên độ; lên 2 ms từ pha sin 0; pan công suất không đổi.
    public func addPartial(frequencyHz: Float, amplitude: Float, decayS: Float, beatHz: Float, pan: Float)
    public func render(addingTo left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int)
    public var activeCount: Int { get }
}
public final class KarplusStrong {                    // dây gảy cho tanpura
    public init(maxDelaySamples: Int, sampleRate: Double)
    /// Gảy khi dây còn ngân sẽ khởi tạo lại đường trễ và cắt đuôi; cần ngân chồng thì dùng hai bộ cho một dây.
    public func pluck(frequencyHz: Float, brightness: Float, decayS: Float, amplitude: Float, rng: inout Rng)
    public func next() -> Float
}

// Primitives/Space.swift
public final class DelayLine {
    public init(maxSamples: Int)
    public func write(_ x: Float)
    public func read(delaySamples: Float) -> Float    // nội suy tuyến tính
}
public final class FDNReverb {                        // 8 đường trễ, ma trận Householder
    public init(sampleRate: Double, seed: UInt64)
    public func set(size: Float, decayS: Float, damping: Float, mix: Float)   // size, damping, mix: 0…1
    public func process(_ left: Float, _ right: Float) -> (Float, Float)
}
public enum Panner { public static func gains(pan: Float) -> (left: Float, right: Float) }   // công suất không đổi, kiểu cân bằng: không trộn trái vào phải
public enum SoftClip {
    public static func process(_ x: Float) -> Float   // dạng tanh, |đầu ra| < 1 với mọi đầu vào
    public static func ceiling(_ x: Float) -> Float   // trần mềm −1 dBFS (0,891), dùng chung cho mọi engine
}

// Chain/EventQueue.swift — một ghi, một đọc, không khóa
public struct AudioEvent {
    public var sampleTime: Double
    public var type: Int32                            // 1 = chuông, 2 = âm báo, 3 = hủy mọi chuông chờ
    public var a: Int32                               // chuông: 0 singing_bowl, 1 temple_bell, 2 gong, 3 chime; âm báo: 0 breatheIn, 1 breatheOut, 2 hold, 3 tick
    public var b: Float                               // cường độ 0…1
    public init(sampleTime: Double, type: Int32, a: Int32, b: Float)
}
public final class EventQueue {
    public init(capacity: Int)
    public func push(_ event: AudioEvent) -> Bool     // luồng chính hoặc hàng đợi điều khiển
    public func pop() -> AudioEvent?                  // luồng render
}

// Analysis/ — chỉ dùng trong test, script và tap phổ; được cấp phát
public enum SignalStats {
    public static func rmsDb(_ samples: [Float]) -> Float
    public static func peak(_ samples: [Float]) -> Float
    public static func dcOffset(_ samples: [Float]) -> Float
    public static func maxSampleJump(_ samples: [Float]) -> Float
    public static func gatedRmsDb(left: [Float], right: [Float], sampleRate: Double) -> Float          // khối 100 ms, cổng −50 dBFS
    public static func envelopeDb(_ samples: [Float], sampleRate: Double, windowMs: Double) -> [Float] // RMS theo cửa sổ
    public static func onsets(envelopeDb: [Float], windowMs: Double, riseDb: Float, minGapMs: Double) -> [Int] // chỉ số cửa sổ
    public static func bandEnergyFraction(_ samples: [Float], sampleRate: Double, lowHz: Float, highHz: Float) -> Float
    public static func maxNormalizedCrossCorrelation(_ a: [Float], _ b: [Float], maxLag: Int) -> Float
    public static func literalRepeatMax(_ samples: [Float], sampleRate: Double) -> Float   // dò lặp vòng, xem 04b mục chung
    public static func narrowPeakRun(_ samples: [Float], sampleRate: Double, lowHz: Float, highHz: Float) -> Double  // giây
}
public final class SpectrumAnalyzer {                 // vDSP, cửa sổ Hann
    public init(fftSize: Int)
    public func magnitudesDb(_ samples: UnsafePointer<Float>) -> [Float]
    public func logBands(_ magnitudesDb: [Float], count: Int, minHz: Float, maxHz: Float, sampleRate: Double) -> [Float]
    public static func slopeDbPerOctave(_ samples: [Float], sampleRate: Double, fromHz: Float, toHz: Float) -> Float
    public static func averageMagnitudesDb(_ samples: [Float], sampleRate: Double, fftSize: Int) -> [Float]  // Welch, Hann, chồng 50%
    public static func centroidHz(_ samples: [Float], sampleRate: Double) -> Float
    public static func octaveBandLevelsDb(_ samples: [Float], sampleRate: Double) -> [Float]   // 10 dải 31,5 Hz…16 kHz
    public static func peakFrequencyHz(_ samples: [Float], sampleRate: Double, nearHz: Float, searchHz: Float) -> Float  // nội suy parabol
}
public enum Loudness { public static func kWeightedDb(left: [Float], right: [Float], sampleRate: Double) -> Float }
public enum RenderHarness {
    /// `onBlock(i)` gọi trước khối thứ i, để test đổi tham số giữa chừng.
    public static func render(_ generator: SoundGenerator, sampleRate: Double, seconds: Double, blockSize: Int = 512,
                              onBlock: ((Int) -> Void)? = nil) -> (left: [Float], right: [Float])
}
public enum WavWriter { public static func write(left: [Float], right: [Float], sampleRate: Double, to url: URL) throws }
```

Giọng chuông và âm báo dùng chung cho BellNode (chủ sở hữu: noize-sound-tonal, file `Sources/NoizeDSP/Engines/BellVoice.swift`):

```swift
public final class BellVoice {
    public enum Kind { public static let singingBowl: Int32 = 0, templeBell: Int32 = 1, gong: Int32 = 2, chime: Int32 = 3 }
    public enum Cue { public static let breatheIn: Int32 = 0, breatheOut: Int32 = 1, hold: Int32 = 2, tick: Int32 = 3 }
    public init(sampleRate: Double)
    public func strike(kind: Int32, velocity: Float)  // 0 singing_bowl, 1 temple_bell, 2 gong, 3 chime
    public func cue(_ cue: Int32)                     // 0 breatheIn, 1 breatheOut, 2 hold, 3 tick
    /// CỘNG vào left, right (khác SoundGenerator là ghi đè).
    public func render(addingTo left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int)
    public var isSilent: Bool { get }
}
```

## Quy ước chung

| Mục | Quy ước |
|---|---|
| Kiểu số | `Float` (Float32) cho mẫu âm; `Double` cho pha dao động, đồng hồ mẫu, tính hệ số lọc rồi đổi sang `Float` |
| Kênh | Stereo, hai con trỏ riêng (không xen kẽ) |
| Mức ra của generator ở tham số mặc định | RMS khoảng −20 dBFS (0,1); đỉnh không quá −1 dBFS (0,89); DC dưới 0,001 |
| Tần số lấy mẫu | Lấy từ `GeneratorConfig.sampleRate`, không giả định 48 000. Mọi hằng số tính theo giây hoặc Hz rồi đổi sang mẫu |
| Nhịp điều khiển | Cập nhật tham số chậm (hệ số lọc, LFO, RandomWalk) mỗi 32 mẫu, đếm theo chỉ số mẫu tuyệt đối từ lúc tạo, không theo đầu khối. Nhờ vậy đầu ra không phụ thuộc cách chia khối |
| Làm mượt tham số | `Smoother` 20 ms trừ khi công thức của engine ghi khác |
| Seed của lớp | `fnv1a64(soundID) &+ UInt64(chỉ số lớp) &* 0x9E3779B97F4A7C15` (chỉ số lớp = vị trí trong `mix.layers`; công thức và giá trị kiểm tra trong 05-DU-LIEU.md). Luồng ngẫu nhiên con thứ k của một engine: `Rng(seed: Rng.derive(seed, k))` |
| Xác định | Cùng seed, cùng tham số, cùng tần số lấy mẫu thì ra cùng chuỗi mẫu, bất kể kích thước khối |

```swift
// Primitives/Random.swift — dùng ngoài luồng render
public func fnv1a64(_ text: String) -> UInt64 {
    var hash: UInt64 = 0xcbf29ce484222325
    for byte in text.utf8 { hash ^= UInt64(byte); hash = hash &* 0x100000001b3 }
    return hash
}
```

### Luật thời gian thực, nhắc lại

Trong `render` và mọi hàm nó gọi: không cấp phát, không khóa, không `print`, không Objective-C, không file; không `Array`, `Dictionary`, `String`; bộ đệm là `UnsafeMutablePointer<Float>` cấp phát sẵn; chống denormal bằng cách cộng 1e-20 vào trạng thái hồi tiếp. Hàm toán (`sinf`, `cosf`, `expf`, `logf`, `tanf`, `sqrtf`, `powf`) được phép. Chi tiết ở `06-KIEN-TRUC.md`.

## Thuật toán từng primitive

### Rng: xoshiro256** seed bằng splitmix64

```swift
@inline(__always) func rotl(_ x: UInt64, _ k: UInt64) -> UInt64 { (x << k) | (x >> (64 &- k)) }

func splitmix64(_ x: inout UInt64) -> UInt64 {
    x &+= 0x9E3779B97F4A7C15
    var z = x
    z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
    z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
    return z ^ (z >> 31)
}

// init(seed:): var x = seed; s0…s3 = bốn lần splitmix64(&x). Trạng thái không bao giờ toàn 0.
// next():
//   let result = rotl(s1 &* 5, 7) &* 9
//   let t = s1 << 17
//   s2 ^= s0; s3 ^= s1; s1 ^= s2; s0 ^= s3
//   s2 ^= t
//   s3 = rotl(s3, 45)
//   return result
```

| Hàm | Công thức |
|---|---|
| `uniform()` | `Float(next() >> 40) * (1.0 / 16_777_216)`, khoảng [0, 1) |
| `bipolar()` | `uniform() * 2 − 1` |
| `gaussian()` | Box–Muller có lưu số dư: `u1 = max(uniform(), 1e-7)`, `u2 = uniform()`, `r = sqrtf(−2 · logf(u1))`, `θ = 2π · u2`; trả `r · cosf(θ)`, lưu `r · sinf(θ)` cho lần sau |
| `exponential(mean:)` | `−mean · logf(1 − uniform())` |
| `range(lo, hi)` | `lo + (hi − lo) · uniform()` |
| `chance(p)` | `uniform() < p` |

### Tiếng ồn

| Kiểu | Thuật toán | Chuẩn hóa về RMS 0,1 |
|---|---|---|
| `WhiteNoise` | `bipolar()` phân bố đều | nhân 0,1732 (= 0,1 × √3); đỉnh 0,173 |
| `PinkNoise` | Bộ lọc Paul Kellet bản đầy đủ, đầu vào `w = bipolar()` (công thức dưới) | nhân 0,05696; đỉnh điển hình 0,47 |
| `BrownNoise` | Tích phân rò: `a = expf(−2π · 20 / sampleRate)`; `y = a · y + (1 − a) · G · w`, `w = bipolar()` | `G = 0,1 / ((1/√3) · √((1 − a)/(1 + a)))`; ở 48 kHz `a = 0,997385`, `G = 4,7873`; đỉnh điển hình 0,42 |
| `VelvetNoise` | Chia thời gian thành ô dài `T = sampleRate / density` mẫu; mỗi ô một xung ±1 ở vị trí ngẫu nhiên, dấu ngẫu nhiên | biên độ xung `0,1 · √(sampleRate / density)` |

```
// PinkNoise, mỗi mẫu (w = bipolar()):
b0 = 0.99886 * b0 + w * 0.0555179
b1 = 0.99332 * b1 + w * 0.0750759
b2 = 0.96900 * b2 + w * 0.1538520
b3 = 0.86650 * b3 + w * 0.3104856
b4 = 0.55000 * b4 + w * 0.5329522
b5 = -0.7616 * b5 - w * 0.0168980
pink = b0 + b1 + b2 + b3 + b4 + b5 + b6 + w * 0.5362
b6 = w * 0.115926
return pink * 0.05696
```

Hằng số chuẩn hóa đã đo bằng mô phỏng 60 giây; test bắt buộc kiểm lại (RMS −20 ± 0,3 dBFS). Đặt các hằng số này thành `static let` có chú thích nguồn gốc.

### Bộ lọc

`OnePole`: thấp qua `a = expf(−2π · fc / sampleRate)`, `y = (1 − a) · x + a · y + 1e-20`. Cao qua: chạy thấp qua rồi trả `x − y`.

`Biquad` theo Audio EQ Cookbook (Robert Bristow-Johnson), tính hệ số bằng `Double`:

```
w0 = 2π · f0 / Fs;  c = cos(w0);  s = sin(w0);  α = s / (2Q);  A = 10^(gainDb / 40)
f0 kẹp trong [10, 0,49 · Fs]
```

| Loại | b0 | b1 | b2 | a0 | a1 | a2 |
|---|---|---|---|---|---|---|
| Lowpass | (1 − c)/2 | 1 − c | (1 − c)/2 | 1 + α | −2c | 1 − α |
| Highpass | (1 + c)/2 | −(1 + c) | (1 + c)/2 | 1 + α | −2c | 1 − α |
| Bandpass (đỉnh 0 dB) | α | 0 | −α | 1 + α | −2c | 1 − α |
| Notch | 1 | −2c | 1 | 1 + α | −2c | 1 − α |
| Peak | 1 + αA | −2c | 1 − αA | 1 + α/A | −2c | 1 − α/A |
| Low shelf | A[(A+1) − (A−1)c + 2√A·β] | 2A[(A−1) − (A+1)c] | A[(A+1) − (A−1)c − 2√A·β] | (A+1) + (A−1)c + 2√A·β | −2[(A−1) + (A+1)c] | (A+1) + (A−1)c − 2√A·β |
| High shelf | A[(A+1) + (A−1)c + 2√A·β] | −2A[(A−1) + (A+1)c] | A[(A+1) + (A−1)c − 2√A·β] | (A+1) − (A−1)c + 2√A·β | 2[(A−1) − (A+1)c] | (A+1) − (A−1)c − 2√A·β |

Với shelf, `β = s / √2` (độ dốc S = 1). Chia mọi hệ số cho `a0`. Xử lý dạng Direct Form II transposed:

```
y  = b0·x + z1
z1 = b1·x − a1·y + z2 + 1e-20
z2 = b2·x − a2·y
```

`setX` chỉ tính hệ số, không xóa trạng thái; `reset()` xóa `z1`, `z2`. Gọi `setX` tối đa mỗi 32 mẫu khi tham số đang chạy.

`SVF` theo Andrew Simper (tích phân hình thang tuyến tính), an toàn khi điều biến từng mẫu:

```
g = tan(π · fc / Fs);  k = 1 / Q
a1 = 1 / (1 + g·(g + k));  a2 = g · a1;  a3 = g · a2
// mỗi mẫu, v0 = x:
v3 = v0 − ic2;  v1 = a1·ic1 + a2·v3;  v2 = ic2 + a2·ic1 + a3·v3
ic1 = 2·v1 − ic1;  ic2 = 2·v2 − ic2
lp = v2;  bp = v1;  hp = v0 − k·v1 − v2
```

`DCBlocker`: `R = expf(−2π · 10 / Fs)`; `y = x − x1 + R · y1`.

### Điều khiển

| Kiểu | Thuật toán |
|---|---|
| `Smoother` | `a = expf(−1000 / (timeMs · Fs))`; `y = target + a · (y − target)`. `timeMs` là hằng số thời gian (đạt 63%); 99% sau 4,6 lần `timeMs`. `snap` gán thẳng |
| `SineLFO` | pha `Float` trong [0, 1); ra `sinf(2π · phase)`; `phase += rate / Fs`, quấn về [0, 1) |
| `RandomWalk` | Đoạn từ `v0` tới đích ngẫu nhiên `v1 = uniform()`, dài `L = range(minPeriodS, maxPeriodS) · Fs` mẫu; ra `v0 + (v1 − v0) · (0,5 − 0,5·cosf(π · p / L))`; hết đoạn thì `v0 = v1`, rút đích và độ dài mới. Bắt đầu ở 0,5. Seed riêng |
| `ExpDecay` | `trigger`: lên tuyến tính từ mức hiện tại tới `peak` trong `max(1, attackMs · Fs / 1000)` mẫu, rồi mỗi mẫu nhân `d = 10^(−3 / (decayS · Fs))`. `decayS` là thời gian giảm 60 dB (T60). `isActive` false khi mức dưới 1e-5 và đã qua pha lên |
| `PoissonClock` | Đếm ngược: `mean = Fs / rate`, `countdown = exponential(mean)`. `tick()`: `countdown −= 1`; nếu ≤ 0 thì `countdown += exponential(mean)` và trả true. `setRate` đổi `mean` và nhân `countdown` với `meanMới / meanCũ`. `rate ≤ 0` thì không bao giờ có sự kiện |

### Dao động

`SineOsc`: pha `Double` trong [0, 1); ra `Float(sin(2π · phase))`; `phase += f / Fs`, trừ 1 khi ≥ 1. Pha `Double` để âm đơn tần chạy hàng giờ không lệch.

`PartialBank` (tổng hợp cộng):

- Mỗi ô giữ: cặp quay `(c, s)` và bước quay `(cr, sr) = (cos, sin)(2π · f / Fs)`; biên độ; hệ số giảm `d = 10^(−3 / (decayS · Fs))`; đếm pha lên 2 ms; cặp quay thứ hai cho nhịp beat `(cb, sb)`; hệ số pan `Panner.gains(pan:)`; cờ hoạt động. Tất cả là mảng con trỏ cấp phát sẵn `capacity` ô.
- `addPartial`: lấy ô trống; hết ô thì thay ô có biên độ hiện tại nhỏ nhất. Khởi tạo `c = 1, s = 0` (ra theo thành phần sin nên bắt đầu từ 0, không tách). `cos`, `sin` được gọi ở đây, không gọi mỗi mẫu.
- Mỗi mẫu cho mỗi ô: `(c, s) = (c·cr − s·sr, c·sr + s·cr)`; `v = s · biênĐộ · dốcLên`; cộng `v · panL` vào trái, `v · panR` vào phải; `biênĐộ *= d`. Khi `beatHz > 0`: ô dùng hai cặp quay ở `f − beatHz/2` và `f + beatHz/2`, mỗi cặp nửa biên độ (đập sâu đúng nhịp `beatHz`, theo giả định của 04c). Partial dưới −90 dB tự giải phóng; partial trên 0,45 × Fs bị bỏ qua. Mục tiêu khoảng 1,5 ns mỗi partial mỗi mẫu (bản Release).
- Cứ 256 mẫu chuẩn hóa lại cặp quay: `k = 1,5 − 0,5 · (c² + s²)`; `c *= k`; `s *= k` (cả cặp beat).
- Biên độ dưới 1e-5 thì tắt ô. `activeCount` là số ô đang bật.

`KarplusStrong` (dây gảy):

- Tổng trễ vòng phải bằng `Fs / f`. Bộ lọc trung bình hai điểm góp 0,5 mẫu, nên trễ cần đọc `D = Fs / f − 0,5`; phần nguyên `M = floor(D − 0,1)`, phần lẻ `Δ = D − M` trong [0,1; 1,1).
- Phần lẻ bằng bộ lọc allpass bậc 1 (không làm tắt âm cao như nội suy tuyến tính): `η = (1 − Δ) / (1 + Δ)`; `ap = η · x + xTrước − η · apTrước`.
- Vòng mỗi mẫu: `x = delay.read(M)` (nguyên); `ap = allpass(x)`; `y = g · 0,5 · (ap + apTrước)`; ghi `y` vào đường trễ; trả `y`.
- `g = min(0,99995, 10^(−3 / (decayS · f)) / cos(π · f / Fs))`: bù phần giảm của bộ lọc trung bình ở tần số gốc.
- `pluck`: tạo tràng nhiễu `rng.bipolar()` dài `M + 2` mẫu, lọc qua `OnePole` thấp qua cắt ở `500 + brightness · (0,45·Fs − 500)` Hz, chuẩn hóa đỉnh về `amplitude`, rồi khởi tạo lại (ghi đè) đường trễ; cần gảy chồng khi dây còn rung thì dùng hai bộ `KarplusStrong` cho một dây (xem mục quyết định bên dưới).
- `maxDelaySamples ≥ Fs / tầnSốThấpNhất + 4`.

### Không gian

`DelayLine`: dung lượng làm tròn lên lũy thừa của 2 để dùng mặt nạ; `write` tăng chỉ số ghi; `read(delaySamples:)` đọc ở `chỉSốGhi − 1 − delay`, nội suy tuyến tính giữa hai mẫu kề nhau; `delay` kẹp trong [0, dungLượng − 2].

`FDNReverb` (8 đường trễ):

- Độ dài gốc ở 48 kHz: 1499, 1801, 2111, 2393, 2689, 2953, 3251, 3559 mẫu (31 đến 74 ms). Độ dài thật `Li = sốNguyênTốGầnNhất(gốc_i × (0,35 + 0,65 · size) × Fs / 48 000)`. Cấp phát mỗi đường theo độ dài lớn nhất (size = 1).
- `size` chỉ áp dụng lúc tạo hoặc lúc `set` khi engine chưa phát; khi đang phát chỉ đổi `decayS`, `damping`, `mix` (đổi độ dài lúc đang chạy gây méo cao độ).
- Ma trận Householder: `s = 0,25 · (y0 + … + y7)`; `fb_i = y_i − s`.
- Mỗi đường: `vào_i = fb_i · g_i + in · dấu_i`, với `in = 0,5 · (L + R)`, `dấu = [+1, −1, +1, −1, +1, −1, +1, −1]`, `g_i = 10^(−3 · L_i / (decayS · Fs))`. Trong đường hồi tiếp có `OnePole` thấp qua cắt ở `1500 · 12^(1 − damping)` Hz (damping 0 → 18 kHz; 1 → 1,5 kHz).
- Đầu ra ướt: `wetL = 0,5 · (y0 − y2 + y4 − y6)`, `wetR = 0,5 · (y1 − y3 + y5 − y7)`.
- Trộn công suất không đổi: `out = khô · cos(mix · π/2) + ướt · sin(mix · π/2)`. Hệ số chuẩn hóa phần ướt chỉnh sao cho với ồn trắng, `decayS = 2`, RMS ướt nằm trong ±3 dB so với RMS khô.

`Panner.gains(pan:)`: `θ = (pan + 1) · π / 4`; trả `(cos θ, sin θ)`. Ở giữa mỗi bên −3 dB; LayerChain đổi sang luật cân bằng (xem 03).

`SoftClip.process`: `|x| ≥ 3` thì trả dấu của `x`; còn lại `x · (27 + x²) / (27 + 9x²)`.

## EventQueue và rào bộ nhớ

Hàng đợi vòng một ghi một đọc, không khóa, không thư viện ngoài.

- Dung lượng là lũy thừa của 2 (06 dùng 64). Ô chứa: `UnsafeMutablePointer<AudioEvent>` cấp phát sẵn.
- Hai chỉ số `head` (người ghi) và `tail` (người đọc) kiểu `Int`, tăng mãi không quấn (Int 64 bit không tràn trong thực tế). Đặt trong một vùng `UnsafeMutableRawPointer.allocate(byteCount: 256, alignment: 128)`: `head` ở byte 0, `tail` ở byte 128, tránh chung dòng cache.
- Dùng target C `CNoizeAtomics` có sẵn trong gói (lead đã chốt): `barrier()` = `noize_fence_seq_cst()`; chỉ số `head`, `tail` là `Int64` cấp phát sẵn, đọc bằng `noize_load_acquire`, ghi bằng `noize_store_release`. Không dùng `OSMemoryBarrier()` (deprecated, sinh cảnh báo).

```
push(e):                          // chỉ người ghi
    h = head;  t = tail;  barrier()
    if h − t == capacity { return false }
    slots[h & mask] = e
    barrier()
    head = h + 1
    return true

pop():                            // chỉ luồng render
    t = tail;  h = head
    if t == h { return nil }
    barrier()                     // đọc ô sau khi đã thấy head mới
    e = slots[t & mask]
    barrier()                     // đọc xong ô rồi mới nhả ô
    tail = t + 1
    return e
```

Seqlock trong `SharedEngineState` dùng cùng các hàm của `CNoizeAtomics` (`import CNoizeAtomics` trong NoizeDSP).

## Analysis (chỉ dùng trong test, script và tap phổ)

### SpectrumAnalyzer

- Cửa sổ Hann tự tính, không dùng hằng của vDSP để tránh nhầm chuẩn hóa: `w[m] = 0,5 − 0,5 · cos(2π · m / n)`.
- `vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))` một lần lúc khởi tạo. Mọi bộ đệm tạo sẵn.
- `magnitudesDb`: nhân cửa sổ (`vDSP_vmul`); `vDSP_ctoz` sang dạng phức tách; `vDSP_fft_zrip` thuận; `vDSP_zvmags` ra `m[k]` với k từ 1 tới n/2 − 1 (bỏ k = 0 vì chứa cả DC và Nyquist).
- Biên độ: `A[k] = 2 · √m[k] / n`; dB = `20 · log10(max(A, 1e-9))`. Một sin biên độ 1 nằm đúng tâm ô đọc 0 dB.
- `logBands`: biên `e_i = minHz · (maxHz / minHz)^(i / count)`; mỗi dải lấy trung bình công suất `10^(dB/10)` của các ô có tần số `k · Fs / n` thuộc [e_i, e_i+1); dải không có ô nào thì lấy ô gần tâm hình học nhất; trả `10 · log10`, kẹp −90…0.
- `slopeDbPerOctave`: Welch, đoạn 8192 mẫu chồng 50%, Hann, trung bình công suất từng ô; các dải 1/3 quãng tám có tâm `fromHz · 2^(j/3)` tới `toHz`, biên tâm × 2^(±1/6); `y_j = 10 · log10(trung bình công suất trong dải)`, `x_j = log2(tâm)`; trả hệ số góc hồi quy bình phương nhỏ nhất (dB mỗi quãng tám). Cần ít nhất 30 giây tín hiệu.

### Loudness: độ to K-weighted theo ITU-R BS.1770-4

1. Lọc từng kênh qua hai biquad. Hệ số tính từ thông số analog cho mọi `Fs`:

```
// Tầng 1, high shelf
f0 = 1681.974450955533;  G = 3.999843853973347;  Q = 0.7071752369554196
K = tan(π·f0/Fs);  Vh = 10^(G/20);  Vb = Vh^0.4996667741545416;  a0 = 1 + K/Q + K²
b = [(Vh + Vb·K/Q + K²)/a0, 2(K² − Vh)/a0, (Vh − Vb·K/Q + K²)/a0]
a = [1, 2(K² − 1)/a0, (1 − K/Q + K²)/a0]
// Tầng 2, high pass
f0 = 38.13547087602444;  Q = 0.5003270373238773;  K = tan(π·f0/Fs)
b = [1, −2, 1]
a = [1, 2(K² − 1)/(1 + K/Q + K²), (1 − K/Q + K²)/(1 + K/Q + K²)]
```

Ở 48 kHz công thức cho đúng hệ số công bố: tầng 1 `b = [1,53512486, −2,69169619, 1,19839281]`, `a = [1, −1,69065929, 0,73248077]`; tầng 2 `a = [1, −1,99004745, 0,99007225]`.

2. Khối 400 ms, bước 100 ms. Mỗi khối `z = trung bình y²` từng kênh, `l = −0,691 + 10 · log10(zL + zR)`.
3. Cổng tuyệt đối: giữ khối có `l > −70`. Cổng tương đối: `Γ = −0,691 + 10 · log10(trung bình (zL + zR) của các khối đã giữ) − 10`; giữ khối có `l > Γ`.
4. Kết quả `kWeightedDb = −0,691 + 10 · log10(trung bình (zL + zR) của các khối còn lại)`; không còn khối nào thì trả `−.infinity`.

Có cổng nên âm thưa (cú kêu, sấm, chuông) được đo theo lúc có tiếng, không bị kéo xuống bởi khoảng lặng.

### RenderHarness và WavWriter

- `RenderHarness.render`: cấp phát hai mảng đủ dài, gọi `generator.render` theo từng khối `blockSize` (khối cuối có thể ngắn hơn) bằng `withUnsafeMutableBufferPointer`. Generator không lộ tần số lấy mẫu nên cần thêm tham số `sampleRate` (mục cuối). Trong lúc chờ, noize-dsp thêm hàm chồng `render(_:sampleRate:seconds:blockSize:)`.
- `WavWriter.write`: RIFF PCM 16 bit, 2 kênh, xen kẽ, little-endian. Header: "RIFF", kích thước 36 + dữ liệu, "WAVE", "fmt " 16, định dạng 1, kênh 2, `sampleRate`, `byteRate = sampleRate · 4`, `blockAlign = 4`, 16 bit, "data", kích thước dữ liệu. Mẫu kẹp [−1, 1], nhân 32 767, làm tròn.

## Hiệu chỉnh độ to và file nghe thử

Hai việc này cần cả catalog (NoizeCore) lẫn generator (NoizeDSP) nên chạy trong một test target riêng `NoizeToolsTests` do noize-qa sở hữu (cần lead thêm vào `Package.swift`, mục cuối). Cả hai chỉ chạy khi có biến môi trường, nên `swift test` thường bỏ qua.

### `scripts/calibrate-loudness.sh`

```bash
NOIZE_CALIBRATE=1 NOIZE_OUTPUT_DIR="$PWD/build/calibration" \
  swift test -c release --package-path Packages/NoizeKit --scratch-path .build/qa \
  --filter NoizeToolsTests.CalibrationReport
```

Test `CalibrationReport.testCalibrateAll`, với mỗi âm trong catalog đóng gói:

1. Tham số = `catalog.resolvedParams(for: sound)` đổi sang `Float`; seed = `fnv1a64(sound.id)`; 48 000 Hz.
2. Render 30 giây. Âm thưa render 180 giây: engine `thunder`, `bell`, `drips`, và biến thể `owl` của `birds`.
3. `L = Loudness.kWeightedDb`. `L` dưới −70 hoặc vô cực: giữ `gainDb = 0`, gắn cờ "không đo được".
4. `gainDb = clamp(round((−20 − L) × 2) / 2, −12, +12)` (làm tròn 0,5 dB).
5. Gắn cờ khi `|gainDb| > 9` hoặc đỉnh sau khi nhân gain vượt 0,89.
6. Ghi `build/calibration/report.md` (bảng: id, L, gainDb, đỉnh, cờ) và `build/calibration/catalog.calibrated.json` (catalog nguyên vẹn, chỉ thay `gainDb`).

Lead so khác (`git diff --no-index`), nghe các âm có cờ, rồi chép sang `Packages/NoizeKit/Sources/NoizeCore/Resources/catalog.json`. Agent khác không tự ghi đè catalog.

### `scripts/export-auditions.sh`

```bash
NOIZE_AUDITION=1 NOIZE_OUTPUT_DIR="$PWD/build/auditions" \
  swift test -c release --package-path Packages/NoizeKit --scratch-path .build/qa \
  --filter NoizeToolsTests.AuditionExport
```

Mỗi âm render 30 giây ở tham số mặc định, nhân `gainDb` hiện có trong catalog, ghi `build/auditions/<id>.wav` và `build/auditions/index.md` (tên, nhóm, mô tả, mức đo). Chủ nhân nghe các file này để duyệt chất lượng trước khi chạy trên máy thật.

## Bộ test bắt buộc cho primitives (NoizeDSPTests)

Ngưỡng dùng tín hiệu 60 giây ở 48 kHz, seed 1, trừ khi ghi khác.

| Test | Đạt khi |
|---|---|
| `Rng` | Cùng seed cùng chuỗi; trung bình `uniform` 0,5 ± 0,005 trên 1 triệu mẫu; `gaussian` trung bình 0 ± 0,01, độ lệch 1 ± 0,01; `exponential(mean: 10)` trung bình trong ±2% |
| `WhiteNoise` | Độ dốc 0 ± 0,5 dB/quãng tám trong 100 Hz–10 kHz; RMS −20 ± 0,3 dBFS |
| `PinkNoise` | Độ dốc −3 ± 0,5 dB/quãng tám trong 50 Hz–5 kHz; RMS −20 ± 0,3 dBFS |
| `BrownNoise` | Độ dốc −6 ± 0,7 dB/quãng tám trong 50 Hz–5 kHz; RMS −20 ± 0,5 dBFS |
| `Biquad` | Lowpass và highpass Q 0,7071: tại tần số cắt −3,01 ± 0,3 dB (đo sin ổn định ở 100 Hz, 1 kHz, 10 kHz); peak +6 dB đúng ± 0,3 dB tại tâm; shelf ±0,5 dB ở vùng phẳng |
| `SVF` | Đầu ra lp, Q 0,7071: tại tần số cắt −3 ± 0,5 dB |
| Không NaN, không Inf | Mọi primitive với tham số biên: tần số sát 0,49·Fs, Q 20, `decayS` 0,01 và 60, tham số đổi mỗi mẫu |
| Xác định và không phụ thuộc khối | Chạy cùng seed theo khối 1, 512 và kích thước ngẫu nhiên 1–4096: đầu ra giống hệt từng mẫu |
| `EventQueue` | Hai luồng, đẩy và lấy 1 000 000 sự kiện có số thứ tự: nhận đủ, đúng thứ tự, không trùng; `push` khi đầy trả false; `pop` khi rỗng trả nil |
| `PartialBank` | Một partial giảm 60 dB sau `decayS` ± 5%; số partial hoạt động không vượt `capacity` khi thêm liên tục; khởi đầu biên độ 0,5 không có bước nhảy mẫu quá 0,05 |
| `KarplusStrong` | `f = 220` Hz cho cao độ đo được lệch dưới 2 cent; giảm 60 dB sau `decayS` ± 15% |
| `FDNReverb` | Đáp ứng xung giảm 60 dB sau `decayS` ± 15%; hệ số tương quan trái phải của phần ướt dưới 0,5 |
| `SpectrumAnalyzer` | Sin biên độ 0,5 đúng tâm ô đọc −6,02 ± 0,5 dB; `logBands(count: 64)` trả 64 giá trị trong −90…0 |
| `Loudness` | Sin 1 kHz biên độ 1 ở cả hai kênh: 0,0 ± 0,1; chỉ một kênh: −3,01 ± 0,1 |
| `WavWriter` | Đọc lại bằng `AVAudioFile` (test trên macOS): đúng tần số, số kênh, số khung; sai khác mẫu ≤ 1/32 767 |
| Hiệu năng (chỉ chạy khi `NOIZE_PERF=1`, bản Release) | Mỗi primitive tạo 60 giây stereo dưới 0,1 giây trên Mac Apple Silicon, với tải: một bộ tiếng ồn, một `Biquad`, một `SVF`, `PartialBank` 8 partial, `KarplusStrong` một dây, `FDNReverb` đủ 8 đường |

## Quy ước bổ sung do lead chốt

- Mọi primitive và engine xác định theo seed và **không phụ thuộc cỡ khối**: render 60 giây bằng khối 64, 512 hay 4096 khung phải ra cùng chuỗi mẫu (sai khác dưới 1e-6). Test chung kiểm điều này.
- Mỗi engine có hai móc gỡ lỗi cho test (chỉ `internal`, dùng qua `@testable import`): `var debugEventCount: Int` (đếm sự kiện chính, ghi rõ trong tài liệu engine là đếm gì) và `func debugSmoothed(_ key: String) -> Float` (giá trị đã làm mượt hiện tại của một tham số).
- Mục tiêu độ to: âm liên tục RMS −20 dBFS; âm tần số −26 dBFS; âm có khoảng lặng đo bằng `SignalStats.gatedRmsDb`; âm rất thưa (đồng hồ, gõ phím) lấy đỉnh −3 dBFS. `gainDb` trong catalog bù độ to cảm nhận sau khi hiệu chỉnh.
- Đầu ra cuối mỗi engine đi qua `SoftClip.ceiling` để không vượt −1 dBFS.
- `Biquad.set*` chỉ tính lại hệ số: không làm mượt, không xóa trạng thái. Engine tự làm mượt tham số trước khi gọi.
- `PoissonClock.tick()`, `RandomWalk.next()`, `VelvetNoise.next()` gọi rng đúng một lần mỗi mẫu (giữ tính xác định).
- `ToneEngine` được tự viết bộ dao động pha Double trong file của mình (méo dưới −100 dB, sai tần số dưới 0,01 Hz); các engine khác dùng `SineOsc`.
- `KarplusStrong.pluck` khởi tạo lại đường trễ; cần ngân chồng thì dùng hai bộ cho một dây (không thêm `pluckAdditive`).
- Pan của `LayerChain` là kiểu cân bằng: nhân hệ số riêng từng kênh, không trộn trái vào phải. noize-dsp có test: lớp binaural pan 0 giữ nguyên hai tần số khác nhau ở hai kênh.

## Đề xuất sửa hợp đồng — đã chốt

| # | Đề xuất | Quyết định |
|---|---|---|
| 1 | `RenderHarness.render` có `sampleRate` | Nhận; thêm cả `onBlock` (API bắt buộc đã cập nhật) |
| 2 | `fnv1a64` trong API | Nhận; công thức seed của lớp theo 05-DU-LIEU.md |
| 3 | Test target `NoizeToolsTests` | Nhận; đã có trong Package.swift, chủ sở hữu noize-qa |
| 4 | Target C `CNoizeAtomics` | Nhận; đã có trong gói, NoizeDSP phụ thuộc |
| 5 | `SharedEngineState.beginBlock`, `currentSampleTime`, `currentFadeLevel` | Nhận; stub đã có các hàm này |
