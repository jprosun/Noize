# Noize · Âm sinh vật và máy móc (noize-sound-life)

noize-sound-life hiện thực 12 engine trong `Packages/NoizeKit/Sources/NoizeDSP/Engines/`, phục vụ 29 âm của catalog. Mọi âm tạo bằng thuật toán, không dùng file âm. File này là đặc tả để làm: mỗi engine có đủ âm dùng nó, mô tả nghe, sơ đồ tín hiệu, tham số, thuật toán, bộ nhớ, ngân sách CPU, test và lỗi hay gặp.

Quy ước viết: số thập phân trong câu và bảng dùng dấu phẩy (0,5); trong công thức đặt trong dấu `code` và trong khối code dùng dấu chấm (0.5). `sr` là tần số lấy mẫu (`Float(config.sampleRate)`), `d` là density, `s` là speed.

## Tóm tắt

| # | Engine | Âm (id) | Kiểu đo độ to | Độ khó | Thứ tự làm |
|---|---|---|---|---|---|
| 1 | InsectsEngine | crickets, cicadas, night_insects | RMS toàn phần | Vừa | 8 |
| 2 | FrogsEngine | frogs | RMS có cổng | Vừa | 9 |
| 3 | BirdsEngine | birds_morning, birds_forest, owl | RMS có cổng | Khó | 11 |
| 4 | PurrEngine | cat_purr | RMS toàn phần | Dễ | 3 |
| 5 | HeartbeatEngine | heartbeat, womb | calm: có cổng; womb: toàn phần | Dễ | 4 |
| 6 | MotorEngine | fan, ceiling_fan, ac, fridge, vacuum, hair_dryer, washer, airplane, car_ride, spaceship | RMS toàn phần | Vừa (nhiều variant) | 1 |
| 7 | TrainEngine | train | RMS toàn phần | Vừa | 6 |
| 8 | TicksEngine | clock | Đỉnh | Dễ | 5 |
| 9 | TypingEngine | typing | Đỉnh | Vừa | 10 |
| 10 | BabbleEngine | cafe, library, crowd | cafe, crowd: toàn phần; library: có cổng | Khó | 12 |
| 11 | CityEngine | city_distant, highway | RMS toàn phần | Vừa | 7 |
| 12 | ShushEngine | shush | RMS toàn phần | Dễ | 2 |

Thứ tự làm đi từ engine nền liên tục (dễ kiểm bằng số đo) tới engine nhiều sự kiện và cấu trúc (chim, tiếng người). Motor làm đầu vì một engine phục vụ 10 âm.

## Quy ước chung cho 12 engine

### Phạm vi file

| File | Ghi chú |
|---|---|
| `Engines/InsectsEngine.swift` … `Engines/ShushEngine.swift` (12 file) | Thay toàn bộ ruột stub; giữ tên lớp, `public final class`, `init(config:)` |
| `Engines/LifeShared.swift` (mới) | Tiện ích `internal` dùng chung cho 12 engine, mọi tên bắt đầu bằng `Life` để không trùng với hai agent âm khác |
| `Tests/NoizeDSPTests/LifeEnginesTests.swift` | Test chức năng của 12 engine |
| `Tests/NoizeDSPTests/LifeTestSupport.swift` | Hàm đo dùng trong test (mục "Bộ đo dùng trong test") |
| `Tests/NoizeDSPTests/LifePerformanceTests.swift` | Test hiệu năng, chỉ chạy ở cấu hình Release |

Không sửa `GeneratorFactory`, `Contracts/`, `Primitives/`, `Chain/`, `Analysis/`. Thiếu gì thì ghi `docs/CONTRACT-CHANGES.md`.

### Khung một engine

```swift
import Foundation

public final class ShushEngine: SoundGenerator {
    private let sr: Float
    private let seed: UInt64
    private let variant: Int                          // chỉ số variant, tính một lần trong init
    private let targets: UnsafeMutablePointer<Float>  // luồng chính ghi, luồng render đọc
    // Trạng thái render (struct của Primitives, cấp phát sẵn)
    private var rng: Rng
    private var noiseL: PinkNoise
    private var noiseR: PinkNoise
    private var rate: Smoother
    private var controlCountdown = 0

    public init(config: GeneratorConfig) {
        sr = Float(config.sampleRate)
        seed = config.seed
        variant = 0
        targets = .allocate(capacity: 1)
        targets.initialize(to: min(max(config.value("rate", 0.7), 0.3), 1.5))
        rng = Rng(seed: Rng.derive(seed, 0))
        noiseL = PinkNoise(seed: Rng.derive(seed, 1))
        noiseR = PinkNoise(seed: Rng.derive(seed, 2))
        rate = Smoother(timeMs: 200, sampleRate: Double(sr) / Double(LifeConst.controlBlock), initial: targets[0])
    }

    deinit { targets.deallocate() }

    public func setParameter(_ key: String, value: Float) {     // luồng chính
        switch key {
        case "rate": targets[0] = min(max(value, 0.3), 1.5)
        default: break                                         // khóa lạ: bỏ qua
        }
    }

    public func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        var noiseL = self.noiseL, noiseR = self.noiseR        // chép ra biến cục bộ
        defer { self.noiseL = noiseL; self.noiseR = noiseR }   // ghi lại cuối render
        for i in 0..<frameCount {
            if controlCountdown == 0 {                         // khối điều khiển 32 mẫu
                controlCountdown = LifeConst.controlBlock
                _ = rate.next(targets[0])
                // cập nhật hệ số lọc, lịch sự kiện ở đây
            }
            controlCountdown -= 1
            let l = noiseL.next(), r = noiseR.next()
            left[i] = LifePeak.limit(l)
            right[i] = LifePeak.limit(r)
        }
    }

    public func reset() { /* đưa mọi trạng thái về đúng như ngay sau init, cùng seed */ }
}
```

Luật bắt buộc:

1. Hằng số, bảng tra và bể giọng cấp phát trong `init` bằng `UnsafeMutablePointer.allocate` rồi `initialize`; `deinit` giải phóng. Không tạo `Array`, `String`, closure trong `render`.
2. `setParameter`: `switch` theo khóa trong catalog, kẹp vào phạm vi catalog, ghi vào `targets[i]`. Khóa lạ bỏ qua. Không đụng trạng thái render.
3. `render` xử lý theo khối điều khiển 32 mẫu: đầu khối đọc `targets`, chạy `Smoother` (tạo với `sampleRate = sr / 32`), tính lại hệ số `Biquad`, `SVF`, tần số `SineOsc` của LFO chậm; trong khối chỉ tính mẫu. Không gọi `setBandpass`, `setLowpass`, `set(cutoffHz:)` mỗi mẫu.
4. Chép các struct trạng thái ra biến cục bộ ở đầu `render`, ghi lại cuối `render`. Swift kiểm tra truy cập độc quyền khi gọi phương thức `mutating` trên thuộc tính của class, việc này tốn CPU trong vòng lặp mẫu.
5. Sự kiện thưa dùng bộ đếm ngược theo mẫu: `untilNext = Int(rng.exponential(mean: m) * sr)`; mỗi mẫu trừ 1, về 0 thì kích. `PoissonClock` chỉ dùng khi trên 20 sự kiện mỗi giây.
6. Bể giọng: `UnsafeMutablePointer<Voice>` dung lượng cố định ghi ở từng engine. Giọng có `active` và `level`. Hết chỗ: engine ghi rõ là bỏ sự kiện hay cướp giọng nhỏ nhất; giọng bị cướp tắt dần trong 5 ms.
7. Giọng tắt hẳn khi bao hình dưới 1e-5: vừa chống số denormal, vừa tiết kiệm CPU. Bộ lọc chạy liên tục được cộng 1e-20 ở đầu vào khi nguồn có thể bằng 0.
8. Seed con: `Rng.derive(config.seed, k)` với `k` khác nhau cho từng nguồn ngẫu nhiên và từng giọng. Không dùng `Date`, `Float.random`, `SystemRandomNumberGenerator`.
9. `reset()` đưa engine về đúng trạng thái ngay sau `init`, cùng seed, để test xác định. Gọi ngoài luồng render; không cấp phát.
10. Stereo: nhiễu nền dùng hai nguồn khác seed. Tương quan `ρ`: `L = n1`, `R = ρ·n1 + sqrt(1 − ρ²)·n2`. Giọng sự kiện dùng `Panner.gains(pan:)`, tính một lần khi kích giọng.
11. Chạy đúng ở 44 100 Hz và 48 000 Hz: mọi hằng thời gian đổi ra mẫu bằng `sr`, không ghi cứng số mẫu.
12. Variant không có trong danh sách: dùng variant đầu tiên của engine. Tham số thiếu trong `config.params`: dùng mặc định trong bảng tham số của engine.
13. Pha khởi đầu của mọi `SineOsc` và `SineLFO` lấy ngẫu nhiên từ `rng`, để không có quá độ mạnh lúc bắt đầu và các giọng không cùng pha. Dùng `SineOsc(sampleRate:phase:)` với `phase = rng.uniform()`.

### `LifeShared.swift`

```swift
enum LifeConst {
    static let controlBlock = 32
    static let peakLimit: Float = 0.891            // −1 dBFS
}

// Seed con: dùng `Rng.derive(seed, index)` trong API bắt buộc (cùng thuật toán splitmix64), không tự viết.

enum LifePeak {
    /// Dưới 0,8 giữ nguyên; trên 0,8 nén mềm, không bao giờ vượt 0,891.
    @inline(__always) static func limit(_ x: Float) -> Float {
        let a = abs(x)
        if a <= 0.8 { return x }
        let over = (a - 0.8) / 0.091
        let y = 0.8 + 0.091 * SoftClip.process(over)  // SoftClip giới hạn trong ±1
        return x < 0 ? -y : y
    }
}

/// Bảng tra một chu kỳ, dùng cho cửa sổ Hann, bao hình âm tiết, xung gừ. Tạo trong init.
final class LifeTable {
    let values: UnsafeMutablePointer<Float>
    let count: Int
    init(count: Int, _ f: (Float) -> Float) { … }  // f nhận x ∈ [0, 1]
    deinit { values.deallocate() }
    @inline(__always) func at(_ x: Float) -> Float { … }   // nội suy tuyến tính, x ∈ [0, 1]
}
```

`SoftClip.process` phải giới hạn trong ±1 với đầu vào dương lớn; nếu noize-dsp hiện thực khác, `LifePeak.limit` kẹp thêm bằng `min(y, 0.891)`.

### Chuẩn hóa độ to và đỉnh

Mỗi engine có hằng `outputGain` theo variant, nhân ở cuối chuỗi trước `LifePeak.limit`. Giá trị khởi điểm ghi ở từng engine; chỉnh bằng test cho tới khi đạt mục tiêu ở tham số của từng âm trong catalog.

| Kiểu đo | Engine, âm | Mục tiêu |
|---|---|---|
| RMS toàn phần | insects (cả 3), purr, womb, motor (cả 10), train, cafe, crowd, city (cả 2), shush | −20 ± 1,5 dBFS |
| RMS có cổng | frogs, birds (cả 3), heartbeat (calm), library | −20 ± 1,5 dBFS |
| Đỉnh | ticks, typing | đỉnh −3 ± 1 dBFS; RMS có cổng chỉ ghi nhận vào log test |

- RMS toàn phần: trung bình công suất của hai kênh trên 60 giây, bỏ 3 giây đầu.
- RMS có cổng: chia khối 100 ms, bỏ khối có RMS dưới −50 dBFS, lấy trung bình công suất các khối còn lại.
- Đỉnh mọi engine: `max(|L|, |R|) ≤ 0,891` qua 3 seed, mỗi seed 120 giây.

Âm thưa như đồng hồ, gõ phím không thể vừa đạt RMS −20 dBFS vừa giữ đỉnh dưới −1 dBFS. Với các engine này, giới hạn đỉnh được ưu tiên; độ to cảm nhận do `gainDb` trong catalog bù ở bước hiệu chỉnh (xem đề xuất sửa hợp đồng số 1).

### Làm mượt và chống lách cách

| Loại thay đổi | Cách làm | Thời gian |
|---|---|---|
| Mức âm nội bộ | `Smoother` | 50 ms |
| Tần số cắt bộ lọc, tâm bandpass | `Smoother` rồi đặt hệ số mỗi 32 mẫu | 150–300 ms |
| Cao độ sine liên tục (ù máy, dế) | `Smoother` trên tần số | 300 ms |
| Tốc độ máy, tàu | `Smoother` | 400 ms – 3 s, ghi ở từng engine |
| Mật độ, số người, mật độ xe | Đổi số giọng: giọng thừa "về hưu" sau câu, nhịp hoặc lượt hiện tại; giọng mới vào sau 0–2 s ngẫu nhiên, mức lên trong 1–1,5 s | theo sự kiện |
| Nhịp (bpm, rate, tốc độ gõ) | Áp dụng từ sự kiện kế tiếp; không cắt sự kiện đang kêu | theo sự kiện |

### Bộ đo dùng trong test (`LifeTestSupport.swift`)

Test dùng `@testable import NoizeDSP`. Các hàm đo chung đã có trong `Analysis/` (API bắt buộc, 04-DSP): `SignalStats.gatedRmsDb`, `envelopeDb`, `onsets`, `bandEnergyFraction`, `literalRepeatMax`, `narrowPeakRun`, `SpectrumAnalyzer.averageMagnitudesDb`. Dùng chúng thay cho bản tự viết; phần riêng của nhóm (đọc catalog, render có đổi tham số, `extraJump`, `envelopeAutocorrMax`) viết trong `LifeTestSupport.swift`:

| Hàm | Việc làm |
|---|---|
| `LifeCatalog.sound(_ id:) -> (kind: EngineKind, variant: String, params: [String: Float])` | Đọc `catalog.json` thật bằng `JSONSerialization` theo đường dẫn tương đối từ `#filePath` (`../../Sources/NoizeCore/Resources/catalog.json`), gộp mặc định engine với params của âm |
| `renderSound(id, seconds, sampleRate, seed)` | Tạo engine qua `GeneratorFactory.make`, render khối 512 mẫu bằng bộ đệm tự cấp phát |
| `renderWithChange(id, seconds, changeAt, key, value)` | Như trên nhưng gọi `setParameter` giữa hai khối tại giây `changeAt` |
| `fullRmsDb(l, r)` | RMS toàn phần, bỏ 3 giây đầu |
| `gatedRmsDb(l, r, sr)` | RMS có cổng: khối 100 ms, cổng −50 dBFS |
| `SpectrumAnalyzer.averageMagnitudesDb(x, sr, fftSize)` | Trung bình phổ công suất kiểu Welch (cửa sổ Hann, chồng 50%) bằng `SpectrumAnalyzer.magnitudesDb` |
| `bandEnergyFraction(x, sr, lo, hi)` | Tỉ lệ năng lượng trong dải [lo, hi] trên tổng năng lượng 20 Hz–20 kHz |
| `envelopeDb(x, sr, windowMs)` | RMS theo cửa sổ, đơn vị dB |
| `onsets(envDb, sr, windowMs, riseDb, minGapMs)` | Thời điểm bao hình tăng quá `riseDb` so với trung vị 300 ms trước đó |
| `literalRepeatMax(x, sr)` | 20 đoạn dò 2048 mẫu lấy trong giây 1–10, tìm tương quan chéo chuẩn hóa lớn nhất trong giây 11–40 (vDSP); trả giá trị lớn nhất |
| `envelopeAutocorrMax(envDb, lagFrom, lagTo)` | Tự tương quan chuẩn hóa lớn nhất của bao hình trong khoảng trễ |
| `extraJump(l, r, changeAt, sr)` | `maxSampleJump` trong 50 ms sau thời điểm đổi trừ `maxSampleJump` trong 1 s trước đó |
| `narrowPeakRun(x, sr, lo, hi)` | Thời gian dài nhất một vạch phổ hẹp (FFT 8192) cao hơn trung vị 1/3 quãng tám quanh nó quá 15 dB, trong dải [lo, hi] |

Ngưỡng dùng chung cho mọi engine, trừ khi engine ghi khác:

| Test | Ngưỡng |
|---|---|
| Độ to | theo bảng "Chuẩn hóa độ to và đỉnh" |
| Đỉnh | ≤ 0,891 qua 3 seed × 120 giây |
| Xác định | cùng seed, cùng tham số, render hai lần (có `reset()` giữa hai lần) ra hai mảng bằng nhau từng mẫu; khác seed thì sai khác lớn nhất > 0,01 |
| Không lặp vòng | `literalRepeatMax < 0,98` |
| Đổi tham số | `extraJump ≤ 0,05` |
| Tần số lấy mẫu | độ to ở 44 100 Hz lệch không quá 1,5 dB so với 48 000 Hz |
| Số hữu hạn | không có NaN, vô cực; độ lệch DC `|dcOffset| < 0,01` |

Engine có sự kiện khai báo bộ đếm `internal var debug…Count: Int` (tăng trong render, phép cộng số nguyên là an toàn thời gian thực) để test đếm mật độ sự kiện mà không phải đoán từ âm thanh.

### Nghe thử

Test `testWriteLifeAuditions` chỉ chạy khi có biến môi trường `NOIZE_AUDITION=1`: render 30 giây mỗi âm bằng `WavWriter` vào `build/auditions/life/<id>.wav`. Agent nghe từng file theo mục "Mô tả nghe" trước khi báo xong, ghi nhận xét vào `docs/progress/noize-sound-life.md`.

### Hiệu năng

`LifePerformanceTests` chạy bằng `swift test -c release --package-path Packages/NoizeKit --scratch-path .build/noize-sound-life --filter LifePerformanceTests`. Mỗi âm ở tham số catalog: render 60 giây stereo, 48 000 Hz, khối 512 mẫu, đo thời gian thực; yêu cầu dưới 0,15 giây trên Mac Apple Silicon. Trong cấu hình Debug, test gọi `throw XCTSkip`.

---

## 1. InsectsEngine · `insects`

### 1.1 Âm dùng engine này

| id | Tên | variant | params |
|---|---|---|---|
| crickets | Dế kêu | crickets | density 0,5; pitchHz 4600 |
| cicadas | Ve sầu | cicadas | density 0,7; pitchHz 6000 |
| night_insects | Côn trùng đêm | night | density 0,6; pitchHz 4000 |

### 1.2 Mô tả nghe

- crickets: nhiều con dế ở các hướng và khoảng cách khác nhau, mỗi con "rích rích" 2–3 lần mỗi giây, các con lệch nhịp nhau nên đồng ca không bao giờ đều tăm tắp. Âm trong, gần như một nốt cao.
- cicadas: tiếng ve ran dày và rè, từng con dâng lên rồi tắt theo đợt, nhiều con chồng nhau như trưa hè.
- night: nền côn trùng đêm thưa hơn: vài con dế trầm hơn, những chập rè ngắn, và một tiếng ri ri liên tục rất nhỏ.
- Không được có: tiếng bíp điện tử đều tăm tắp; lách cách ở đầu hoặc cuối mỗi xung; mọi con kêu cùng lúc như một; tiếng rít chói trên 10 kHz; chu kỳ lặp nghe ra được.

### 1.3 Sơ đồ tín hiệu

```
Dế (mỗi con):  lịch chirp ─► SineOsc(f_i · trượt nhẹ) × cửa sổ Hann theo xung ─► × biên độ khoảng cách ─► Panner ─┐
Ve (mỗi con):  lịch đợt ─► WhiteNoise ─► Biquad bandpass(f_c, Q 5) × AM xung(r_i Hz) × bao hình đợt ─► Panner ───┤
night thêm:    chập rè: WhiteNoise × Hann 5 ms ─► Biquad bandpass(1,3·p, Q 3) ─► Panner ──────────────────────────┤
               ri ri: SineOsc(0,7·p) × (0,5 + 0,5·sin 2π·50t)² ──────────────────────────────────────────────────┤
                                                                                                                  ▼
                                        Σ ─► FDNReverb ─► × outputGain × bù mật độ ─► LifePeak.limit ─► L, R
```

### 1.4 Tham số

| Khóa | Phạm vi | Ánh xạ | Làm mượt |
|---|---|---|---|
| density | 0–1 | crickets: số con `N = 2 + round(10·d)` (2–12). cicadas: `N = 1 + round(7·d)` (1–8). night: dế `1 + round(3·d)`, chập rè `round(3·d)`, ri ri bật khi `d ≥ 0.2` với mức `0.3 + 0.7·d`. Bù mật độ `g_d = clamp((N_ref / N)^0.35, 0.6, 1.6)`, `N_ref` = 7 (crickets), 6 (cicadas), 4 (night) | Theo sự kiện; `g_d` qua `Smoother` 500 ms |
| pitchHz | 2000–8000 | crickets: `f_i = p · r_i`, `r_i ∈ [0.94, 1.06]` cố định mỗi con. cicadas: tâm bandpass `f_c = p · r_i`, `r_i ∈ [0.85, 1.15]`. night: dế ở `0.85·p`, chập rè ở `1.3·p`, ri ri ở `0.7·p` | `Smoother` 300 ms; tần số và hệ số lọc cập nhật mỗi 32 mẫu |

Với `g_d` mũ 0,35, công suất tổng tăng chậm theo số con: từ 2 lên 12 con chỉ to thêm khoảng 2,3 dB. Mật độ đổi kết cấu, không đổi mạnh độ to.

### 1.5 Thuật toán

Dế (crickets, và phần dế của night):

1. Mỗi con khởi tạo: `r_i`, nhịp chirp `c_i ∈ [1.6, 2.8]` chirp/giây (night: `[1.2, 2.0]`), số xung điển hình `k_i ∈ {3, 4, 5}`, khoảng cách `dist_i ∈ [0, 1]`, `pan_i ∈ [−0.8, 0.8]`, đếm ngược đầu tiên ngẫu nhiên trong `[0, 1/c_i]`.
2. Biên độ: `a_i = 0.3 + 0.7·(1 − dist_i)^1.5`.
3. Một chirp: `k_i` xung (mỗi chirp lấy ngẫu nhiên `k_i − 1 … k_i + 1`, kẹp 3–5). Xung dài 18 ms ± 10%, nghỉ 14 ms. Cửa sổ `w = sin²(π·t/T)` lấy từ `LifeTable` 1024 điểm.
4. Tần số trong xung trượt nhẹ: `f(t) = f_i · (1.01 − 0.02·t/T)`. Pha sine chạy liên tục qua các xung của cùng chirp (không đặt lại pha); cửa sổ Hann bảo đảm không lách cách.
5. Khoảng giữa hai chirp: `(1/c_i) · (1 ± 0.08)` ngẫu nhiên đều. Cứ 20–60 giây, con dế nghỉ 2–8 giây.
6. Con ở xa (`dist_i > 0.6`) qua thêm `OnePole` lowpass 5 kHz.

Ve sầu (cicadas):

1. Mỗi con: `r_i`, tần số AM `am_i ∈ [120, 380]` Hz, `pan_i ∈ [−0.8, 0.8]`, khoảng cách như dế.
2. Nguồn: `WhiteNoise` → `Biquad` bandpass `f_c`, Q 5.
3. AM rè: `m = (max(0, sin))²` với `sin` từ `SineOsc` ở `am_i`. Không dùng `pow`.
4. Bao hình đợt: lên 0,8–2 giây (`e = (t/A)²`), giữ 3–15 giây có tremolo `SineLFO` 4–8 Hz sâu 0,2, tắt 1–3 giây theo hàm mũ, rồi nghỉ `(2 … 15 s)·(1.5 − d)`. Trong pha lên, tâm bandpass tăng 5%: `f_c·(1 + 0.05·e)`.

Chập rè (night): chập dài 2–4 giây, gồm xung nhiễu 5 ms có cửa sổ Hann, 8–12 xung mỗi giây, qua bandpass `1.3·p` Q 3; giữa hai chập nghỉ 6–20 giây.

Ri ri (night): `SineOsc` ở `0.7·p` nhân `(0.5 + 0.5·sin 2π·50t)²`, liên tục, mức `0.08·(0.3 + 0.7·d)`, trôi chậm ±3 dB bằng `RandomWalk` chu kỳ 5–15 giây.

Không gian: `FDNReverb.set(size: 0.6, decayS: 1.2, damping: 0.5, mix: 0.15)` cho crickets và night; cicadas dùng `(0.5, 0.8, 0.6, 0.1)`.

Đổi density khi đang phát: giọng có chỉ số ≥ N mới chuyển sang "về hưu": kêu hết chirp hoặc đợt hiện tại rồi tắt. Giọng mới bật với đếm ngược ngẫu nhiên 0–2 giây.

`outputGain` khởi điểm: crickets 0,30; cicadas 0,45; night 0,40.

### 1.6 Bộ nhớ cấp phát sẵn

- Bể 12 giọng dế: `active`, `retiring`, `osc: SineOsc`, `f`, `pulseIndex`, `pulsesInChirp`, `sampleInPulse`, `pulseLen`, `gapLen`, `untilNextChirp`, `restLeft`, `amp`, `panL`, `panR`, `lp: OnePole`.
- Bể 8 giọng ve: `noise: WhiteNoise`, `bp: Biquad`, `am: SineOsc`, `tremolo: SineLFO`, pha và bộ đếm của đợt, `panL`, `panR`.
- 3 giọng chập rè, 1 giọng ri ri, 1 `FDNReverb`, 1 `LifeTable` Hann 1024 điểm, `targets` 2 ô, các `Smoother`.

### 1.7 Ngân sách CPU

Dế: mỗi giọng đang kêu tốn một `SineOsc` và một tra bảng mỗi mẫu; thời gian kêu khoảng 16%. Ve: khoảng 20 phép tính mỗi mẫu mỗi con. Tối đa 8 ve cộng reverb khoảng 200 phép tính mỗi mẫu, tức dưới 10 triệu phép tính mỗi giây. Đạt mục tiêu 60 giây dưới 0,15 giây với dư địa lớn.

### 1.8 Test riêng

| Test | Cách đo | Ngưỡng |
|---|---|---|
| Độ to | RMS toàn phần, 3 âm | −20 ± 1,5 dBFS |
| Phổ dế | `bandEnergyFraction` ở pitchHz 4600 và 3000 | ≥ 80% năng lượng trong `[0.8·p, 1.25·p]`; đỉnh phổ trong ±8% của `p` |
| Phổ ve | như trên | ≥ 70% năng lượng trong `[0.6·p, 1.6·p]` |
| Ve có đợt | độ lệch chuẩn RMS từng giây trong 60 giây | ≥ 2 dB |
| Mật độ chirp | `debugChirpCount` trong 60 giây, crickets density 0,5 | trong `[N·1.4·60·0.85, N·2.8·60]` với N = 7 |
| night đủ lớp | đếm `debugBurstCount` > 0 và `bandEnergyFraction` quanh `0.7·p` > 2% | đạt |
| Đổi tham số | pitchHz 4600 → 3000 và density 0,5 → 1 tại giây 10 | `extraJump ≤ 0,05` |
| Chung | đỉnh, xác định, không lặp, 44,1 kHz | theo bảng chung |

### 1.9 Lỗi hay gặp

- Bắt đầu xung giữa chu kỳ sine mà không có cửa sổ: lách cách. Luôn nhân cửa sổ Hann.
- Mọi con cùng nhịp vì seed con trùng: dùng `Rng.derive` với chỉ số khác nhau cho từng con, pha và đếm ngược đầu ngẫu nhiên.
- Gọi `setBandpass` mỗi mẫu: tốn CPU. Chỉ gọi ở khối điều khiển.
- AM của ve dùng `pow`: chậm. Dùng bình phương.
- Tổng nhiều giọng vượt đỉnh: dùng bù mật độ và `LifePeak.limit`.

---

## 2. FrogsEngine · `frogs`

### 2.1 Âm dùng engine này

| id | Tên | variant | params |
|---|---|---|---|
| frogs | Ếch nhái ruộng | paddy | density 0,5; pitchHz 420 |

### 2.2 Mô tả nghe

Cánh đồng sau mưa: vài con ếch "ộp… ộp ộp" trầm ở nhiều hướng, con này dứt con kia đáp; xen một hai con nhái "rét rét" cao hơn; có khoảng lặng ngắn, nền đêm rất mỏng. Đây là âm mô phỏng, không cần giống một loài cụ thể.

Không được có: tiếng ộp giống hệt nhau lặp lại; mọi con kêu cùng lúc; tiếng ù liên tục không có khoảng nghỉ; tiếng bíp điện tử (chuỗi xung không qua cộng hưởng).

### 2.3 Sơ đồ tín hiệu

```
Ếch (mỗi con): lịch gọi đáp ─► xung đơn mẫu ở p_r Hz (jitter ±3%) + WhiteNoise·0,02
               ─► Biquad bandpass F1 (Q 6) + 0,45 × Biquad bandpass F2 = 2,3·F1 (Q 8)
               ─► × bao hình tiếng ộp ─► OnePole lowpass theo khoảng cách ─► Panner ─┐
Nhái (0–2 con): chuỗi chớp sine 6 ms ở 3·p, 15–25 chớp/giây ─► Panner ──────────────┤
Nền: PinkNoise ─► OnePole lowpass 1,5 kHz, mức −42 dBFS sau outputGain ──────────────┤
                                                                                     ▼
                     Σ ─► FDNReverb(0,5; 0,9 s; 0,6; 0,18) ─► × outputGain ─► LifePeak.limit
```

### 2.4 Tham số

| Khóa | Phạm vi | Ánh xạ | Làm mượt |
|---|---|---|---|
| density | 0–1 | Số ếch `N = 2 + round(8·d)` (2–10). Nhái: 1 con khi `d ≥ 0.3`, 2 con khi `d ≥ 0.7`. Khoảng lặng trung bình giữa hai lượt của một con `G = 8 − 6.5·d` giây | Theo sự kiện |
| pitchHz | 150–900 | Ếch: `F1_i = p · r_i`, `r_i = 0.7 + 0.7·(1 − size_i)`. Nhái: `3·p`, kẹp ≤ 2600 Hz | `Smoother` 200 ms; hệ số lọc mỗi 32 mẫu |

### 2.5 Thuật toán

1. Mỗi ếch khởi tạo: `size_i ∈ [0, 1]` (con to kêu trầm và chậm), tần số xung `p_r = 20 + 60·(1 − size_i)` Hz, độ dài tiếng ộp `L_i = 120 + 230·size_i` ms (± 15% mỗi lần), `dist_i ∈ [0, 1]`, `pan_i ∈ [−0.9, 0.9]`.
2. Một lượt gọi: 2–5 tiếng ộp, cách nhau 150–400 ms. Sau lượt: im `rng.exponential(mean: G)`, kẹp 0,4–20 giây.
3. Kích: mỗi lần pha xung quay vòng, đưa vào bộ cộng hưởng một mẫu giá trị `A_e` (khởi điểm 6,0; xem ghi chú), chu kỳ xung jitter ±3%, biên độ xung ±10%. Trong lúc kêu, thêm nhiễu trắng 0,02 cho hơi thở.
4. Bao hình tiếng ộp: lên tuyến tính 15 ms, giữ, tắt hàm mũ 60 ms. Biên độ mỗi tiếng ±12%; tiếng thứ hai trở đi của lượt nhân 0,85.
5. Quỹ đạo F1 trong tiếng ộp: tăng 8% trong 30% đầu, rồi giảm về −5% ở cuối. Đường cong này tạo âm "ộp".
6. Gọi đáp: khi một ếch kết thúc lượt, với xác suất 0,6 chọn ngẫu nhiên một ếch khác đang im, đặt đếm ngược của nó thành `uniform(0.3, 1.0)` giây nếu đếm ngược hiện tại dài hơn.
7. Khoảng cách: `gain = 0.35 + 0.65·(1 − dist)^1.3`; lowpass `4000 − 2500·dist` Hz.
8. Nhái: chuỗi chớp, mỗi chớp là sine 6 ms ở `3·p` có cửa sổ Hann, 15–25 chớp mỗi giây, chuỗi dài 0,5–2 giây, nghỉ trung bình 6–15 giây.

Ghi chú `A_e`: bandpass RBJ đỉnh 0 dB với Q 6 ở 420 Hz cho biên độ ngân khoảng `b0 / sin(w0) ≈ 0,083` cho mỗi xung đơn vị, nên cần `A_e ≈ 6` để đỉnh mỗi xung khoảng 0,5. Khi pitchHz đổi, nhân `A_e` với `sqrt(420 / F1)` để độ to giữ ổn định.

`outputGain` khởi điểm 0,5.

### 2.6 Bộ nhớ cấp phát sẵn

- Bể 10 giọng ếch: `phase`, `pulseInc`, `bp1`, `bp2: Biquad`, `noise: WhiteNoise`, `lp: OnePole`, trạng thái lượt, bộ đếm tiếng ộp và khoảng nghỉ, `amp`, `panL`, `panR`, `F1` hiện tại.
- 2 giọng nhái: `osc: SineOsc`, bộ đếm chớp và chuỗi.
- Nền: `PinkNoise`, `OnePole`. `FDNReverb` 1. `LifeTable` Hann 256 điểm.
- Nhật ký `debugBoutLog`: vòng 256 ô `(startSample: Int64, endSample: Int64)` để test đo gọi đáp.

### 2.7 Ngân sách CPU

Một ếch đang kêu: hai biquad, một lowpass, bao hình, khoảng 25 phép tính mỗi mẫu; thời gian kêu khoảng 30%. Mười ếch cộng reverb dưới 5 triệu phép tính mỗi giây.

### 2.8 Test riêng

| Test | Cách đo | Ngưỡng |
|---|---|---|
| Độ to | RMS có cổng, 120 giây | −20 ± 1,5 dBFS |
| Phổ | trọng tâm phổ của các khối hoạt động, pitchHz 420 và 250 | trong `[0.8·p, 3·p]` |
| Mật độ lượt | `debugBoutCount` trong 120 giây | trong `[0.6, 1.6] × N·120 / (G + 1.2)` |
| Gọi đáp | từ `debugBoutLog` | ≥ 30% số lượt bắt đầu trong vòng 1 giây sau khi một lượt khác kết thúc |
| Có khoảng lặng | density 0,3: tỉ lệ khối 100 ms dưới −45 dBFS | ≥ 10% |
| Đổi tham số | pitchHz 420 → 700 tại giây 10 | `extraJump ≤ 0,05` |
| Chung | đỉnh, xác định, không lặp, 44,1 kHz | theo bảng chung |

### 2.9 Lỗi hay gặp

- Xung đơn mẫu đi thẳng ra loa: lách cách. Xung chỉ được đi qua bộ cộng hưởng.
- Q quá cao: thành tiếng huýt. Giữ Q 6 và 8.
- Mọi ếch cùng F1: đơn điệu. Mỗi con một `r_i`.
- Các lượt trùng thời điểm lúc bắt đầu: đếm ngược đầu tiên ngẫu nhiên trong `[0, G]`.

---

## 3. BirdsEngine · `birds`

### 3.1 Âm dùng engine này

| id | Tên | variant | params |
|---|---|---|---|
| birds_morning | Chim buổi sáng | morning | density 0,6 |
| birds_forest | Chim trong rừng | forest | density 0,35 |
| owl | Cú đêm | owl | density 0,2 |

### 3.2 Mô tả nghe

- morning: bình minh, nhiều chim nhỏ quanh nhà: tiếng huýt lên xuống, líu lo, ríu rít, có tiếng láy; mỗi con có câu hót riêng lặp lại kèm biến tấu; có khoảng lặng ngắn.
- forest: thưa, xa, có vang rừng; thỉnh thoảng tiếng cu gáy trầm.
- owl: đêm yên, 8–30 giây mới có một tiếng "hú… hú" trầm và mềm, có vang rừng; giữa các lần gần như im.
- Ghi chú bắt buộc: đây là chim mô phỏng. Nghe ra là chim là đạt, không cần giống loài thật. Mô tả âm trong catalog đã ghi "(mô phỏng)".
- Không được có: tiếng bíp điện tử thẳng tắp không quét tần số; lách cách đầu âm tiết; cùng một câu y hệt lặp lại; tiếng chói trên 9 kHz; cú kêu đều như máy.

### 3.3 Sơ đồ tín hiệu

```
morning, forest (mỗi con):
  lịch câu hót ─► âm tiết: SineOsc(f(t) theo quỹ đạo × (1 + vibrato)) + 0,1 × SineOsc(2·f(t))
              ─► × bao hình âm tiết ─► × biên độ khoảng cách ─► OnePole lowpass ─► Panner ─► Σ
  Σ ─► FDNReverb ─► × outputGain ─► LifePeak.limit

owl (1–2 con):
  lịch tiếng cú ─► SineOsc(f0) + 0,25·SineOsc(2·f0) + 0,08·SineOsc(3·f0)
              + PinkNoise ─► Biquad bandpass(2·f0, Q 2) × −24 dB          (hơi thở)
              ─► × bao hình mềm ─► Biquad lowpass 1,2 kHz ─► Panner ─► FDNReverb(0,8; 2,0 s; 0,6; 0,3)
```

### 3.4 Tham số

| Khóa | Phạm vi | Ánh xạ | Làm mượt |
|---|---|---|---|
| density | 0–1 | morning: `N = 2 + round(8·d)` (2–10), nghỉ giữa hai câu của một con `uniform(1, 6)·(1.6 − d)` giây. forest: `N = 1 + round(5·d)` (1–6), nghỉ `uniform(3, 12)·(1.6 − d)` giây. owl: 1 con khi `d < 0.5`, 2 con khi `d ≥ 0.5`; khoảng giữa hai lần kêu `rng.exponential(mean: 30 − 22·d)` kẹp 8–45 giây | Theo sự kiện: áp dụng từ câu kế tiếp |

### 3.5 Thuật toán

Mô tả âm tiết (struct `BirdSyllable`): `f0`, `f1`, `fMid`, `shape` (0 tuyến tính, 1 hàm mũ, 2 lên rồi xuống, 3 xuống rồi lên), `durS`, `vibHz`, `vibDepth`, `amp`.

Sáu mẫu loài (số liệu là khung, mỗi con lệch cao độ ±6% và nhịp ±10% so với khung):

| Mẫu | Dùng ở | Âm tiết | Cấu trúc câu |
|---|---|---|---|
| A huýt | morning, forest | lên 2,2 → 3,4 kHz 120 ms; xuống 3,8 → 2,6 kHz 90 ms; láy 3,0 kHz vibrato 35 Hz sâu 8%, 250 ms | 4–7 âm tiết, cách 40–80 ms |
| B ríu rít | morning | chirp 3,5 → 5,5 kHz 40 ms | lặp 3–8 lần, 6–9 lần mỗi giây |
| C líu lo | morning, forest | xuống rồi lên 1,8 → 2,8 → 2,2 kHz 180 ms; nốt ngắn 2,5 kHz 60 ms | 3–5 âm tiết |
| D láy cao | morning | 4,5–6 kHz vibrato 60 Hz sâu 6%, 400 ms | 1–3 âm tiết |
| E cu gáy | forest | "cu… cu" 500–700 Hz, 300 ms mỗi tiếng, không vibrato, họa âm 2 mức 0,2 | 2–3 tiếng, cách 250 ms |
| F hai nốt | forest | 650 Hz rồi 520 Hz, 250 ms mỗi nốt | 2 nốt, 6–15 giây một lần |

Xác suất chọn mẫu cho mỗi con: morning A 30%, B 30%, C 25%, D 15%; forest A 30%, C 30%, E 25%, F 15%. Ở forest, mẫu A và C hạ 10% cao độ.

1. Khởi tạo mỗi con: chọn mẫu, sinh một câu tối đa 10 âm tiết vào kho câu cấp phát sẵn (`maxBirds × 10` ô `BirdSyllable`), khoảng cách và pan ngẫu nhiên, đếm ngược đầu tiên 0–3 giây.
2. Mỗi lần hót, biến tấu câu đã lưu: xác suất 0,3 bỏ 1–2 âm tiết cuối; 0,2 lặp lại một âm tiết; cao độ toàn câu ×(1 ± 0,04); nhịp ×(1 ± 0,1). Xác suất 0,1 sinh câu mới vào đúng ô cũ (chỉ ghi vào bộ nhớ có sẵn, an toàn thời gian thực).
3. Quỹ đạo tần số trong âm tiết (t từ 0 tới 1): tuyến tính `f0 + (f1 − f0)·t`; hàm mũ dùng hệ số nhân mỗi mẫu `k = (f1/f0)^(1/N_s)` tính một lần khi bắt đầu âm tiết; lên-xuống và xuống-lên là hai đoạn tuyến tính qua `fMid` tại `t = 0.5`. Vibrato: nhân `(1 + vibDepth·SineLFO(vibHz))`. Gọi `SineOsc.setFrequency` mỗi mẫu (chỉ là một phép nhân).
4. Bao hình âm tiết: bảng `LifeTable` 512 điểm, 20% đầu lên theo `sin²`, 80% sau xuống theo `cos²`.
5. Tránh quá đông: nếu đã có hơn 3 con đang hót, câu mới hoãn thêm 0,5–1,5 giây.
6. Khoảng cách: morning `dist ∈ [0, 1]`, `gain = 0.4 + 0.6·(1 − dist)`, lowpass `9000 − 4000·dist` Hz, reverb `(0.5, 1.0 s, 0.5, 0.15)`. forest `dist ∈ [0.4, 1]`, `gain = 0.25 + 0.5·(1 − dist)`, lowpass 5 kHz, reverb `(0.8, 2.5 s, 0.5, 0.35)`.

Cú (owl):

1. Mỗi con `f0 ∈ [350, 450]` Hz, pan `[−0.6, 0.6]`.
2. Một lần kêu: 2 tiếng (xác suất 0,75) hoặc 3 tiếng (0,25). Mỗi tiếng dài 0,25–0,4 giây, cách nhau 0,6–0,9 giây; tiếng sau thấp hơn 3%, biên độ ×0,9.
3. Bao hình: lên 60 ms theo `sin²`, giữ, tắt 150 ms theo `cos²`. Cao độ trong tiếng: tăng 2% lúc đầu, cuối tiếng giảm 6%.
4. Lần kêu đầu tiên trong 2–6 giây sau khi bắt đầu để người nghe sớm nhận ra âm.
5. Giữa các lần kêu chỉ còn đuôi vang; không thêm nền.

`outputGain` khởi điểm: morning 0,35; forest 0,45; owl 0,5.

### 3.6 Bộ nhớ cấp phát sẵn

- Bể 10 con: mẫu loài, chỉ số câu trong kho, độ dài câu, trạng thái, chỉ số âm tiết, mẫu trong âm tiết, độ dài âm tiết, khoảng nghỉ, hai `SineOsc`, một `SineLFO`, hệ số nhân tần số, `amp`, `panL`, `panR`, `lp: OnePole`, đếm ngược.
- Kho câu 100 ô `BirdSyllable`. Hai giọng cú (ba `SineOsc`, `PinkNoise`, `Biquad` bandpass, `Biquad` lowpass). `FDNReverb` 1. Hai `LifeTable` 512 điểm.

### 3.7 Ngân sách CPU

Một âm tiết đang kêu: hai `SineOsc`, một LFO, một tra bảng, một lowpass, khoảng 30 phép tính mỗi mẫu; thường không quá 4 con cùng hót. Cộng reverb, 60 giây render dưới 0,05 giây.

### 3.8 Test riêng

| Test | Cách đo | Ngưỡng |
|---|---|---|
| Độ to | RMS có cổng: morning, forest 120 giây; owl 240 giây | −20 ± 1,5 dBFS |
| Cú im giữa các lần | các khối 100 ms cách mọi tiếng cú quá 3 giây | RMS < −55 dBFS |
| Phổ | `bandEnergyFraction` trên khối hoạt động | morning ≥ 75% trong 1,8–7 kHz; forest ≥ 60% trong 0,4–6 kHz và < 10% trên 7 kHz; owl ≥ 80% trong 300–1200 Hz |
| Có quét tần số | morning: tần số đỉnh phổ theo cửa sổ 20 ms trên các khối hoạt động | độ lệch chuẩn ≥ 300 Hz |
| Mật độ | `debugPhraseCount` mỗi phút | morning [50; 160]; forest [8; 30]; owl trong 240 giây [5; 15] lần kêu |
| Có biến tấu | `debugPhraseRegenCount` sau 300 giây morning | > 0 |
| Đổi tham số | density 0,6 → 1 tại giây 10 | `extraJump ≤ 0,05` |
| Chung | đỉnh, xác định, không lặp, 44,1 kHz | theo bảng chung |

### 3.9 Lỗi hay gặp

- Vibrato quá sâu: nghe như còi hụ. Giữ dưới 10%.
- Bao hình âm tiết dốc đứng: lách cách. Dùng bảng `sin²`, `cos²`.
- Sinh câu mới bằng `Array`: cấp phát trong render. Chỉ ghi vào kho cấp phát sẵn.
- Cú kêu đều như máy: khoảng giữa các lần phải theo phân phối mũ, độ dài và cao độ mỗi tiếng đều có ngẫu nhiên.
- Họa âm bậc 2 của âm tiết 6 kHz là 12 kHz, vẫn dưới Nyquist; không thêm họa âm bậc cao hơn.

---

## 4. PurrEngine · `purr`

### 4.1 Âm dùng engine này

| id | Tên | variant | params |
|---|---|---|---|
| cat_purr | Mèo gừ gừ | cat | rateHz 25 (depth 0,7 lấy mặc định engine, không có nhãn) |

### 4.2 Mô tả nghe

Mèo nằm sát bên gừ gừ đều, rung trầm như một động cơ nhỏ. Nghe rõ nhịp thở luân phiên: thở ra dày và trầm hơn, hít vào nhẹ và hơi cao hơn, chuyển êm, có một quãng ngắt rất ngắn giữa hai pha.

Không được có: tiếng rè điện như sóng vuông 25 Hz; nhịp máy móc tuyệt đối đều; tiếng "phụt" khi đổi pha; tiếng xì cao.

### 4.3 Sơ đồ tín hiệu

```
PinkNoise L, R (ρ 0,9) × xung gừ p(φ) theo rateHz × hệ số pha
   ─► Biquad lowpass (400 Hz thở ra / 480 Hz hít vào, Q 0,7)
   ─► Biquad peak (160 Hz / 210 Hz, +6 dB, Q 2)
   ─► × độ to pha (1,0 / 0,75)
   + hơi hít vào: PinkNoise ─► Biquad bandpass 1,2 kHz (Q 0,8) × 0,03 × bao hình pha hít vào
   ─► × outputGain ─► LifePeak.limit
```

### 4.4 Tham số

| Khóa | Phạm vi | Ánh xạ | Làm mượt |
|---|---|---|---|
| rateHz | 18–32 | Tần số xung gừ; pha hít vào nhân 1,06 | `Smoother` 300 ms |
| depth | 0–1 (không nhãn) | Độ sâu điều biến: `m = 1 − depth + depth·p(φ)` | `Smoother` 200 ms |

### 4.5 Thuật toán

1. Xung gừ `p(φ)` với `φ ∈ [0, 1)` là pha của một chu kỳ gừ: `φ < 0.12` thì `sin²(π·φ / 0.24)`; còn lại `exp(−(φ − 0.12)·9)`. Tạo sẵn trong `LifeTable` 256 điểm.
2. Mỗi lần pha quay vòng: biên độ chu kỳ `1 ± 0.08`, chu kỳ jitter ±3%.
3. Pha thở: thở ra 1,6–2,2 giây, hít vào 1,2–1,8 giây, luân phiên. Giữa hai pha có quãng ngắt 40–80 ms, độ to xuống 0,4.
4. Giá trị đích của mỗi pha (lowpass, tâm peak, độ to pha, hệ số nhịp) đi qua `Smoother` 150 ms để chuyển êm; hệ số lọc cập nhật mỗi 32 mẫu.
5. Hơi hít vào chỉ có trong pha hít vào, theo cùng bao hình pha.
6. Stereo gần mono: `L = n1`, `R = 0.9·n1 + 0.436·n2`.

`outputGain` khởi điểm 2,2 (lowpass 400 Hz bỏ khoảng 3,7 dB, điều biến với depth 0,7 bỏ thêm khoảng 3,5 dB so với nhiễu hồng −20 dBFS).

### 4.6 Bộ nhớ cấp phát sẵn

3 `PinkNoise`, mỗi kênh một bộ `Biquad` lowpass và peak, 1 `Biquad` bandpass hơi thở, 1 `LifeTable` 256 điểm, 4 `Smoother`, `targets` 2 ô.

### 4.7 Ngân sách CPU

Khoảng 30 phép tính mỗi mẫu. 60 giây render dưới 0,02 giây.

### 4.8 Test riêng

| Test | Cách đo | Ngưỡng |
|---|---|---|
| Độ to | RMS toàn phần | −20 ± 1,5 dBFS |
| Phổ | `bandEnergyFraction` 20–600 Hz | ≥ 85% |
| Nhịp gừ | phổ của bao hình 2 ms (FFT trên bao hình) ở rateHz 25 và 30 | đỉnh tại `rateHz ± 1` Hz |
| Nhịp thở | tự tương quan bao hình 200 ms | đỉnh trong trễ 2,6–4,2 giây |
| Đổi tham số | rateHz 25 → 30 tại giây 10 | `extraJump ≤ 0,05` |
| Chung | đỉnh, xác định, không lặp, 44,1 kHz | theo bảng chung |

### 4.9 Lỗi hay gặp

- Dùng sóng vuông hoặc xung nhọn: thành rè điện. Dùng xung từ bảng, nguồn là nhiễu hồng.
- Đổi pha không làm mượt: "phụt". Mọi giá trị pha qua `Smoother`.
- Peak Q quá cao: ù. Giữ Q 2.
- Lowpass gặp tín hiệu gần 0 sinh số denormal: cộng 1e-20 vào đầu vào lọc.

---

## 5. HeartbeatEngine · `heartbeat`

### 5.1 Âm dùng engine này

| id | Tên | variant | params |
|---|---|---|---|
| heartbeat | Nhịp tim | calm | bpm 60 |
| womb | Trong bụng mẹ | womb | bpm 72 |

### 5.2 Mô tả nghe

- calm: "thình… thịch" chậm và đều như áp tai lên ngực, nhịp hơi co giãn tự nhiên. Nghe bằng loa iPhone vẫn phải nhận ra nhịp.
- womb: như em bé nghe trong bụng mẹ: nhịp tim đục, chìm trong tiếng ù trầm và tiếng "vù… vù" của máu chảy theo nhịp.
- Không được có: tiếng trống điện tử khô; click sắc; nhịp tuyệt đối đều như máy đếm nhịp; tiếng ù chói.

### 5.3 Sơ đồ tín hiệu

```
Lịch nhịp: chu kỳ T = 60/bpm × (1 + HRV)
 S1 tại t1:            SineOsc(42 + 18·e^(−t/0,03) Hz) × ExpDecay(8 ms; 0,035 s)
                       ─► làm giàu họa âm: 0,7·SoftClip(1,8·x) + 0,3·x
                       + click: WhiteNoise × Hann 6 ms ─► OnePole lowpass 300 Hz × 0,2
 S2 tại t1 + clamp(0,3·T; 0,15 s; 0,33 s): như S1 với 50 + 15·e^(−t/0,025) Hz, τ 25 ms, biên độ ×0,7, click ×0,15
 ─► Biquad lowpass 900 Hz (calm) hoặc 200 Hz (womb) ─► mono
womb thêm: BrownNoise L, R (ρ 0,7) ─► Biquad lowpass 300 Hz                     (nền ù)
           PinkNoise ─► Biquad bandpass 250 Hz (Q 0,9) × bao hình "vù" theo nhịp  (máu chảy)
 ─► × outputGain ─► LifePeak.limit
```

### 5.4 Tham số

| Khóa | Phạm vi | Ánh xạ | Làm mượt |
|---|---|---|---|
| bpm | 40–120 | `T = 60/bpm`. HRV: `T·(1 + 0.02·(2·rw − 1))` với `rw` từ `RandomWalk` chu kỳ 4–10 giây, cộng nhiễu mỗi nhịp ±0,7%. Tổng dao động không quá ±2% | bpm mới áp dụng từ nhịp kế, chuyển dần qua 3 nhịp (nội suy tuyến tính chu kỳ) |

### 5.5 Thuật toán

1. Bộ đếm mẫu kiểu `Double` giữ thời điểm nhịp kế tiếp; tới hạn thì kích S1 và đặt hẹn S2.
2. S1: `ExpDecay.trigger(attackMs: 8, decayS: 0.035, peak: a1, sampleRate:)` với `a1 = 1 ± 0.06`; tần số `SineOsc` trượt `42 + 18·e^(−t/0.03)` Hz, cập nhật mỗi 32 mẫu. Lấy `x = sin × env`, làm giàu họa âm `y = 0.7·SoftClip.process(1.8·x) + 0.3·x` để loa điện thoại (kém dưới 150 Hz) vẫn phát ra phần 120–400 Hz.
3. Click S1: nhiễu trắng 6 ms có cửa sổ Hann, qua `OnePole` lowpass 300 Hz, mức 0,2.
4. S2 ở `t1 + clamp(0.3·T, 0.15, 0.33)` giây: tần số `50 + 15·e^(−t/0.025)`, decay 0,025 giây, biên độ `0.7·(1 ± 0.06)`, click 0,15.
5. calm: lowpass 900 Hz cho mềm; mono, không vang (áp sát ngực).
6. womb: nhịp qua lowpass 200 Hz, nhân 1,2 (đục vì đi qua mô). Nền: nhiễu nâu lowpass 300 Hz, mức sao cho nền chiếm khoảng 40% công suất tổng. "Vù": nhiễu hồng qua bandpass 250 Hz, bao hình bắt đầu ở `t1 + 0.08·T`, lên 80 ms, tắt hàm mũ τ 250 ms, đỉnh 0,6 ± 10%.
7. Stereo: nhịp mono (`L = R`); nền womb tương quan 0,7.

`outputGain` khởi điểm: calm 0,9; womb 0,7.

### 5.6 Bộ nhớ cấp phát sẵn

2 `SineOsc`, 4 `ExpDecay` (S1, S2, hai click), `WhiteNoise`, 3 `OnePole`, 4 `Biquad`, 2 `BrownNoise`, 1 `PinkNoise`, 1 `RandomWalk`, `LifeTable` Hann 256 điểm.

### 5.7 Ngân sách CPU

Dưới 25 phép tính mỗi mẫu. 60 giây render dưới 0,02 giây.

### 5.8 Test riêng

| Test | Cách đo | Ngưỡng |
|---|---|---|
| Độ to | calm: RMS có cổng; womb: RMS toàn phần | −20 ± 1,5 dBFS |
| Nhịp | `onsets` trên bao hình 5 ms, lấy onset S1 (onset lớn hơn trong mỗi cặp), 120 giây | khoảng trung bình `60/bpm ± 1%` |
| Co giãn tự nhiên | độ lệch chuẩn khoảng S1–S1 | từ 0,4% tới 3% của T |
| Vị trí S2 | ở bpm 60 và 100 | `0.3·T ± 10%` (sau khi kẹp) |
| Nghe được trên loa điện thoại | calm: `bandEnergyFraction` | ≥ 60% dưới 250 Hz và ≥ 15% trong 120–400 Hz |
| womb trầm | `bandEnergyFraction` dưới 500 Hz | ≥ 85% |
| Đổi tham số | bpm 60 → 100 tại giây 10 | chu kỳ hội tụ trong 4 nhịp; `extraJump ≤ 0,05` |
| Chung | đỉnh, xác định, không lặp, 44,1 kHz | theo bảng chung |

### 5.9 Lỗi hay gặp

- Sine 45 Hz trơn: gần như không nghe thấy trên loa iPhone. Bắt buộc làm giàu họa âm.
- Click quá sắc: qua lowpass 300 Hz.
- S2 dính vào S1 ở nhịp nhanh: kẹp tối thiểu 0,15 giây.
- HRV quá mạnh: nghe như loạn nhịp. Giới hạn ±2%.
- Nền womb lấn nhịp: giữ nền ≤ 40% công suất.

---

## 6. MotorEngine · `motor`

### 6.1 Âm dùng engine này

| id | Tên | variant | params |
|---|---|---|---|
| fan | Quạt bàn | fan | speed 0,5; humHz 100 |
| ceiling_fan | Quạt trần | ceiling_fan | speed 0,4; humHz 50 |
| ac | Máy lạnh | ac | speed 0,5; humHz 50 |
| fridge | Tủ lạnh | fridge | speed 0,3; humHz 50 |
| vacuum | Máy hút bụi | vacuum | speed 0,7; humHz 180 |
| hair_dryer | Máy sấy tóc | hair_dryer | speed 0,7; humHz 220 |
| washer | Máy giặt | washer | speed 0,5; humHz 60 |
| airplane | Khoang máy bay | airplane | speed 0,6; humHz 120 |
| car_ride | Xe chạy đêm | car | speed 0,5; humHz 40 |
| spaceship | Phi thuyền | spaceship | speed 0,5; humHz 55 |

### 6.2 Mô tả nghe

| variant | Nghe như |
|---|---|
| fan | Quạt điện số vừa: gió đều, hơi "phạch phạch" rất nhẹ của cánh, ù mô-tơ gần như không nghe |
| ceiling_fan | Quạt trần quay chậm: "vù… vù…" đều theo cánh, gió lùa nhẹ, hơi đổi hướng theo vòng quay |
| ac | Máy lạnh chạy êm: gió dịu, ù điện 50 Hz rất nhỏ, luồng gió lên xuống chậm |
| fridge | Tủ lạnh trong bếp: ù máy nén trầm, thỉnh thoảng tiếng gas sủi ngắn |
| vacuum | Máy hút bụi: gió mạnh, tiếng tua-bin rít vừa phải quanh 1–1,5 kHz |
| hair_dryer | Máy sấy tóc: luồng gió sáng, tiếng mô-tơ rít nhỏ |
| washer | Máy giặt: lồng quay, nước sóng sánh theo nhịp, cứ ít giây lại dừng rồi đảo chiều |
| airplane | Khoang máy bay: tiếng ù dày, đều, phần lớn ở dải 300–3000 Hz, nền trầm |
| car | Ngồi trong xe đường dài ban đêm: ù máy 40 Hz, tiếng lốp, thỉnh thoảng đổi mặt đường và xóc nhẹ |
| spaceship | Con tàu giữa không gian: ù trầm 55 Hz có nhịp phách rất chậm, không có gì chói |

Không được có: ù 50 Hz to và chói như rè điện; tiếng rít cao khó chịu (riêng máy hút bụi được rít ở mức vừa phải); nhịp cơ học đều tăm tắp hàng phút (quạt trần và máy giặt có nhịp tự nhiên nhưng có dao động); lách cách khi đổi tốc độ.

### 6.3 Sơ đồ tín hiệu

```
Nhiễu: (Pink | Brown | White) L, R theo ρ ─► Biquad highpass(lo) ─► Biquad lowpass(hi theo speed)
       ─► × nhịp AM (nếu variant có) ─► × mức nhiễu theo speed ──────────────────────────────────┐
Ù:     Σ_k a_k · SineOsc(k · f_hum · (1 + wobble + δ_k)) ─► × mức ù (mono) ───────────────────────┤
Thêm theo variant: sủi gas | sóng sánh + đảo chiều | đổi mặt đường + xóc | bandpass quét ─────────┤
                                                                                                  ▼
                                                  Σ ─► × outputGain[variant] ─► LifePeak.limit ─► L, R
```

### 6.4 Tham số

| Khóa | Phạm vi | Ánh xạ | Làm mượt |
|---|---|---|---|
| speed | 0–1 | Theo bảng variant: mức nhiễu, độ sáng (lowpass), hệ số tần số ù, nhịp | `Smoother` 400 ms |
| humHz | 30–400 | `f_hum = humHz × hệ số speed` của variant. Variant khóa theo điện lưới (ceiling_fan, ac, fridge, washer) dùng thẳng humHz, nên người dùng ở nơi điện 60 Hz chỉnh được | `Smoother` 300 ms |

### 6.5 Thuật toán và bảng hằng số

Mức ù tính bằng dB so với mức tham chiếu: biên độ sine của họa âm k là `A_k = 0.141 · 10^(L/20) · a_k`, trong đó 0,141 là biên độ của sine có RMS −20 dBFS. Mức nhiễu là hệ số nhân trên nguồn nhiễu (RMS nguồn khoảng −20 dBFS). Sau cùng `outputGain` đưa tổng về −20 dBFS. Agent được chỉnh mọi hằng trong bảng ±6 dB theo tai, miễn test vẫn đạt.

| variant | Nhiễu: màu; highpass; lowpass theo s | Mức nhiễu | ρ | `f_hum` | Họa âm `a_k` | Mức ù L | Wobble | Nhịp, thêm |
|---|---|---|---|---|---|---|---|---|
| fan | hồng; 180 Hz; `3500 + 4000·s` | `0.55 + 0.9·s` | 0,6 | `humHz·(0.9 + 0.2·s)` | 1; 0,5; 0,25; 0,12 | −24 dB | FM ±0,3%, `RandomWalk` 2–6 s | AM cánh `12 + 14·s` Hz, sâu 0,06 |
| ceiling_fan | hồng; 120 Hz; `2200 + 1300·s` | `0.7 + 0.6·s` | 0,5 | `humHz` | 1; 0,3 | −30 dB | — | "vù" tần số `b = 2.0 + 1.5·s` Hz; xem bước 2 |
| ac | hồng; 150 Hz; `2500 + 2000·s` | `0.6 + 0.6·s` | 0,7 | `humHz` | 1; 0,7 | −32 dB | — | mức gió `RandomWalk` ±1,5 dB, chu kỳ 5–15 s |
| fridge | 0,5 nâu + 0,5 hồng; 60 Hz; 1500 Hz | 0,35 | 0,8 | `humHz` | 1; 0,8; 0,4; 0,2 | `−8 + 4·(s − 0.3)` dB | AM ±0,5%, `SineLFO` 0,3 Hz | sủi gas; xem bước 4 |
| vacuum | trắng; 300 Hz; `6000 + 3000·s` | `0.7 + 0.4·s` | 0,6 | `humHz·(0.85 + 0.3·s)` | a1 0,2; a2 0,15; a5 0,6; a6 0,8; a7 0,5; a8 0,3 | −14 dB | FM ±0,5%, `RandomWalk` 1–4 s | — |
| hair_dryer | 0,6 trắng + 0,4 hồng; 400 Hz; `5000 + 3000·s` | `0.7 + 0.4·s` | 0,5 | `humHz·(0.9 + 0.2·s)` | a1 0,3; a2 0,2; a4 1; a8 0,4 | −16 dB | AM 30 Hz sâu 0,04 | — |
| washer | hồng (nước) 200 Hz; 1200 Hz; cộng nâu lowpass 150 Hz mức 0,3 | 0,8 | 0,5 | `humHz` | 1; 0,5; 0,25 | −22 dB | — | sóng sánh và đảo chiều; xem bước 3 |
| airplane | hồng 300 Hz; 3000 Hz; cộng nâu lowpass 150 Hz mức 0,5 | `0.8 + 0.3·s` | 0,7 | `humHz·(0.95 + 0.1·s)` | 1; 0,6; 0,4; 0,3; 0,2; 0,1 | −20 dB | FM ±0,2%, `RandomWalk` 5–12 s | mức `RandomWalk` ±1 dB, 8–20 s |
| car | hồng (lốp) 200 Hz; 1500 Hz; cộng nâu lowpass 120 Hz mức 0,6 | `0.6 + 0.6·s` | 0,6 | `humHz·(0.8 + 0.4·s)` | 1; 0,7; 0,4; 0,2 | −14 dB | FM ±1%, `RandomWalk` 3–10 s (nhấp ga) | đổi mặt đường và xóc; xem bước 5 |
| spaceship | nâu; 20 Hz; 2500 Hz | 0,6 | 0,8 | `humHz·(0.95 + 0.1·s)` | 1; 0,5; 0,35; 0,25; 0,15; 0,1 | −6 dB | lệch `δ_k = ±0.0015·k` (dấu xen kẽ) tạo phách chậm | nhánh bandpass quét; xem bước 6 |

`outputGain` khởi điểm: fan 0,9; ceiling_fan 1,0; ac 1,1; fridge 1,6; vacuum 0,7; hair_dryer 0,75; washer 1,0; airplane 0,9; car 1,0; spaceship 1,2.

Các bước riêng:

1. Chung: họa âm dùng tối đa 8 `SineOsc`, tần số đặt mỗi 32 mẫu. Pha khởi đầu ngẫu nhiên. Họa âm nào vượt `0.45·sr` thì tắt.
2. ceiling_fan: bao hình "vù" `v(φ) = 0.65 + 0.35·sin²(π·φ)` với φ là pha của `b` Hz, nhân vào nhiễu. Thêm nhánh nhiễu hồng qua `SVF` bandpass có tâm quét `600 + 300·v` Hz, mức 0,3. Pan dao động `±0.15·sin(2π·φ_quay)` với vòng quay bằng `b / 3` (quạt 3 cánh). Tần số `b` jitter ±2% mỗi vòng.
3. washer: tần số sóng sánh `w = 0.5 + 0.5·s` Hz; bao hình nước `g = 0.25 + 0.75·q²` với `q = 0.5 − 0.5·cos(2π·φ_w)`; tâm bandpass nước quét `400 + 500·g` Hz. Cứ 8–15 giây (ngẫu nhiên) lồng dừng: `g` về 0,1 trong 400 ms, giữ 1–2 giây, lên lại trong 600 ms, pha sóng sánh đặt ngẫu nhiên lại.
4. fridge: mỗi 30–90 giây một đợt gas sủi 1–2 giây: nhiễu hồng qua bandpass 900 Hz Q 1,5, nhân AM ngẫu nhiên 8–15 Hz, mức 0,2, lên và tắt 300 ms.
5. car: mỗi 20–60 giây đổi mặt đường trong 5–15 giây: mức lốp ±3 dB và lowpass lốp ±25%, chuyển trong 2 giây. Xóc 1–2 lần mỗi phút: sine 35 Hz nhân `ExpDecay(5 ms, 0.12 s)`, mức 0,3, kèm lốp tăng 2 dB trong 150 ms.
6. spaceship: nhánh nhiễu nâu qua `SVF` bandpass Q 2, tâm quét 300–1200 Hz theo `RandomWalk` chu kỳ 8–20 giây, mức 0,25. Không có năng lượng đáng kể trên 3 kHz.
7. Stereo: nhiễu theo ρ của bảng; ù mono; riêng ceiling_fan có pan dao động.

### 6.6 Bộ nhớ cấp phát sẵn

Tối đa 4 nguồn nhiễu (2 màu × 2 kênh), 8 `SineOsc`, mỗi kênh 4–6 `Biquad`, 2 `SVF`, 3 `RandomWalk`, 2 `SineLFO`, 1 `ExpDecay`, `targets` 2 ô, các `Smoother`. Engine chỉ khởi tạo phần variant cần, nhưng bố trí bộ nhớ giống nhau cho mọi variant để code đơn giản.

### 6.7 Ngân sách CPU

8 sine cộng khoảng 10 biquad, chừng 90 phép tính mỗi mẫu, khoảng 4–5 triệu phép tính mỗi giây. 60 giây render khoảng 0,03 giây.

### 6.8 Test riêng

| Test | Cách đo | Ngưỡng |
|---|---|---|
| Độ to | RMS toàn phần, cả 10 âm ở tham số catalog | −20 ± 1,5 dBFS |
| Phổ theo dải | `bandEnergyFraction` trong `[lo/2, hi·1.5]` của variant | ≥ 70% |
| Có ù | fridge, ac, car, airplane, spaceship: `averagePowerSpectrum` FFT 16 384 | có vạch trong ±2% của `f_hum` hoặc `2·f_hum`, cao hơn trung vị vùng lân cận ≥ 10 dB |
| Tua-bin | vacuum | đỉnh phổ trong 900–1600 Hz |
| Không chói | spaceship: năng lượng trên 3 kHz | < 5% |
| Nhịp quạt trần | phổ bao hình 20 ms | đỉnh tại `2.0 + 1.5·s` Hz ± 0,2 (s = 0,4 cho 2,6 Hz) |
| Máy giặt | phổ bao hình, và số quãng dừng | đỉnh tại `0.5 + 0.5·s` ± 0,1 Hz; ≥ 2 quãng sụt > 6 dB dài ≥ 0,8 giây trong 60 giây |
| Không đều như máy | fan, ac, airplane, spaceship: `envelopeAutocorrMax` bao hình 100 ms, trễ 3–30 giây | < 0,5 |
| Đổi tham số | speed 0,5 → 0,9 và humHz 50 → 60 tại giây 10 | `extraJump ≤ 0,05` |
| Chung | đỉnh, xác định, không lặp, 44,1 kHz | theo bảng chung |

### 6.9 Lỗi hay gặp

- Ù quá to: thành rè điện. Bám mức ù trong bảng.
- Đổi hệ số lọc không làm mượt: tiếng "rẹt" như khóa kéo. Mọi tần số qua `Smoother`.
- Máy giặt đảo chiều đột ngột: lách cách. Dùng dốc 400 ms và 600 ms.
- Mọi họa âm bắt đầu cùng pha 0: quá độ gắt lúc bật. Pha ngẫu nhiên.
- Gas tủ lạnh quá to: giữ mức 0,2.

---

## 7. TrainEngine · `train`

### 7.1 Âm dùng engine này

| id | Tên | variant | params |
|---|---|---|---|
| train | Tàu đêm | night_train | speed 0,5 |

### 7.2 Mô tả nghe

Ngồi trong toa tàu đêm: tiếng ầm trầm liên tục, "cạch cạch… cạch cạch" đều theo từng đoạn ray, toa lắc nhẹ làm âm lúc đục lúc trong; thỉnh thoảng qua ghi (một chuỗi cạch không đều) hoặc qua cầu (ầm rỗng hơn vài giây).

Không được có: còi tàu; tiếng phanh rít; loa thông báo; tiếng cạch khô như gõ gỗ; nhịp cạch đều tuyệt đối.

### 7.3 Sơ đồ tín hiệu

```
Ầm:   BrownNoise L, R (ρ 0,8) ─► Biquad highpass 30 Hz ─► Biquad lowpass f_lp
      + PinkNoise ─► Biquad bandpass 450 Hz (Q 0,5, dải khoảng 200–1000 Hz) × 0,3
      f_lp = 250 Hz × (1 + 0,25·SineLFO(0,3 Hz) + 0,1·(RandomWalk − 0,5))      (toa lắc)
Cạch: lịch khớp ray ─► xung A_e ─► Biquad bandpass 420 Hz (Q 8) + 0,5 × Biquad bandpass 1,9 kHz (Q 12)
      + SineOsc 70 Hz × ExpDecay(2 ms; 0,04 s) × 0,5
      + WhiteNoise × Hann 10 ms ─► OnePole lowpass 2 kHz × 0,3 ─► Panner
Σ ─► Biquad lowpass toàn cục 3 kHz (trong toa) ─► × outputGain ─► LifePeak.limit
```

### 7.4 Tham số

| Khóa | Phạm vi | Ánh xạ | Làm mượt |
|---|---|---|---|
| speed | 0–1 | Vận tốc `v = 30 + 60·s` km/h. Khoảng khớp ray `T_r = 25 / (v/3.6)` giây (60 km/h: 1,5 giây). Khoảng hai trục trong cặp `Δ = 2.5 / (v/3.6)` giây. Giá chuyển hướng sau đến sau `14 / (v/3.6)` giây. Mức ầm `× (0.7 + 0.6·s)` (thêm khoảng 6 dB từ 30 lên 90 km/h) | `Smoother` 3 giây trên `v`: tàu tăng giảm tốc từ từ |

### 7.5 Thuật toán

1. Đếm ngược khớp ray theo `T_r` hiện tại, jitter ±3% mỗi khớp (các mối ray không đều).
2. Mỗi khớp sinh 4 tiếng cạch: giá trước ở 0 và Δ (biên độ 1,0 và 0,85, mỗi tiếng ×(1 ± 0,15)); giá sau ở `14/(v/3.6)` và thêm Δ (biên độ 0,6 và 0,5). Pan giá trước −0,15, giá sau +0,15.
3. Mỗi tiếng cạch: xung đơn mẫu `A_e` (khởi điểm 3,0) vào hai bộ cộng hưởng; tần số mỗi bộ ±4% mỗi lần; cộng thump sine 70 Hz và một chớp nhiễu 10 ms đã lowpass.
4. Qua ghi: mỗi 60–180 giây, một cụm 3–6 tiếng cạch không đều trong 1,5 giây, biên độ 0,6–1,0.
5. Qua cầu: mỗi 2–4 phút, trong 5–10 giây ầm thêm `Biquad` peak 150 Hz +2 dB và giảm lowpass 15%, chuyển trong 1 giây.
6. Lowpass toàn cục 3 kHz mô phỏng nghe từ trong toa.

`outputGain` khởi điểm 1,2.

### 7.6 Bộ nhớ cấp phát sẵn

4 nguồn nhiễu, khoảng 10 `Biquad`, bể 8 giọng cạch (`bp1`, `bp2: Biquad`, `thump: SineOsc`, `env: ExpDecay`, `noise: WhiteNoise`, bộ đếm chớp, `panL`, `panR`), 1 `SineLFO`, 1 `RandomWalk`, `LifeTable` Hann 256 điểm, `targets` 1 ô.

### 7.7 Ngân sách CPU

Ầm khoảng 30 phép tính mỗi mẫu; mỗi tiếng cạch kéo dài dưới 80 ms. 60 giây render dưới 0,04 giây.

### 7.8 Test riêng

| Test | Cách đo | Ngưỡng |
|---|---|---|
| Độ to | RMS toàn phần | −20 ± 1,5 dBFS |
| Nhịp ray | `onsets` trên bao hình của tín hiệu đã highpass 800 Hz, gom cụm theo khớp; speed 0,5 và 0,9, bỏ 10 giây đầu | chu kỳ khớp trung bình `T_r ± 3%` |
| Phổ | `bandEnergyFraction` dưới 500 Hz | ≥ 60% |
| Không có còi | `narrowPeakRun` trong 300–3000 Hz | < 0,5 giây |
| Đổi tham số | speed 0,5 → 0,9 tại giây 10 | `extraJump ≤ 0,05`; chu kỳ khớp đạt giá trị mới trong 5 giây |
| Chung | đỉnh, xác định, không lặp, 44,1 kHz | theo bảng chung |

### 7.9 Lỗi hay gặp

- Tiếng cạch khô và sắc: thiếu bộ cộng hưởng và lowpass.
- Nhịp tuyệt đối đều: thêm jitter ±3%.
- Đổi tốc độ tức thì: nghe giả. Làm mượt `v` trong 3 giây.
- Nhiễu nâu chứa nhiều năng lượng dưới 30 Hz: phí khoảng trống đỉnh. Đã có highpass 30 Hz.

---

## 8. TicksEngine · `ticks`

### 8.1 Âm dùng engine này

| id | Tên | variant | params |
|---|---|---|---|
| clock | Đồng hồ tích tắc | clock | bpm 60 |

### 8.2 Mô tả nghe

Đồng hồ treo tường trong phòng yên tĩnh: "tích… tắc…" đều tuyệt đối; tích hơi sáng, tắc hơi trầm; có chút vang vỏ gỗ và phòng nhỏ.

Không được có: tiếng bíp; nhịp trôi theo thời gian; hai tiếng giống hệt nhau như dập khuôn; tiếng rè nền.

### 8.3 Sơ đồ tín hiệu

```
Lưới nhịp chính xác ─► kích: WhiteNoise × ExpDecay(0,2 ms; 0,6 ms)   (tắc: decay 0,9 ms)
   tích: Biquad bandpass 3,0 kHz (Q 5) + 0,4 × Biquad bandpass 6,2 kHz (Q 8)
   tắc:  Biquad bandpass 2,4 kHz (Q 5) + 0,4 × Biquad bandpass 5,1 kHz (Q 8), biên độ ×0,85
   + vỏ gỗ: Biquad bandpass 900 Hz (Q 3) × 0,3
─► Panner(+0,15) ─► FDNReverb(0,25; 0,35 s; 0,6; 0,12) ─► × outputGain ─► LifePeak.limit
```

### 8.4 Tham số

| Khóa | Phạm vi | Ánh xạ | Làm mượt |
|---|---|---|---|
| bpm | 40–120 | Khoảng nhịp `I = 60/bpm` giây. Vị trí nhịp kế giữ bằng `Double`: `next += I·sr`, không cộng dồn sai số | Áp dụng từ nhịp kế; không làm mượt |

### 8.5 Thuật toán

1. Bộ đếm mẫu `Int64` tăng mỗi mẫu; khi đạt `Int64(next)` thì kích. Sai số mỗi nhịp tối đa một mẫu và không cộng dồn.
2. Luân phiên tích và tắc. Mỗi lần gõ: biên độ ±4%, tần số các bộ cộng hưởng ±1%, decay kích ±10%. Nhiễu kích luôn mới nên không có hai tiếng giống hệt.
3. Bộ cộng hưởng chạy liên tục (rẻ); đặt lại tần số ngay trước khi kích, không trong lúc đang ngân.
4. Không thêm lệch nhịp tích-tắc (beat error); đặc tả yêu cầu nhịp chính xác.

Chuẩn hóa theo đỉnh: `outputGain` khởi điểm 3,0, chỉnh để đỉnh −3 ± 1 dBFS. RMS có cổng chỉ ghi vào log test (dự kiến khoảng −30 dBFS).

### 8.6 Bộ nhớ cấp phát sẵn

`WhiteNoise`, 5 `Biquad`, 1 `ExpDecay`, `FDNReverb`, bộ đếm mẫu `Int64`, `next: Double`, `targets` 1 ô.

### 8.7 Ngân sách CPU

Dưới 40 phép tính mỗi mẫu kể cả reverb. 60 giây render dưới 0,03 giây.

### 8.8 Test riêng

| Test | Cách đo | Ngưỡng |
|---|---|---|
| Đỉnh | 3 seed × 120 giây | −3 ± 1 dBFS |
| Nhịp chính xác | `onsets` trên bao hình 1 ms, 120 giây | khoảng trung bình `I ± 0.1` ms; lệch so với lưới lý tưởng ≤ 1 mẫu + 0,2 ms ở mọi nhịp |
| Tích khác tắc | trọng tâm phổ của nhịp lẻ so với nhịp chẵn | khác nhau ≥ 10% |
| Không dập khuôn | tương quan chuẩn hóa giữa hai tiếng tích liên tiếp (cửa sổ 20 ms quanh onset) | < 0,95 |
| Đổi tham số | bpm 60 → 90 tại giây 10 | các khoảng sau đó bằng 0,6667 giây ± 1 mẫu; `extraJump ≤ 0,05` |
| Chung | xác định, không lặp, 44,1 kHz | theo bảng chung |

### 8.9 Lỗi hay gặp

- Dùng thời gian hệ thống hoặc cộng dồn `Float`: nhịp trôi. Đếm mẫu bằng `Double`/`Int64`.
- Kích quá dài: nghe như gõ gỗ đục.
- Q quá cao: thành tiếng bíp.
- Vang quá dài: nghe như hội trường.

---

## 9. TypingEngine · `typing`

### 9.1 Âm dùng engine này

| id | Tên | variant | params |
|---|---|---|---|
| typing | Gõ phím | keyboard | pace 0,5 |

### 9.2 Mô tả nghe

Một người gõ bàn phím đều tay: từng cụm phím theo nhịp từ, phím cách đục và dài hơn, thỉnh thoảng xóa vài phím liền, có lúc dừng nghĩ vài giây. Mỗi phím nghe hơi khác nhau theo vị trí trên bàn phím.

Không được có: gõ đều như máy; tiếng phím giống hệt nhau; lách cách chói gắt; tiếng chuột, tiếng chuông.

### 9.3 Sơ đồ tín hiệu

```
Bộ tạo nhịp gõ: từ (3–8 phím) ─► phím cách ─► nghỉ sau từ ─► đôi khi xóa, đôi khi nghỉ nghĩ
Mỗi phím k:
  nhấn: click (WhiteNoise × Hann 2 ms ─► Biquad highpass 2 kHz)
      + thân (WhiteNoise × ExpDecay(0,3 ms; 6–12 ms) ─► Biquad bandpass f_k, Q_k)
      + chạm đáy (SineOsc 180–260 Hz × ExpDecay(1 ms; 10 ms) × 0,3)
  nhả sau 50–90 ms: click × 0,25 qua Biquad bandpass 1,3·f_k
  phím cách: thân bandpass 700–900 Hz, decay 25 ms, thêm hai click cách 8 ms (thanh cân bằng)
─► Panner(pan_k) ─► Σ ─► FDNReverb(0,2; 0,3 s; 0,6; 0,1) ─► × outputGain ─► LifePeak.limit
```

### 9.4 Tham số

| Khóa | Phạm vi | Ánh xạ | Làm mượt |
|---|---|---|---|
| pace | 0–1 | Khoảng giữa hai phím trong từ theo phân phối log-chuẩn: `IKI = m · exp(0.35·g)`, `g = rng.gaussian()`, trung vị `m = 300 − 190·pace` ms (300 → 110). Nghỉ sau từ `uniform(200, 500)·(1.3 − 0.6·pace)` ms. Nghỉ nghĩ mỗi 10–30 giây, dài 2–6 giây | Áp dụng cho phím kế tiếp |

### 9.5 Thuật toán

1. Khởi tạo bảng 30 phím: `f_k ∈ [1000, 3000]` Hz, `Q_k ∈ [4, 8]`, decay thân 6–12 ms, `pan_k = −0.3 + 0.6·k/29` (trái sang phải). Phím 28 là phím cách, phím 29 là phím xóa.
2. Độ dài từ 3–8 phím, nghiêng về 4–5. Phím kế: 60% chọn trong ±8 vị trí so với phím trước, 40% chọn bất kỳ.
3. Sau mỗi từ là phím cách. Với xác suất 0,08 mỗi từ, chèn 2–4 lần phím xóa liên tiếp, khoảng 90 ms.
4. Biên độ mỗi lần nhấn ±15%. Tiếng nhả cách nhấn 50–90 ms.
5. Giọng chồng nhau được (nhấn phím mới khi tiếng nhả cũ chưa xong); bể 12 giọng, hết chỗ thì cướp giọng nhỏ nhất.

Chuẩn hóa theo đỉnh: `outputGain` khởi điểm 2,5, chỉnh để đỉnh −3 ± 1 dBFS. RMS có cổng ghi vào log test (dự kiến khoảng −26 dBFS).

### 9.6 Bộ nhớ cấp phát sẵn

Bảng 30 phím (`f`, `Q`, `decay`, `pan`), bể 12 giọng (`noise: WhiteNoise`, `bp: Biquad`, `hp: Biquad`, `thump: SineOsc`, hai `ExpDecay`, bộ đếm nhả, `panL`, `panR`), `FDNReverb`, `LifeTable` Hann 128 điểm, `targets` 1 ô.

### 9.7 Ngân sách CPU

Thường 2–4 giọng cùng kêu, mỗi giọng khoảng 40 phép tính mỗi mẫu. 60 giây render dưới 0,03 giây.

### 9.8 Test riêng

| Test | Cách đo | Ngưỡng |
|---|---|---|
| Đỉnh | 3 seed × 120 giây | −3 ± 1 dBFS |
| Tốc độ gõ | `debugKeyCount` mỗi phút, pace 0,5 | 180–320 |
| pace có tác dụng | pace 1,0 so với 0,5 | số phím mỗi phút gấp ≥ 1,4 lần |
| Có nghỉ | khoảng giữa hai onset lớn hơn 1,5 giây | ≥ 1 lần mỗi 30 giây |
| Phổ | `bandEnergyFraction` 700–5000 Hz | ≥ 60% |
| Không dập khuôn | tương quan giữa hai lần nhấn liên tiếp (cửa sổ 15 ms) | < 0,95 |
| Đổi tham số | pace 0,5 → 1 tại giây 10 | `extraJump ≤ 0,05` |
| Chung | xác định, không lặp, 44,1 kHz | theo bảng chung |

### 9.9 Lỗi hay gặp

- Mọi phím dùng một bộ lọc: đơn điệu. Dùng bảng 30 phím.
- Khoảng giữa phím phân phối đều: nghe như máy. Dùng log-chuẩn.
- Tiếng nhả to bằng tiếng nhấn: giả. Giữ 0,25.
- Vang lớn: nghe như gõ trong hội trường.

---

## 10. BabbleEngine · `babble`

### 10.1 Âm dùng engine này

| id | Tên | variant | params |
|---|---|---|---|
| cafe | Quán cà phê | cafe | people 12 |
| library | Thư viện | library | people 4 |
| crowd | Đám đông xa | crowd | people 30 |

### 10.2 Mô tả nghe

- cafe: quán cà phê đông vừa: tiếng người nói lao xao từ nhiều hướng, lúc to lúc nhỏ theo câu, thỉnh thoảng ly tách va nhẹ, thìa khuấy.
- library: vài chỗ thì thầm rất khẽ, lật trang thưa, phòng rộng và yên.
- crowd: đám đông ở xa, dày và đục, như sảnh lớn.
- Ghi chú bắt buộc: đây là tiếng người mô phỏng. Không bao giờ được nghe ra từ hay chữ nào.
- Không được có: âm sắc giống giọng thật hay từ có nghĩa; giọng robot có cao độ rõ; tiếng cười, tiếng hét; tiếng ly vỡ; tiếng chói.

### 10.3 Sơ đồ tín hiệu

```
Mỗi giọng (tối đa 12):
  PinkNoise ─► phổ tiếng nói: Biquad highpass 120 Hz ─► Biquad peak 500 Hz (+4 dB, Q 0,8) ─► OnePole lowpass 1 kHz  = s
  formant = SVF(F1, Q 5).bp + 0,7·SVF(F2, Q 7).bp, cả hai nhận s
  v = 0,45·s + 0,55·formant
  ─► × bao hình âm tiết (3–6 Hz) × trạng thái lượt nói ─► OnePole lowpass theo khoảng cách ─► Panner ─► Σ
Nền đông (khi people > 12): PinkNoise L, R ─► phổ tiếng nói ─► 4 nhánh Biquad bandpass 300, 700, 1500, 3000 Hz
  mỗi nhánh × RandomWalk (0,5–2 Hz) ─► Σ × 0,12·√(people − 12) ─► Σ
cafe:    + ly tách bằng PartialBank, thìa khuấy
library: giọng thì thầm (s qua highpass 900 Hz, chỉ dùng F2) + lật trang
crowd:   + Biquad lowpass toàn cục 2,5 kHz
Σ ─► FDNReverb (theo variant) ─► × outputGain ─► LifePeak.limit
```

### 10.4 Tham số

| Khóa | Phạm vi | Ánh xạ | Làm mượt |
|---|---|---|---|
| people | 1–30 | Giọng riêng `N_v = min(people, 12)`; library tối đa 6 giọng. Nền đông bật khi `people > 12`, mức `0.12·sqrt(people − 12)`. Tần suất ly tách `0.1 + 0.2·people/30` lần/giây | Giọng thừa nói hết câu rồi về hưu; giọng mới vào sau 0–2 giây, lên trong 1,5 giây; mức nền `Smoother` 1,5 giây |

### 10.5 Thuật toán

1. Lượt nói: giọng ghép theo cặp (0-1, 2-3, …). Trong một cặp, lượt nói dài 1,5–6 giây rồi chuyển cho người kia với xác suất 0,7 (không thì cùng người nói tiếp sau nghỉ 0,3–1 giây). Xác suất 0,15 hai người nói chồng lên nhau. Giọng lẻ (khi N_v lẻ) nói một mình với nghỉ dài hơn.
2. Âm tiết khi đang nói: dài 120–300 ms (3–6 âm tiết mỗi giây), bao hình 30% đầu lên theo `sin²`, 70% sau xuống theo `cos²`; biên độ 0,5–1; cứ 2–3 âm tiết có một âm tiết nhấn ×1,3; giữa hai âm tiết có khe 0–40 ms; cuối câu biên độ giảm dần 30%.
3. Formant: mỗi âm tiết chọn ngẫu nhiên đích `F1 ∈ [300, 800]` Hz và `F2 ∈ [900, 2500]` Hz với `F2 > F1 + 400`; đi tới đích qua `Smoother` 40 ms ở tốc độ điều khiển. Mỗi giọng nhân mọi đích với `k_v ∈ [0.85, 1.15]`. Đích không theo bảng nguyên âm của ngôn ngữ nào.
4. Tỉ lệ trộn cố định 0,45 nhiễu phổ tiếng nói và 0,55 formant; không có nguồn có cao độ. Hai điều này bảo đảm không nghe ra chữ.
5. Khoảng cách: cafe `dist ∈ [0, 1]`, `gain = 0.3 + 0.7·(1 − dist)`, lowpass `6000 − 3000·dist` Hz. crowd `dist ∈ [0.5, 1]`. library: giọng thì thầm, `gain ∈ [0.4, 0.8]`, lowpass 7 kHz.
6. Ly tách (cafe): mỗi sự kiện gọi `PartialBank.addPartial` 4 lần với tần số `1.8, 3.9, 5.6, 7.4` kHz × `r` (`r ∈ [0.9, 1.1]`), biên độ `0.5, 0.3, 0.2, 0.1` × vận tốc 0,2–0,5, decay `0.4, 0.25, 0.18, 0.12` giây, pan ±0,7, `beatHz` 0. Xác suất 0,2 là thìa khuấy: 3–6 tiếng ly nhỏ cách 120–180 ms, vận tốc 0,1–0,2.
7. Lật trang (library): mỗi 20–60 giây, nhiễu trắng qua `SVF` bandpass quét 2 → 5 kHz trong 300–600 ms, bao hình `sin²`, mức 0,3.
8. Vang: cafe `(0.5, 0.8 s, 0.5, 0.2)`; library `(0.7, 1.5 s, 0.6, 0.25)`; crowd `(0.85, 1.8 s, 0.5, 0.3)`.
9. Tiết kiệm CPU: giọng đang nghe (bao hình bằng 0) bỏ qua bộ lọc formant và đặt lại trạng thái lọc khi bắt đầu nói lại.

`outputGain` khởi điểm: cafe 1,4; library 2,0; crowd 1,1.

### 10.6 Bộ nhớ cấp phát sẵn

Bể 12 giọng (`noise: PinkNoise`, 2 `Biquad`, 2 `OnePole`, 2 `SVF`, 2 `Smoother`, trạng thái âm tiết và lượt, `panL`, `panR`); nền đông (2 `PinkNoise`, 6 `Biquad`, 4 `RandomWalk`); `PartialBank(capacity: 32)`; giọng lật trang (`WhiteNoise`, `SVF`); `FDNReverb`; `LifeTable` âm tiết 256 điểm; `targets` 1 ô.

### 10.7 Ngân sách CPU

Mỗi giọng đang nói khoảng 60 phép tính mỗi mẫu; 12 giọng cộng nền và vang khoảng 40 triệu phép tính mỗi giây ở trường hợp xấu nhất. Nhờ giới hạn 12 giọng riêng, people 30 không tốn hơn people 12 bao nhiêu. Mục tiêu 60 giây dưới 0,15 giây phải đạt với people 30.

### 10.8 Test riêng

| Test | Cách đo | Ngưỡng |
|---|---|---|
| Độ to | cafe, crowd: RMS toàn phần; library: RMS có cổng | −20 ± 1,5 dBFS |
| Phổ | `bandEnergyFraction` | cafe, crowd ≥ 70% trong 150–3500 Hz; library ≥ 60% trong 900–6000 Hz |
| Nhịp âm tiết | cafe với people 2: phổ của bao hình 10 ms | đỉnh trong 2,5–7 Hz |
| Đám đông dày | crowd: phổ của bao hình | đỉnh thấp hơn ≤ 6 dB so với nền phổ bao hình |
| Ly tách | `debugClinkCount` mỗi phút, cafe | 6–25 |
| Không có cao độ | `narrowPeakRun` trong 80–400 Hz | < 0,5 giây |
| Hiệu năng | crowd people 30, Release | 60 giây render < 0,15 giây |
| Đổi tham số | people 12 → 30 tại giây 10 | `extraJump ≤ 0,05` |
| Chung | đỉnh, xác định, không lặp, 44,1 kHz | theo bảng chung |
| Nghe | 2 phút cafe và crowd | không nghe ra từ nào (agent ghi xác nhận vào file tiến độ) |

### 10.9 Lỗi hay gặp

- Formant lấn át và Q cao: nghe như robot nói nguyên âm "a, e, i". Giữ tỉ lệ nhiễu ≥ 45% và Q như bảng.
- Bao hình âm tiết đều: nhịp máy. Độ dài và biên độ mỗi âm tiết phải ngẫu nhiên.
- Mọi giọng cùng nhịp: đếm ngược đầu và pha lượt nói ngẫu nhiên.
- Vang quá nhiều: đục, không còn ra quán.
- Ly tách quá to, quá sáng: khó chịu. Vận tốc tối đa 0,5.

---

## 11. CityEngine · `city`

### 11.1 Âm dùng engine này

| id | Tên | variant | params |
|---|---|---|---|
| city_distant | Phố xa | distant | traffic 0,4 |
| highway | Đường cao tốc xa | highway | traffic 0,8 |

### 11.2 Mô tả nghe

- distant: nghe phố qua cửa sổ tầng cao: nền ù trầm của thành phố, thỉnh thoảng xe máy, ô tô chạy ngang từ bên này sang bên kia.
- highway: dòng xe ở xa liên tục, vù vù dày và đều như sóng.
- Tuyệt đối không có: còi xe, còi báo động, tiếng phanh rít, tiếng người.

### 11.3 Sơ đồ tín hiệu

```
Nền: BrownNoise L, R (ρ 0,6) ─► Biquad lowpass (400 Hz distant / 800 Hz highway)
     + PinkNoise ─► Biquad bandpass 630 Hz (Q 0,45, khoảng 200–2000 Hz) × 0,25
     ─► × RandomWalk mức ±2 dB (chu kỳ 10–30 s)
Xe đi qua (tối đa 16):
     PinkNoise ─► SVF bandpass (Q 0,8), tâm quét f_hi → f_lo
     + BrownNoise ─► OnePole lowpass 200 Hz (lốp)
     ─► × bao hình xe ─► × AM máy (chỉ xe máy) ─► OnePole lowpass khoảng cách ─► Panner quét
Σ ─► × outputGain ─► LifePeak.limit
```

### 11.4 Tham số

| Khóa | Phạm vi | Ánh xạ | Làm mượt |
|---|---|---|---|
| traffic | 0–1 | Tần suất xe `λ = 0.05 + 0.5·t` xe/giây (distant), `λ = 0.3 + 1.5·t` (highway). Mức nền `× (0.7 + 0.6·t)` | λ áp dụng cho lần đếm ngược kế; mức nền `Smoother` 2 giây |

### 11.5 Thuật toán

1. Đếm ngược tới xe kế: `rng.exponential(mean: 1/λ)` giây.
2. Loại xe: distant gồm xe máy 50%, ô tô 35%, xe tải 15%; highway gồm ô tô 70%, xe tải 30%, không có xe máy.

| Loại | Tâm bandpass `f_hi → f_lo` | Thời lượng | Lốp | Thêm |
|---|---|---|---|---|
| Xe máy | 1500 → 900 Hz | 2–4 s | ×0,6 | AM `1 − 0.25 + 0.25·sin(2π·f_am·t)`, `f_am ∈ [35, 50]` Hz |
| Ô tô | 1200 → 600 Hz | 3–6 s | ×1,0 | — |
| Xe tải | 700 → 350 Hz | 5–8 s | ×1,6 | — |

3. Mỗi xe: đỉnh ở vị trí `p ∈ [0.4, 0.6]` của thời lượng; bao hình `(t/p)²` trước đỉnh, `((1 − t)/(1 − p))^1.6` sau đỉnh (lũy thừa tính bằng bảng hoặc nhân dồn, không gọi `pow` mỗi mẫu); hướng `dir = ±1`; `pan(t) = dir·(−0.9 + 1.8·t)`, cập nhật hệ số `Panner` mỗi 32 mẫu.
4. Tâm bandpass `f(t) = f_hi·(f_lo/f_hi)^t`: tính hệ số nhân mỗi khối điều khiển một lần khi bắt đầu xe, rồi nhân dồn.
5. Khoảng cách: distant gain 0,15–0,5, lowpass 2,5 kHz; highway gain 0,2–0,6, lowpass 3,5 kHz.
6. Bể đầy 16 giọng thì bỏ qua xe mới (highway lúc đông vẫn liền mạch nhờ nhiều xe chồng nhau).
7. Không tạo bất kỳ âm có cao độ kéo dài nào.

`outputGain` khởi điểm: distant 1,3; highway 0,9.

### 11.6 Bộ nhớ cấp phát sẵn

Nền: 3 nguồn nhiễu, 4 `Biquad`, 1 `RandomWalk`. Bể 16 xe (`PinkNoise`, `BrownNoise`, `SVF`, 2 `OnePole`, `SineOsc` cho AM, trạng thái bao hình, hệ số tần số, `pan`). `targets` 1 ô, `Smoother`. Nhật ký `debugVehicleLog` vòng 128 ô `(startSample, durationSamples, dir)`.

### 11.7 Ngân sách CPU

Highway lúc đông khoảng 10 xe cùng lúc, mỗi xe khoảng 35 phép tính mỗi mẫu, tổng khoảng 17 triệu phép tính mỗi giây. 60 giây render dưới 0,08 giây.

### 11.8 Test riêng

| Test | Cách đo | Ngưỡng |
|---|---|---|
| Độ to | RMS toàn phần, 2 âm | −20 ± 1,5 dBFS |
| Phổ | `bandEnergyFraction` dưới 2 kHz | ≥ 75% |
| Mật độ xe | `debugVehicleCount` mỗi phút | `λ·60 ± 30%` |
| Xe chạy ngang | traffic 0 (λ 0,05/s), 120 giây; mỗi xe đứng riêng trong `debugVehicleLog` | cân bằng năng lượng `(L − R)/(L + R)` ở 1/3 đầu và 1/3 cuối trái dấu |
| Không còi | `narrowPeakRun` trong 300–3000 Hz | < 0,5 giây |
| Đổi tham số | traffic 0,4 → 1 tại giây 10 | `extraJump ≤ 0,05` |
| Chung | đỉnh, xác định, không lặp, 44,1 kHz | theo bảng chung |

### 11.9 Lỗi hay gặp

- Quét tần số quá rộng: nghe như tia laze. Giữ tỉ lệ `f_hi/f_lo` khoảng 2.
- Pan nhảy cóc: cập nhật pan mỗi 32 mẫu, không theo từng xe một lần.
- AM xe máy quá sâu: nghe như máy cưa. Giữ 0,25.
- Nền quá sáng: nghe như mưa. Giữ lowpass nền 400 Hz và 800 Hz.
- Mọi xe cùng thời lượng: máy móc. Thời lượng ngẫu nhiên theo bảng.

---

## 12. ShushEngine · `shush`

### 12.1 Âm dùng engine này

| id | Tên | variant | params |
|---|---|---|---|
| shush | Suỵt ru bé | baby | rate 0,7 |

### 12.2 Mô tả nghe

Người lớn ghé sát tai bé "suỵt… suỵt…" đều, mềm ở đầu và cuối mỗi tiếng, xen khoảng nghỉ ngắn để lấy hơi; mỗi tiếng hơi khác nhau về độ dài và độ mạnh.

Không được có: tiếng xì đều như máy nén khí; tiếng "s" bật sắc ở đầu; nhịp đều tăm tắp như máy.

### 12.3 Sơ đồ tín hiệu

```
PinkNoise L, R (ρ 0,9) ─► Biquad highpass 2 kHz (Q 0,7) ─► Biquad highpass 2 kHz (Q 0,7)
   ─► Biquad lowpass 6 kHz (Q 0,7) ─► Biquad peak 3,2 kHz (+3 dB, Q 1)
   ─► × bao hình "shhh" ─► FDNReverb(0,2; 0,3 s; 0,6; 0,08) ─► × outputGain ─► LifePeak.limit
```

### 12.4 Tham số

| Khóa | Phạm vi | Ánh xạ | Làm mượt |
|---|---|---|---|
| rate | 0,3–1,5 | Chu kỳ `T = 1/rate` giây, ±6% mỗi chu kỳ. Tiếng suỵt chiếm 70% chu kỳ, nghỉ 30% (±10%) | Áp dụng từ chu kỳ kế |

### 12.5 Thuật toán

1. Mỗi chu kỳ: độ dài tiếng `D = 0.7·T`. Bao hình: lên 120 ms theo `sin²`, thân phồng nhẹ (+1 dB ở 40% rồi −1 dB), tắt 250 ms theo `cos²`. Khi `D < 400 ms` (rate cao), lên `0.3·D`, tắt `0.4·D`.
2. Biên độ mỗi chu kỳ ±8%. Tâm peak ±5% mỗi chu kỳ, đổi qua `Smoother` 60 ms.
3. Quãng nghỉ: im hoàn toàn, chỉ còn đuôi vang ngắn.
4. Hai tầng highpass nối tiếp để cắt sạch phần trầm (một tầng 12 dB/quãng tám còn sót tiếng ù).

`outputGain` khởi điểm 2,0 (đo RMS toàn phần, đã tính cả 30% quãng nghỉ).

### 12.6 Bộ nhớ cấp phát sẵn

2 `PinkNoise`, mỗi kênh 4 `Biquad`, `LifeTable` `sin²` 256 điểm, `FDNReverb`, 2 `Smoother`, `targets` 1 ô.

### 12.7 Ngân sách CPU

Khoảng 45 phép tính mỗi mẫu kể cả vang. 60 giây render dưới 0,03 giây.

### 12.8 Test riêng

| Test | Cách đo | Ngưỡng |
|---|---|---|
| Độ to | RMS toàn phần | −20 ± 1,5 dBFS |
| Phổ | `bandEnergyFraction` 1,8–7 kHz | ≥ 85% |
| Nhịp | tự tương quan bao hình 50 ms, rate 0,7 và 1,2 | đỉnh tại `T ± 10%` |
| Có quãng nghỉ | tỉ lệ khối 50 ms thấp hơn trung bình 15 dB | 20–40% |
| Đổi tham số | rate 0,7 → 1,2 tại giây 10 | `extraJump ≤ 0,05` |
| Chung | đỉnh, xác định, không lặp, 44,1 kHz | theo bảng chung |

### 12.9 Lỗi hay gặp

- Mép bao hình cứng: tiếng "phụt". Luôn dùng `sin²`, `cos²`.
- Một tầng highpass: còn ù trầm.
- Peak quá hẹp: thành tiếng huýt.
- Nghỉ quá ngắn: nghe như xì liên tục.

---

## Thứ tự làm và mốc báo cáo

1. `LifeShared.swift` và `LifeTestSupport.swift` trước, vì mọi engine và test dùng chung.
2. Theo cột "Thứ tự làm": Motor, Shush, Purr, Heartbeat, Ticks, Train, City, Insects, Frogs, Typing, Birds, Babble.
3. Xong mỗi engine: test chức năng xanh, test hiệu năng Release xanh, xuất file nghe thử, nghe và ghi nhận xét vào `docs/progress/noize-sound-life.md` (engine, `outputGain` cuối, số đo độ to và đỉnh, điều chưa ưng).
4. Hết 12 engine: chạy toàn bộ `LifeEnginesTests` ở cả Debug và Release, báo lead danh sách 29 âm kèm số đo để chạy hiệu chỉnh `gainDb`.

## Đề xuất sửa hợp đồng — đã chốt

| # | Đề xuất | Quyết định |
|---|---|---|
| 1 | Độ to âm thưa | Nhận: RMS có cổng cho âm có khoảng lặng, đỉnh −3 dBFS cho đồng hồ và gõ phím (GeneratorContracts.swift và 04-DSP đã ghi) |
| 2 | `RenderHarness` có `sampleRate`, `onBlock` | Nhận |
| 3 | Hàm đo chung trong Analysis | Nhận (API bắt buộc); `averagePowerSpectrum` đổi tên thành `SpectrumAnalyzer.averageMagnitudesDb` |
| 4 | `Rng.derive` | Nhận: `Rng.derive(_ seed:, _ index:) -> UInt64` |
| 5 | Pha khởi đầu của SineOsc | Nhận: `SineOsc(sampleRate:phase:)` |
| 6 | `ExpDecay.release` | Nhận: `release(timeMs:)` |
| 7 | `PoissonClock.nextIntervalSamples` | Nhận |
| 8 | Chú thích stub trỏ sai tài liệu | Đã sửa: stub trỏ tới 04a, 04b, 04c theo nhóm |
| 9 | SoftClip trong ±1 | Nhận; thêm `SoftClip.ceiling` |
