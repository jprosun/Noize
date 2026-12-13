# Noize · Âm thiên nhiên (04a)

Đặc tả 9 engine của **noize-sound-nature**. Mỗi engine một file trong `Packages/NoizeKit/Sources/NoizeDSP/Engines/`, giữ nguyên tên lớp và `init(config:)` của stub. Test viết trong `Packages/NoizeKit/Tests/NoizeDSPTests/NatureEnginesTests.swift`.

Đọc trước: `docs/06-KIEN-TRUC.md` (luật thời gian thực), `docs/04-DSP-NEN-TANG.md` (API bắt buộc, chỉ dùng đúng các kiểu ở đó), `Contracts/GeneratorContracts.swift`, `NoizeCore/Resources/catalog.json`.

| Engine | File | Số âm | Độ khó |
|---|---|---|---|
| NoiseEngine | NoiseEngine.swift | 9 | Thấp |
| RainEngine | RainEngine.swift | 6 | Cao |
| ThunderEngine | ThunderEngine.swift | 1 | Trung bình |
| WaterEngine | WaterEngine.swift | 3 | Trung bình |
| WavesEngine | WavesEngine.swift | 3 | Cao |
| DripsEngine | DripsEngine.swift | 2 | Trung bình |
| UnderwaterEngine | UnderwaterEngine.swift | 2 | Trung bình |
| WindEngine | WindEngine.swift | 4 | Trung bình |
| FireEngine | FireEngine.swift | 2 | Trung bình |

Thứ tự làm đề xuất: Noise, Wind, Rain, Fire, Water, Waves, Drips, Underwater, Thunder. Noise xong trước vì các engine khác dùng lại cách đo và hằng số chuẩn hóa.

## Quy ước chung

### Khung lớp

- `init(config:)`: đọc `config.variant` và chuyển thành `enum` nội bộ (variant lạ thì dùng variant đầu tiên trong catalog); đọc tham số bằng `config.value(key, mặc định)`; cấp phát mọi bể giọng, bộ lọc, đường trễ ở đây.
- Ô tham số: `targets: UnsafeMutablePointer<Float>` cấp phát trong init, mỗi khóa một ô. `setParameter` kẹp giá trị vào phạm vi catalog rồi ghi vào ô; khóa lạ thì bỏ qua. Không làm gì khác.
- Làm mượt: mỗi ô một `Smoother` với thời gian ghi trong bảng tham số của từng engine. Luồng render chỉ đọc ô đích qua `Smoother.next`.
- Tốc độ điều khiển: tính lại hệ số lọc, tốc độ sự kiện, độ lợi mỗi 32 mẫu theo bộ đếm nội bộ `controlPhase` chạy liên tục qua các lần render. Không cập nhật theo đầu khối, để kết quả không phụ thuộc cỡ khối.
- Ngẫu nhiên: `var seeder = Rng(seed: config.seed)`; mỗi nguồn ngẫu nhiên (nguồn ồn, RandomWalk, PoissonClock, rng riêng của bể giọng) nhận `seeder.next()` theo thứ tự cố định ghi trong code. Cấm `Float.random` và `SystemRandomNumberGenerator`.
- Không phụ thuộc tần số lấy mẫu: thời gian tính bằng giây nhân sampleRate; hệ số lọc tính từ sampleRate. Phải đúng ở 44 100 Hz và 48 000 Hz.
- `reset()`: đưa về đúng trạng thái ngay sau init: gieo lại mọi Rng bằng seed gốc, xóa bể giọng và trạng thái lọc, đặt `controlPhase = 0`, Smoother nhận ngay giá trị đang có trong ô đích.
- Bể giọng: `UnsafeMutablePointer<Voice>` cấp phát trong init, giải phóng trong `deinit`; `Voice` là struct thuần số. Hết chỗ thì cướp giọng có biên độ hiện tại nhỏ nhất. Giọng đã tắt (bao hình dưới 1e-5) thì bỏ qua khi render.
- Gỡ lỗi cho test: engine có sự kiện giữ `internal var debugEventCount: Int` (tăng ở mỗi sự kiện chính, ghi rõ trong từng engine là đếm gì) và `internal func debugSmoothed(_ key: String) -> Float` trả giá trị đã làm mượt hiện tại.
- Chuẩn hóa: cuối chuỗi nhân `kGain` của variant (hằng số trong code, đo bằng test), rồi qua trần mềm:

```swift
/// Trần mềm −1 dBFS: dưới 0,7 (−3,1 dBFS) đi thẳng, trên đó nén mượt, không bao giờ vượt 0,89.
/// Giả định SoftClip.process dạng tanh: gần tuyến tính quanh 0, tiệm cận ±1.
@inline(__always) fileprivate func softCeiling(_ x: Float) -> Float {
    let a = abs(x)
    if a <= 0.7 { return x }
    let y = 0.7 + 0.19 * SoftClip.process((a - 0.7) / 0.19)
    return x < 0 ? -y : y
}
```

Khung mẫu của một engine:

```swift
public final class WindEngine: SoundGenerator {
    private let targets: UnsafeMutablePointer<Float>       // [0] strength, [1] gustiness
    private var strength: Smoother
    private var gustiness: Smoother
    private var controlPhase = 0
    internal var debugEventCount = 0

    public func setParameter(_ key: String, value: Float) {
        switch key {
        case "strength": targets[0] = min(max(value, 0), 1)
        case "gustiness": targets[1] = min(max(value, 0), 1)
        default: break
        }
    }

    public func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        for i in 0..<frameCount {
            if controlPhase == 0 { updateControl() }       // mỗi 32 mẫu
            controlPhase = (controlPhase + 1) & 31
            // ... tạo mẫu l, r ...
            left[i] = softCeiling(l * kGain)
            right[i] = softCeiling(r * kGain)
        }
    }
}
```

### Đo mức

- RMS = trung bình công suất hai kênh, đo bằng `SignalStats.rmsDb` trên 60 giây, bỏ 2 giây đầu.
- Âm liên tục: ở params của từng âm trong catalog, RMS = −20 ± 1,5 dBFS.
- Âm thưa (Thunder, Drips): "RMS hoạt động" = chia tín hiệu thành cửa sổ 400 ms, giữ các cửa sổ có RMS trên −50 dBFS, lấy trung bình công suất của chúng: −20 ± 2 dBFS.
- Đỉnh mọi engine ≤ −1 dBFS (0,89). Đã có trần mềm nên test này phải luôn đạt.
- Khi người dùng kéo tham số, mức được đổi theo ý nghĩa vật lý (mưa nặng hạt thì to hơn), nhưng nằm trong −28 đến −14 dBFS.

### Test chung cho mọi engine

1. Đọc params của âm từ catalog thật: đi từ `URL(fileURLWithPath: #filePath)` lên thư mục `Packages/NoizeKit/`, mở `Sources/NoizeCore/Resources/catalog.json`, giải mã bằng struct cục bộ (NoizeDSPTests không import NoizeCore). Gộp mặc định engine với params của âm giống `Catalog.resolvedParams`.
2. Render bằng `RenderHarness.render(_:seconds:blockSize:)`, sampleRate 48 000, seed 42.
3. Xác định: hai lần render cùng seed giống hệt từng mẫu; blockSize 512 và 333 giống hệt; seed 43 khác seed 42 (tương quan chuẩn hóa dưới 0,2).
4. Reset: render 3 giây, gọi `reset()`, render 3 giây; lần sau giống hệt lần đầu.
5. Không lặp: lấy đoạn 2 giây ở giây thứ 1, tính tương quan chéo chuẩn hóa với toàn bộ 120 giây (bỏ ±0,1 giây quanh chính nó); giá trị lớn nhất dưới 0,2. Analysis chưa có hàm này nên test tự viết bằng vDSP (xem đề xuất cuối file).
6. Không bụp khi đổi tham số: với mỗi khóa có nhãn, render 2 giây, gọi `setParameter` nhảy từ min lên max, render thêm 1 giây.
   - (a) Đỉnh trong 50 ms sau khi đổi không vượt đỉnh lớn nhất của 2 giây trước quá 3 dB.
   - (b) Bước nhảy mẫu lớn nhất `abs(x[n] − x[n−1])` trong 100 ms sau khi đổi không vượt bước nhảy lớn nhất của 1 giây trước quá 0,05.
   - (c) `debugSmoothed(key)` sau 10 ms chưa đi quá 25% quãng đường. Bỏ (c) với tham số "áp dụng từ sự kiện kế".
7. Không NaN, không Inf; DC dưới 0,005 (`SignalStats.dcOffset`).
8. Hiệu năng, chỉ chạy ở Release (`swift test -c release`): render 60 giây stereo nhanh hơn ngưỡng của engine, mặc định 0,15 giây trên Mac Apple Silicon.
9. Nghe thử: khi biến môi trường `NOIZE_AUDITION=1`, test xuất 30 giây mỗi âm thành `build/auditions/<id>.wav` bằng `WavWriter`. Người duyệt nghe và đối chiếu mục "Mô tả nghe".
10. Hiệu chỉnh: test `testPrintCalibration` in RMS đo được của từng âm. Chỉnh `kGain` tới khi lệch ±0,5 dB rồi mới khóa test RMS.

---

## 1. NoiseEngine

### 1. Âm dùng engine này

| id | Tên | variant | params |
|---|---|---|---|
| white | Trắng | white | stereoWidth 0,8 (mặc định engine) |
| pink | Hồng | pink | như trên |
| brown | Nâu | brown | như trên |
| grey | Xám | grey | như trên |
| blue | Xanh dương | blue | như trên |
| violet | Tím | violet | như trên |
| green | Xanh lá | green | như trên |
| deep | Trầm sâu | deep | như trên |
| soft | Êm dịu | soft | như trên |

### 2. Mô tả nghe

- white: xì đều như TV mất sóng, sáng. pink: như mưa rào đều hoặc thác ở xa, cân bằng. brown: ù trầm như gió ngoài cửa đóng. grey: nghe "phẳng" nhất với tai, không trầm quá, không xì. blue: xì sáng như vòi xịt. violet: mỏng, gần như chỉ còn xì cao. green: dày ở giữa, như gió qua cánh đồng. deep: chỉ còn ù; trên loa điện thoại nghe rất nhỏ. soft: như hồng nhưng tròn, không chói.
- Không được có: âm lượng trồi sụt chậm (nhất là nâu và trầm sâu, do DC hoặc ù dưới 20 Hz); cảm giác lặp; lách tách; lệch hẳn sang một tai; tiếng kim loại rè ở xanh dương, tím.

### 3. Sơ đồ tín hiệu

```
nguồn A ─► chuỗi màu A ─┐                         ┌─► × kGain ─► trần mềm ─► L
                         ├─► trộn giữa/bên theo w ─┤
nguồn B ─► chuỗi màu B ─┘                         └─► × kGain ─► trần mềm ─► R
```

### 4. Tham số

| Khóa | Phạm vi | Ánh xạ | Làm mượt |
|---|---|---|---|
| stereoWidth | 0…1, mặc định 0,8, không có nhãn | w = giá trị; L = (a + w·b) / √(1 + w²); R = (a − w·b) / √(1 + w²) | 200 ms |

Engine không có tham số người dùng. Cắt trầm, cắt chói, âm lượng của lớp do LayerChain lo.

### 5. Thuật toán

Hai chuỗi màu A và B giống nhau, nguồn khác seed:

| variant | Chuỗi |
|---|---|
| white | WhiteNoise |
| pink | PinkNoise |
| brown | BrownNoise → Biquad highpass 20 Hz, Q 0,707 |
| grey | PinkNoise → lowShelf 250 Hz +9 dB → peak 100 Hz Q 0,7 +4 dB → peak 3 kHz Q 1,0 −2 dB → highShelf 10 kHz +5 dB → highpass 25 Hz Q 0,707 |
| blue | PinkNoise → vi phân y[n] = x[n] − x[n−1] |
| violet | WhiteNoise → vi phân |
| green | PinkNoise → highpass 210 Hz Q 0,707 → lowpass 1 190 Hz Q 0,707; cộng thêm 8% PinkNoise gốc |
| deep | BrownNoise → highpass 25 Hz Q 0,707 → lowpass 180 Hz Q 0,5412 → lowpass 180 Hz Q 1,3066 (Butterworth bậc 4) |
| soft | PinkNoise → lowpass 3 000 Hz Q 0,707 |

- grey là đường cong đảo A-weighting có giới hạn +12 dB. A-weighting gốc đòi +26 dB ở 63 Hz, nghe quá ù. Mức đích so với hồng nằm ở bảng test.
- Mỗi 32 mẫu: cập nhật w qua Smoother, tính `norm = 1 / sqrt(1 + w*w)`.
- Mỗi mẫu: `a = chainA.next()`, `b = chainB.next()`, `L = (a + w*b) * norm * kGain`, `R = (a − w*b) * norm * kGain`, rồi trần mềm.
- Hệ số Biquad tính một lần trong init vì không có tham số đổi hệ số.
- `kGain` khởi đầu (ước lượng, phải đo lại): white 1,0; pink 1,0; brown 1,1; grey 0,32; blue 1,6; violet 0,71; green 2,0; deep 1,5; soft 1,15.

### 6. Bộ nhớ cấp phát sẵn

Hai nguồn ồn, hai chuỗi tối đa 5 Biquad, hai mẫu trễ cho vi phân, một Smoother. Không có bể giọng.

### 7. Ngân sách CPU

Khoảng 0,01 đến 0,02 giây cho 60 giây stereo. grey nặng nhất với 10 Biquad mỗi mẫu.

### 8. Test riêng

| Test | Ngưỡng |
|---|---|
| RMS từng variant (60 s) | −20 ± 1,5 dBFS |
| Độ dốc phổ kênh L, `SpectrumAnalyzer.slopeDbPerOctave` | white 0 ± 0,5 (100 Hz–8 kHz); pink −3 ± 0,5 (100 Hz–8 kHz); brown −6 ± 0,7 (100 Hz–8 kHz); blue +3 ± 0,7 (200 Hz–8 kHz); violet +6 ± 0,8 (200 Hz–8 kHz) |
| grey: chênh mức dải quãng tám so với PinkNoise đã chuẩn hóa cùng RMS | 63 Hz +11,5 ± 2,5; 125 Hz +11 ± 2,5; 250 Hz +6 ± 2; 500 Hz +2 ± 1,5; 1 kHz 0 (tham chiếu); 2 kHz −1,2 ± 1; 4 kHz −1 ± 1; 8 kHz +1,5 ± 1,5; 16 kHz +4 ± 2 dB |
| green | trọng tâm phổ (công suất, 50 Hz–16 kHz) 450–900 Hz; mức 125 Hz thấp hơn 500 Hz ít nhất 8 dB; mức 4 kHz thấp hơn 500 Hz ít nhất 12 dB |
| deep | năng lượng trên 400 Hz thấp hơn năng lượng 40–180 Hz ít nhất 25 dB |
| soft | mức 8 kHz thấp hơn PinkNoise ít nhất 12 dB; độ dốc 100 Hz–2 kHz −3 ± 0,7 |
| Tương quan L–R | w = 0,8 → 0,22 ± 0,05; w = 0 → ít nhất 0,99; w = 1 → trị tuyệt đối dưới 0,03 |
| Không lặp, xác định, reset, không bụp | theo Test chung (đổi stereoWidth 0,8 → 0) |
| Hiệu năng | dưới 0,05 s |

### 9. Lỗi hay gặp

- Nâu và trầm sâu trôi DC làm âm lượng trồi sụt: luôn có highpass 20–25 Hz.
- Vi phân làm mức tăng mạnh ở cao tần: đo `kGain` kỹ; blue và violet đã có `defaultVolume` thấp trong catalog.
- Dùng chung một nguồn cho A và B khiến stereoWidth vô tác dụng: hai nguồn phải khác seed.
- Tính hệ số lọc mỗi mẫu làm tốn CPU vô ích: noise tính một lần.

---

## 2. RainEngine

### 1. Âm dùng engine này

| id | Tên | variant | params |
|---|---|---|---|
| rain_light | Mưa nhẹ | light | intensity 0,3; distance 0,3; resonanceHz 0 |
| rain_heavy | Mưa to | heavy | intensity 0,85; distance 0,25; resonanceHz 0 |
| rain_tin_roof | Mưa mái tôn | tin_roof | intensity 0,55; distance 0,15; resonanceHz 2 800 |
| rain_window | Mưa ngoài cửa kính | window | intensity 0,5; distance 0,7; resonanceHz 0 |
| rain_leaves | Mưa trên lá | leaves | intensity 0,5; distance 0,25; resonanceHz 0 |
| rain_tent | Mưa trên lều | tent | intensity 0,5; distance 0,05; resonanceHz 450 |

### 2. Mô tả nghe

- Chung: tiếng rào đều phía sau (nền) và vô số giọt riêng lẻ phía trước, giọt rơi ngẫu nhiên khắp hai bên. Mưa "thở": có lúc nặng hạt, có lúc thưa trong vài chục giây.
- light: lâm râm, hạt nhỏ, sáng, thưa. heavy: dày, nặng, có tiếng ầm trầm của nước đổ xuống đất.
- tin_roof: lộp độp kim loại, mỗi giọt "boong" ngân ngắn; thỉnh thoảng giọt lớn "bộp" trầm vào tấm tôn. Như ở nhà mái tôn mùa mưa.
- window: mưa ngoài trời nghe đục; trên kính có vài giọt "tách" rõ và dòng nước chảy róc rách dọc kính.
- leaves: lộp độp giòn, cao, dày đặc; thỉnh thoảng giọt lớn từ lá rơi xuống "bộp".
- tent: giọt trầm, gần, "bụp bụp" trên vải căng; nền mưa bên ngoài đục.
- Không được có: giọt đều như máy; các giọt giống hệt nhau (phải khác cỡ, cao độ, vị trí); rít chói trên 10 kHz ở light; giọt quá to nổi hẳn lên như tiếng gõ; khoảng lặng hoàn toàn.

### 3. Sơ đồ tín hiệu

```
RandomWalk "thở" (8–25 s) ──► điều biến tốc độ giọt và mức nền
PinkNoise L, R ─► HP 300 Hz ─► × mức nền ──────────────────────────────────┐
PoissonClock (λ) ─► bể giọt: [WhiteNoise × ExpDecay ─► Biquad BP theo cỡ] ─► pan ─┤
                    └─► 12% có bọt: SineOsc 1,5–4 kHz × ExpDecay ───────────────────┤
heavy:    BrownNoise ─► LP 200 Hz (ầm đất) + thump giọt lớn ─────────────────────────┤
tin_roof: xung giọt ─► 6 mode cộng hưởng (L, R lệch 1,5%) + "bộp" 180 Hz ────────────┤─► LP khoảng cách ─► × kGain ─► trần mềm
tent:     xung giọt ─► cộng hưởng vải quanh resonanceHz ─────────────────────────────┤
leaves:   giọt cao 3–8 kHz + giọt từ lá 600–1 200 Hz ───────────────────────────────┤
window:   dòng chảy trên kính ──────────────────────────────────────────────────────┘
window:   giọt chạm kính (BP 4–6 kHz) ─► cộng vào SAU LP khoảng cách, trước × kGain
```

### 4. Tham số

| Khóa | Phạm vi | Ánh xạ | Làm mượt |
|---|---|---|---|
| intensity | 0…1 | i_eff = clamp(intensity × (0,85 + 0,3 × breath), 0, 1); tốc độ giọt λ = 150 × 10^(1,2 × i_eff) giọt/giây (0,3 → 344; 0,5 → 597; 0,85 → 1 571; 1 → 2 377); cỡ giọt trung bình m = 0,18 + 0,32 × intensity; mức nền = 0,25 + 0,75 × intensity | 1,5 s |
| distance | 0…1 | LP khoảng cách fc = 16 000 × 0,18^distance Hz, Q 0,707 (0 → 16 kHz; 0,3 → 9,6 kHz; 0,7 → 4,8 kHz; 1 → 2,9 kHz); thời gian lên của giọt = 0,2 + 3 × distance ms; độ lợi giọt × (1 − 0,5 × distance) | 300 ms |
| resonanceHz | 0…6 000, không nhãn | 0 = không cộng hưởng; tin_roof: tâm bộ 6 mode; tent: tâm cộng hưởng vải | 500 ms |

`breath` là đầu ra 0…1 của RandomWalk "thở".

### 5. Thuật toán

1. **Nền**: PinkNoise riêng cho L và R → Biquad highpass 300 Hz Q 0,707 → nhân mức nền. Hệ số mức nền theo variant: light 0,8; heavy 1,2; tin_roof 0,5; window 1,0; leaves 0,9; tent 0,7.
2. **"Thở"**: RandomWalk(minPeriodS 8, maxPeriodS 25) cho `breath`; leaves dùng ±25% thay cho ±15% (i_eff = intensity × (0,75 + 0,5 × breath)).
3. **Giọt**: mỗi mẫu gọi `PoissonClock.tick()`, tốc độ λ cập nhật mỗi 32 mẫu. Khi có sự kiện:
   - cỡ s = min(1; rng.exponential(mean: m));
   - biên độ a = 0,6 × s^1,5 × rng.range(0,7; 1,0) × (1 − 0,5 × distance);
   - thời gian tắt d = 1,5 + 6,5 × s ms;
   - tâm bandpass fc = 9 000 × (1 − 0,75 × s) × rng.range(0,85; 1,15) Hz; Q = rng.range(1,2; 3);
   - pan = rng.range(−0,9; 0,9);
   - giọng = WhiteNoise × ExpDecay(attackMs theo distance, decayS = d/1000, peak a) → Biquad bandpass(fc, Q); đầu ra nhân `Panner.gains(pan:)`.
   - `debugEventCount += 1` cho mỗi giọt.
4. **Bọt**: 12% số giọt (light 10%, heavy 15%) thêm một bọt: SineOsc với f(t) = f0 × (1 + 0,6 × t/τ), f0 = rng.range(1 500; 4 000) Hz, τ = rng.range(15; 40) ms, ExpDecay(attack 0,5 ms, decay τ), biên độ 0,3 × a. Cập nhật tần số SineOsc mỗi 8 mẫu.
5. **Variant**:
   - light: m giảm 20%; fc giọt tăng 10%.
   - heavy: thêm ầm đất = BrownNoise → Biquad lowpass 200 Hz Q 0,707, mức 0,35 × mức nền. Giọt có s > 0,6 thêm thump: SineOsc rng.range(120; 220) Hz × ExpDecay(attack 1 ms, decay 25 ms), biên độ 0,4 × a.
   - tin_roof: mỗi giọt đưa thêm một xung (ExpDecay attack 0,05 ms, decay 0,5 ms, biên độ 0,05 × a) vào bộ cộng hưởng 6 Biquad bandpass song song: tâm = resonanceHz × [0,62; 0,81; 1,00; 1,23; 1,51; 1,87]; Q = [28; 35; 45; 40; 55; 60]; độ lợi mode = [0,7; 0,9; 1,0; 0,8; 0,6; 0,45]. Kênh R dùng bộ thứ hai có tâm cao hơn 1,5% (giọt rơi chỗ khác trên mái). Giọt có s > 0,5 thêm "bộp" tấm tôn: xung kích Biquad bandpass 180 Hz Q 4, mức 0,5 × a. Âm trực tiếp của giọt giảm 6 dB.
   - window: (a) toàn bộ mưa ngoài trời qua LP khoảng cách và thêm Biquad lowpass cố định 6 kHz. (b) Giọt chạm kính: PoissonClock riêng 1,5 + 2 × intensity lần/giây; mỗi lần = WhiteNoise × ExpDecay(0,1 ms; 2 ms) → bandpass rng.range(4 000; 6 000) Hz Q 3, biên độ 0,25, pan rng.range(−0,6; 0,6); phần này cộng sau LP khoảng cách vì nó ở ngay trên kính. (c) Dòng chảy trên kính: cứ rng.range(3; 10) giây bắt đầu một dòng dài rng.range(1; 4) giây: PinkNoise → bandpass rng.range(1 000; 2 500) Hz Q 2 × RandomWalk nhanh (0,05–0,2 s) × bao hình (lên 0,3 s, xuống 0,8 s), mức 0,25 × mức nền, pan cố định ngẫu nhiên.
   - leaves: tâm giọt chọn đều trong 3 000–8 000 Hz (bỏ công thức theo cỡ), Q rng.range(2; 4), d = rng.range(2; 4) ms; LP khoảng cách nhân 1,2. Giọt từ lá: PoissonClock riêng 2 + 3 × intensity lần/giây; mỗi giọt = WhiteNoise × ExpDecay(0,5 ms; 20 ms) → bandpass rng.range(600; 1 200) Hz Q 2,5, biên độ 0,8 × (0,5 + 0,5 × rng.uniform()).
   - tent: mỗi giọt kích thêm cộng hưởng vải = Biquad bandpass tâm resonanceHz × rng.range(0,8; 1,4), Q rng.range(3; 5) (tắt 20–40 ms); nền bên ngoài qua thêm lowpass 3,5 kHz; distance 0,05 cho đầu giọt sắc (attack 0,35 ms).
6. **Trộn**: nền + giọt + thành phần variant → LP khoảng cách (Biquad lowpass, riêng L và R) → cộng phần (b) của window → × kGain → trần mềm.
7. `kGain` khởi đầu: light 1,0; heavy 0,8; tin_roof 0,9; window 1,3; leaves 1,0; tent 1,1.

### 6. Bộ nhớ cấp phát sẵn

- Bể giọt 48 giọng (mỗi giọng: WhiteNoise, ExpDecay, Biquad, hệ số pan, SineOsc và ExpDecay cho bọt). Ở 2 377 giọt/giây × 8 ms có khoảng 19 giọng cùng lúc, dư khoảng 2,5 lần.
- heavy: 8 giọng thump. tin_roof: 12 Biquad cộng hưởng, 4 giọng "bộp". window: 4 giọng chạm kính, 2 dòng chảy. leaves: 8 giọng giọt từ lá. tent: 16 bộ cộng hưởng vải (gắn với giọng giọt).

### 7. Ngân sách CPU

heavy và tin_roof nặng nhất, khoảng 0,06 đến 0,1 giây cho 60 giây. Hệ số bandpass của giọt tính một lần khi kích; giọng đã tắt bỏ qua.

### 8. Test riêng

| Test | Ngưỡng |
|---|---|
| RMS từng âm | −20 ± 1,5 dBFS |
| Mật độ giọt (debugEventCount, 60 s, distance 0) | intensity 0,3 → 344 ± 15% giọt/giây; 0,5 → 597 ± 15%; 0,85 → 1 571 ± 15% |
| Trọng tâm phổ (Hz) | light 2 500–6 500; heavy 1 500–4 500; tin_roof 1 800–3 800; window 900–2 500; leaves 3 000–7 000; tent 500–1 800. Đây là khoảng khởi đầu: sau khi duyệt bằng tai, siết về ±20% quanh giá trị đo được |
| tin_roof cộng hưởng | phổ trung bình có đỉnh trong ±3% quanh 2 800 Hz, cao hơn mức trung bình dải 2–4 kHz ít nhất 6 dB |
| Đường bao 200 ms | độ lệch chuẩn 0,5–4 dB; không cửa sổ nào dưới −45 dBFS |
| "Thở" | RMS theo cửa sổ 5 s dao động trong khoảng 1–6 dB qua 120 s |
| intensity 0 → 1 | RMS tăng 5–12 dB |
| Không lặp, xác định, reset, không bụp | theo Test chung |
| Hiệu năng | dưới 0,15 s |

### 9. Lỗi hay gặp

- Giọt đều như máy: PoissonClock phải có rng riêng; không dùng khoảng cách cố định.
- Giọt giống nhau nghe như tiếng gõ máy: luôn ngẫu nhiên hóa fc, Q, biên độ, pan.
- Bộ cộng hưởng Q cao bùng khi kích liên tục: đầu vào nhân 0,05; Biquad bandpass có đỉnh 0 dB nên không tự dao động.
- LP khoảng cách đổi đột ngột gây tiếng rè: hệ số cập nhật mỗi 32 mẫu từ giá trị đã làm mượt.
- Tốc độ λ đổi theo `breath` ở đầu khối làm kết quả phụ thuộc cỡ khối: cập nhật theo `controlPhase`.

---

## 3. ThunderEngine

### 1. Âm dùng engine này

| id | Tên | variant | params |
|---|---|---|---|
| thunder_distant | Sấm xa | distant | interval 60; intensity 0,6 |

### 2. Mô tả nghe

- Tiếng "ì ầm" trầm ở xa: dâng lên trong 0,3–1,2 giây, rền 4–10 giây với vài đợt ầm nhỏ chồng lên, rồi tắt dần. Có khi mở đầu bằng vài tiếng "đùng" bị nghẹt. Giữa hai tiếng sấm gần như yên.
- Không được có: tiếng nổ sắc chói kiểu sấm gần; tiếng rền đều như máy; khoảng cách giữa các tiếng sấm đều tăm tắp; tiếng bụp ở đầu.

### 3. Sơ đồ tín hiệu

```
lịch sự kiện (khoảng = interval × U(0,5; 1,5)) ─► bể 3 tiếng sấm
mỗi tiếng: BrownNoise L, R ─► HP 30 Hz ─► LP (150 + 350 × intensity Hz) ─► × bao hình rền × gợn RandomWalk ─┐
           0–4 tiếng "đùng": BrownNoise ─► LP 250 Hz ─► × ExpDecay ─► pan ────────────────────────────────┤
                                                                     R qua DelayLine 5–15 ms ◄─────────────┘
─► × kGain ─► trần mềm
```

### 4. Tham số

| Khóa | Phạm vi | Ánh xạ | Làm mượt |
|---|---|---|---|
| interval | 15–240 s | khoảng giữa hai lần bắt đầu = interval × rng.range(0,5; 1,5), tính khi tiếng trước bắt đầu | Áp dụng từ tiếng kế |
| intensity | 0…1 | biên độ đỉnh = 0,35 + 0,65 × intensity; fc LP rền = 150 + 350 × intensity Hz; số tiếng "đùng" = floor(rng.uniform() × (1 + 4 × intensity)); thời lượng D = rng.range(4; 10) × (0,8 + 0,4 × intensity) s | 500 ms (các tiếng đang chạy giữ thông số lúc bắt đầu, chỉ fc đổi mượt) |

### 5. Thuật toán

1. Lịch: tiếng đầu tiên sau rng.range(3; max(4; 0,5 × interval)) giây để người dùng sớm nghe thấy. Các tiếng sau theo bảng. `debugEventCount` tăng mỗi tiếng sấm.
2. Bao hình rền: lên tuyến tính trong A = rng.range(0,3; 1,2) giây, sau đó giảm hàm mũ với hằng số thời gian D/3; nhân gợn g(t) = 0,55 + 0,45 × RandomWalk(min 0,2; max 0,8 s) để có các đợt ầm; tiếng sấm kết thúc khi bao hình dưới −70 dB.
3. Tiếng "đùng": thời điểm rng.range(0; 1,5) giây sau khi bắt đầu; mỗi cái là BrownNoise → Biquad lowpass 250 Hz → ExpDecay(attack 5 ms, decay rng.range(0,25; 0,6) s), biên độ rng.range(0,6; 1,0) × biên độ đỉnh, pan rng.range(−0,6; 0,6).
4. Rền: hai BrownNoise độc lập cho L và R → highpass 30 Hz → lowpass fc Q 0,707 → nhân bao hình.
5. Không gian: mỗi tiếng sấm chọn độ trễ rng.range(5; 15) ms; kênh R của tiếng đó đi qua DelayLine với độ trễ ấy.
6. Khi đã có tiếng đang chạy, tiếng mới giảm 3 dB để tránh cộng dồn quá trần.
7. `kGain` khởi đầu 2,5 (đo lại bằng RMS hoạt động).

### 6. Bộ nhớ cấp phát sẵn

Bể 3 tiếng sấm, mỗi tiếng tối đa 5 tiếng "đùng"; DelayLine 0,02 × sampleRate mẫu.

### 7. Ngân sách CPU

Dưới 0,02 giây cho 60 giây.

### 8. Test riêng

| Test | Ngưỡng |
|---|---|
| RMS hoạt động (300 s, interval 60) | −20 ± 2 dBFS |
| RMS toàn bộ 300 s | −32 đến −24 dBFS (ghi nhận, nới được) |
| Số tiếng sấm (debugEventCount, 300 s) | interval 60 → 3–8; interval 15 → 14–30 |
| Khoảng cách không đều | hệ số biến thiên các khoảng ít nhất 0,15 |
| Phổ | năng lượng trên 1 kHz thấp hơn năng lượng 40–400 Hz ít nhất 20 dB |
| Tiếng đầu tiên | bắt đầu trước giây max(4; 0,5 × interval) |
| Không lặp | đoạn 2 s lấy từ lúc tiếng sấm đầu tiên bắt đầu (không lấy giây 1 vì có thể đang im); hai tiếng sấm liên tiếp có tương quan dưới 0,3 |
| Xác định, reset, không bụp | theo Test chung (đổi intensity) |

### 9. Lỗi hay gặp

- Chờ quá lâu mới có tiếng đầu làm người dùng tưởng hỏng: tiếng đầu tiên phải sớm (bước 1).
- Rền đều đều: thiếu gợn RandomWalk.
- BrownNoise trôi làm "ù" kéo dài sau khi sấm tắt: luôn highpass 30 Hz.

---

## 4. WaterEngine

### 1. Âm dùng engine này

| id | Tên | variant | params |
|---|---|---|---|
| stream | Suối | stream | flow 0,5; brightness 0,5 |
| waterfall | Thác nước | waterfall | flow 0,9; brightness 0,5 |
| fountain | Đài phun nước | fountain | flow 0,6; brightness 0,7 |

### 2. Mô tả nghe

- stream: róc rách: nhiều tiếng "lục bục" nhỏ có cao độ (bọt vỡ) trên nền nước chảy lổn nhổn, thay đổi liên tục, rộng hai bên.
- waterfall: ào ào dày đặc, trầm hơn suối, có độ nặng ở dải thấp; đều nhưng vẫn có cuộn chậm.
- fountain: tia nước xì nhẹ, giọt rơi lại xuống bể lách tách, nền lục bục nhẹ.
- Không được có: nhịp lục bục đều; tiếng huýt (bọt có cao độ kéo dài quá 80 ms); nghe như ồn hồng thuần thiếu kết cấu; cảm giác lặp.

### 3. Sơ đồ tín hiệu

```
PinkNoise L, R ─► HP 250 Hz ─► LP theo brightness ─► × đường bao lổn nhổn (RandomWalk 0,05–0,3 s) ─┐
PoissonClock (λ bọt) ─► bể bọt [SineOsc quét lên × ExpDecay] ─► pan ─────────────────────────────────┤
WhiteNoise ─► HP 6 kHz ─► × bắn tóe (RandomWalk nhanh, mũ 3) ───────────────────────────────────────┤─► × kGain ─► trần mềm
waterfall: BrownNoise ─► LP 150 Hz; mọi thứ × cuộn chậm (RandomWalk 3–8 s) ────────────────────────┤
fountain:  tia xì WhiteNoise ─► BP 4 kHz; giọt rơi lại (30% có bọt) ─────────────────────────────────┘
```

### 4. Tham số

| Khóa | Phạm vi | Ánh xạ | Làm mượt |
|---|---|---|---|
| flow | 0…1 | λ bọt = 40 + 200 × flow bọt/giây (stream), × 2 ở fountain, × 3 ở waterfall; mức nền = 0,3 + 0,7 × flow (waterfall 0,6 + 0,4 × flow); tần số bọt trung bình f_mean = 1 400 − 700 × flow Hz | 800 ms |
| brightness | 0…1, không nhãn | LP nền fc = 3 000 × 4,7^brightness Hz (0 → 3 kHz; 0,5 → 6,5 kHz; 1 → 14 kHz); mức bắn tóe × (0,5 + brightness) | 500 ms |

### 5. Thuật toán

1. **Nền**: PinkNoise độc lập L, R → Biquad highpass 250 Hz Q 0,707 → Biquad lowpass fc(brightness) Q 0,707 → nhân e(t) = 0,6 + 0,4 × RandomWalk(min 0,05; max 0,3 s). L và R dùng hai RandomWalk khác seed.
2. **Bọt**: khi PoissonClock kích (đếm vào `debugEventCount`): f0 = clamp(rng.gaussian() × 250 + f_mean; 300; 2 500) Hz; τ = rng.range(10; 40) ms; tần số tức thời f(t) = f0 × (1 + 0,5 × min(t/τ; 2)) (cao độ tăng như bọt nổi lên); biên độ 0,25 × rng.range(0,3; 1)²; pan rng.range(−0,7; 0,7); bao hình ExpDecay(attack 1 ms, decay τ). 20% bọt kéo theo chuỗi 1–3 bọt nữa cách nhau rng.range(15; 40) ms, mỗi bọt sau cao hơn 10% (bọt chuỗi không đếm vào `debugEventCount`).
3. **Bắn tóe**: WhiteNoise → highpass 6 kHz → nhân RandomWalk(min 0,02; max 0,1 s)³ (nhọn); mức 0,08 (stream), 0,15 (waterfall), 0,12 (fountain).
4. **waterfall**: thêm ầm BrownNoise → lowpass 150 Hz, mức 0,5; toàn bộ nhân cuộn chậm c(t) = 0,85 + 0,15 × RandomWalk(min 3; max 8 s); biên độ bọt × 0,4 (bị nền che).
5. **fountain**: thêm tia xì WhiteNoise → bandpass 4 kHz Q 0,6, mức 0,2 × (0,9 + 0,1 × RandomWalk 0,5–2 s). Giọt rơi lại: PoissonClock riêng 80 + 150 × flow lần/giây; mỗi giọt = WhiteNoise × ExpDecay(0,3 ms; 3 ms) → bandpass rng.range(2 500; 7 000) Hz Q 2, biên độ rng.range(0,15; 0,4); 30% giọt kèm bọt như bước 2 với f0 trong 1 500–3 500 Hz.
6. Trộn → × kGain → trần mềm. `kGain` khởi đầu: stream 1,4; waterfall 0,8; fountain 1,1.

### 6. Bộ nhớ cấp phát sẵn

Bể bọt 32 giọng (stream), 48 (waterfall, fountain); fountain thêm bể 24 giọt; hàng chờ bọt chuỗi 16 ô.

### 7. Ngân sách CPU

Khoảng 0,03 đến 0,06 giây cho 60 giây.

### 8. Test riêng

| Test | Ngưỡng |
|---|---|
| RMS từng âm | −20 ± 1,5 dBFS |
| Mật độ bọt chính (60 s) | stream flow 0,5 → 140 ± 12% bọt/giây |
| Trọng tâm phổ (Hz) | stream 900–2 800; waterfall 700–2 200; fountain 2 000–5 500 |
| Kết cấu: độ lệch chuẩn đường bao 20 ms | stream ít nhất 1,5 dB; waterfall 0,5–2 dB |
| Không huýt | trên các khung 50 ms liên tiếp, không có đỉnh phổ hẹp cao hơn nền 15 dB kéo dài quá 80 ms |
| Không lặp, xác định, reset, không bụp | theo Test chung (đổi flow) |

### 9. Lỗi hay gặp

- Bọt quá to và đều nghe như ếch hoặc giọt mưa: giữ biên độ nhỏ, phân bố bình phương.
- Thiếu đường bao lổn nhổn làm âm giống ồn hồng: RandomWalk nhanh là bắt buộc.
- Gọi `setFrequency` mỗi mẫu cho hàng chục bọt tốn CPU: cập nhật mỗi 8 mẫu.

---

## 5. WavesEngine

### 1. Âm dùng engine này

| id | Tên | variant | params |
|---|---|---|---|
| ocean_waves | Sóng biển | ocean | period 10; size 0,7; distance 0,2 |
| lake_lapping | Sóng hồ | lake | period 4; size 0,25; distance 0,2 |
| distant_surf | Biển xa | distant_surf | period 12; size 0,5; distance 0,8 |

### 2. Mô tả nghe

- ocean: sóng dâng ì ầm, vỡ "ào" sáng, rồi rút "xào xạc" có tiếng sỏi lạo xạo. Con sau bắt đầu khi con trước chưa rút hết; cứ vài con lại có một con lớn hơn; mỗi con đến từ vị trí hơi khác.
- lake: những cú vỗ nhỏ "óc ách" vào mạn thuyền, nhanh, nhẹ, không có tiếng vỡ lớn.
- distant_surf: tiếng biển vọng từ xa, đục, liền mạch, nhịp sóng lờ mờ.
- Không được có: nhịp đều như máy; khoảng lặng hoàn toàn giữa hai con sóng; tiếng vỡ chói ở biển xa; cảm giác vòng lặp.

### 3. Sơ đồ tín hiệu

```
lịch con sóng (P = period × U(0,75; 1,25); cứ 3–6 con có 1 con lớn) ─► bể 3 con sóng, mỗi con:
  dâng: (0,6 Brown + 0,4 Pink) ─► LP quét 300 → 1 200 Hz ─► × bao dâng ─┐
  vỡ:   Pink ─► LP mở tới 2,5–10 kHz rồi đóng ─► × bao vỡ ───────────────┤─► pan (trôi trong lúc vỡ)
  rút:  White ─► HP 1,5 kHz ─► LP 9 kHz ─► × bao rút ─────────────────────┤
  sỏi:  PoissonClock ─► click 1 ms ─► BP 2–6 kHz ──────────────────────────┘
nền: Pink ─► LP 600 Hz (không bao giờ im) ───────────────────────────────────┐
─► cộng ─► LP khoảng cách ─► × kGain ─► trần mềm ◄──────────────────────────┘
```

### 4. Tham số

| Khóa | Phạm vi | Ánh xạ | Làm mượt |
|---|---|---|---|
| period | 4–20 s | chu kỳ mỗi con = period × rng.range(0,75; 1,25); cứ rng.range(3; 6) con có một con lớn (size × 1,3) | Áp dụng từ con kế |
| size | 0…1 | biên độ vỡ = 0,3 + 0,7 × size; LP vỡ mở tới 2 500 + 7 500 × size Hz; mật độ sỏi ở đỉnh rút = 300 + 1 200 × size lần/giây | 2 s |
| distance | 0…1, không nhãn | LP khoảng cách fc = 14 000 × 0,1^distance Hz (0,2 → 8,8 kHz; 0,8 → 2,2 kHz); nén bao hình: bao^(1 − 0,5 × distance); mức nền × (1 + 2 × distance) | 1 s |

### 5. Thuật toán

Mỗi con sóng dùng thời gian tương đối u = t / P (`debugEventCount` tăng khi một con bắt đầu):

1. **Dâng** (u từ 0 đến 0,35): bao a1 = 0,5 × (u / 0,35)^1,5; nguồn = 0,6 × BrownNoise + 0,4 × PinkNoise qua SVF lowpass cutoff = 300 + 900 × (u / 0,35) Hz.
2. **Vỡ** (đỉnh ở u = 0,4): bao a2 = biên độ vỡ × (lên tuyến tính 0,15 s rồi giảm mũ với hằng số 0,12 × P); PinkNoise qua SVF lowpass cutoff mở nhanh tới mức theo size rồi đóng theo a2.
3. **Rút** (u từ 0,45 đến 1,1, chồng sang con sau): a3 = 0,45 × biên độ vỡ × e^(−(u − 0,45)/0,3), vào mượt 0,2 s; WhiteNoise → highpass 1,5 kHz → lowpass 9 kHz. Sỏi: PoissonClock tốc độ = mật độ sỏi × (a3 / giá trị đỉnh của a3); mỗi click = WhiteNoise × ExpDecay(0,1 ms; 1 ms) → bandpass rng.range(2 000; 6 000) Hz Q 1,5, biên độ rng.range(0,05; 0,2), pan = pan con sóng ± rng.range(0; 0,3).
4. **Pan**: tâm mỗi con rng.range(−0,4; 0,4); trong lúc vỡ trôi thêm rng.range(−0,2; 0,2) tuyến tính.
5. Con sau bắt đầu khi con trước tới u = 1, chồng lên phần rút.
6. **lake**: bỏ pha vỡ lớn. Thay bằng cú vỗ = WhiteNoise → bandpass rng.range(300; 1 200) Hz Q 1,5 × ExpDecay(2 ms; 80 ms), cộng "óc" thân thuyền = xung kích Biquad bandpass 150 Hz Q 3 (tắt khoảng 0,25 s); pha rút ngắn (hằng số 0,15 × P); mỗi con thêm 2–6 bọt nhỏ như WaterEngine (f0 500–1 500 Hz). Với period 4, chu kỳ thực 3–5 giây.
7. **distant_surf**: như ocean với distance 0,8: LP khoảng cách 2,2 kHz, bao hình nén, nền mạnh hơn; tiếng sỏi gần như mất sau LP.
8. **Nền**: PinkNoise → lowpass 600 Hz, mức 0,25 × biên độ vỡ trung bình × (1 + 2 × distance), để không bao giờ im.
9. `kGain` khởi đầu: ocean 1,2; lake 2,2; distant_surf 1,4.

### 6. Bộ nhớ cấp phát sẵn

Bể 3 con sóng (mỗi con 3 SVF, 3 nguồn ồn); bể 32 click sỏi; lake thêm 8 bọt và 3 bộ "óc".

### 7. Ngân sách CPU

Khoảng 0,03 đến 0,05 giây cho 60 giây.

### 8. Test riêng

| Test | Ngưỡng |
|---|---|
| RMS từng âm (120 s) | −20 ± 1,5 dBFS |
| Số con sóng (debugEventCount, 120 s) | period 10 → 9–15; period 4 (lake) → 24–40 |
| Không đều | hệ số biến thiên các khoảng giữa hai con ít nhất 0,15 |
| Không im | đường bao 200 ms không cửa sổ nào dưới −42 dBFS |
| Có nhịp nhưng không máy móc | tự tương quan đường bao 200 ms có đỉnh rộng trong period ± 30%, giá trị đỉnh dưới 0,8 |
| distant_surf | năng lượng trên 4 kHz thấp hơn ocean ít nhất 10 dB |
| Không lặp, xác định, reset, không bụp | theo Test chung (đổi size; period áp dụng từ con kế nên bỏ mục (c)) |

### 9. Lỗi hay gặp

- Nhịp đều: jitter ±25% và con lớn ngẫu nhiên là bắt buộc.
- Hở giữa hai con: con sau bắt đầu trước khi con trước rút hết, và luôn có nền.
- Tiếng vỡ nghe như bùng ồn trắng: lowpass phải mở nhanh rồi đóng dần, không để ồn trắng trần.

---

## 6. DripsEngine

### 1. Âm dùng engine này

| id | Tên | variant | params |
|---|---|---|---|
| cave_drips | Giọt nước trong hang | cave | rate 1,2; space 0,85 |
| after_rain | Giọt sau mưa | after_rain | rate 3; space 0,3 |

### 2. Mô tả nghe

- cave: từng giọt "tỏng" trong vắt rơi xuống vũng, ngân vang dài trong hang. Có vài chỗ nhỏ giọt quen thuộc, mỗi chỗ một cao độ, nhịp gần đều mà không máy móc; nền hang ù rất nhỏ.
- after_rain: lách tách từ mái hiên: giọt xuống vũng "tỏng", xuống lá "tạch", xuống tôn "tinh"; ít vang; nền mưa phùn còn sót rất nhỏ.
- Không được có: tiếng bíp điện tử (sine trần không có tiếng chạm); nhịp đều tăm tắp; vang đục làm nhòe từng giọt.

### 3. Sơ đồ tín hiệu

```
N nguồn nhỏ giọt (cao độ, pan, chu kỳ riêng) + PoissonClock giọt lạc ─► bể giọt
  "tỏng": SineOsc f0 → 0,85 f0 trong khoảng 30 ms × ExpDecay + click ồn 2 ms BP 3 kHz
  after_rain thêm "tạch" (ồn BP 1–3 kHz 4 ms) và "tinh" (Biquad BP 3–5 kHz Q 20, khoảng 60 ms)
─► khô ─┬────────────────────────────────────────────────┐
        └─► FDNReverb (size, decay theo space) ─► ướt ──┴─► trộn ─► × kGain ─► trần mềm
cave: nền BrownNoise ─► LP 120 Hz (mức nhỏ) ─► cũng vào FDNReverb
after_rain: nền mưa phùn Pink ─► LP 4 kHz (không vào vang)
```

### 4. Tham số

| Khóa | Phạm vi | Ánh xạ | Làm mượt |
|---|---|---|---|
| rate | 0,2–10 giọt/giây | 80% tổng giọt chia đều cho N nguồn: chu kỳ của mỗi nguồn T = N / (0,8 × rate), mỗi giọt lệch rng.range(0,85; 1,15) × T; 20% còn lại là giọt lạc từ PoissonClock tốc độ 0,2 × rate | 1 s (áp dụng cho lần giọt kế; nếu rate đổi hơn 2 lần thì tính lại thời điểm giọt kế theo chu kỳ mới) |
| space | 0…1 | FDNReverb: size = 0,3 + 0,7 × space; decayS = 0,8 + 5,2 × space; damping 0,35; mix = 0,15 + 0,6 × space | 300 ms |

### 5. Thuật toán

1. **Nguồn**: cave N = 5, after_rain N = 8. Trong init mỗi nguồn nhận f0 (cave rng.range(700; 2 200) Hz; after_rain rng.range(900; 2 500) Hz), pan rng.range(−0,8; 0,8), độ to rng.range(0,5; 1).
2. **Giọt "tỏng"** (`debugEventCount` tăng mỗi giọt mọi loại): SineOsc với f(t) = f0' × (1 − 0,15 × (1 − e^(−t / 0,02))), f0' = f0 nguồn × rng.range(0,97; 1,03); ExpDecay(attack 0,5 ms, decay rng.range(40; 120) ms); cộng click = WhiteNoise × ExpDecay(0,1 ms; 2 ms) → bandpass 3 kHz Q 1, mức 0,3.
3. **after_rain** chọn loại bề mặt: 50% "tỏng"; 30% "tạch" = WhiteNoise × ExpDecay(0,2 ms; 4 ms) → bandpass rng.range(1 000; 3 000) Hz Q 1,5; 20% "tinh" = xung kích Biquad bandpass rng.range(3 000; 5 000) Hz Q 20.
4. **Vang**: tín hiệu khô sau pan vào `FDNReverb.process`; đầu ra = khô × (1 − 0,5 × mix) + ướt × mix.
5. **Nền**: cave = BrownNoise → highpass 25 Hz → lowpass 120 Hz Q 0,707, mức 0,03, đi vào vang. after_rain = PinkNoise → lowpass 4 kHz, mức 0,06, không vào vang.
6. `kGain` khởi đầu (theo RMS hoạt động): cave 2,0; after_rain 1,6.

### 6. Bộ nhớ cấp phát sẵn

Bể 16 giọt; bảng 8 nguồn; một FDNReverb.

### 7. Ngân sách CPU

FDNReverb chiếm phần lớn: khoảng 0,03 đến 0,05 giây cho 60 giây.

### 8. Test riêng

| Test | Ngưỡng |
|---|---|
| RMS hoạt động | −20 ± 2 dBFS |
| Số giọt (60 s) | rate 1,2 → 72 ± 15%; rate 3 → 180 ± 15% |
| Cao độ | với space 0, trọng tâm phổ 700–2 600 Hz |
| Vang | space 0,85 cho năng lượng trong 300–600 ms sau mỗi giọt cao hơn space 0 ít nhất 10 dB |
| Gần đều, không máy móc | hệ số biến thiên các khoảng giữa hai giọt của cùng một nguồn 0,08–0,25 |
| Không lặp, xác định, reset, không bụp | theo Test chung (đổi rate, space) |

### 9. Lỗi hay gặp

- Sine trần nghe như tiếng bíp: click đầu và cao độ giảm là bắt buộc.
- Mix vang cao làm mất độ rõ: phần khô luôn ít nhất 50%.
- Kéo rate từ 10 về 0,2 làm nguồn "đợi" rất lâu: tính lại thời điểm giọt kế khi rate đổi lớn.

---

## 7. UnderwaterEngine

### 1. Âm dùng engine này

| id | Tên | variant | params |
|---|---|---|---|
| underwater | Dưới nước | deep | bubbles 0,3 |
| aquarium | Bể cá | aquarium | bubbles 0,75 |

### 2. Mô tả nghe

- deep: như đang lặn: ù trầm, nặng tai, đổi rất chậm; thỉnh thoảng một chuỗi bong bóng "bục bục" trầm, nghẹt, nổi lên.
- aquarium: ngồi cạnh bể cá: máy bơm ù nhẹ, nước từ máy lọc chảy róc rách, sủi tăm li ti liên tục, thỉnh thoảng một bọt to vỡ.
- Không được có: tiếng ù 50 Hz to hoặc rè (aquarium); bong bóng sắc như giọt mưa; im lặng tuyệt đối.

### 3. Sơ đồ tín hiệu

```
deep:     BrownNoise L, R ─► HP 25 Hz ─► LP 2 tầng (180–400 Hz trượt chậm) ─► × RandomWalk ±3 dB ─┐
          chuỗi bọt: SineOsc quét lên × ExpDecay ─► LP 2 kHz ─► pan ───────────────────────────────┤
aquarium: hum 50/100/150 Hz (SineOsc, mức nhỏ) ────────────────────────────────────────────────────┤─► × kGain ─► trần mềm
          nước lọc rơi: Pink ─► BP 800 Hz × RandomWalk + bọt nhỏ ────────────────────────────────┤
          sủi tăm: PoissonClock ─► ping 1,5–4 kHz 5–15 ms; bọt to vỡ ─────────────────────────────┘
```

### 4. Tham số

| Khóa | Phạm vi | Ánh xạ | Làm mượt |
|---|---|---|---|
| bubbles | 0…1 | deep: chuỗi bọt/giây = 0,3 + 8 × bubbles²; aquarium: sủi tăm = 200 + 400 × bubbles lần/giây, mức sủi = 0,1 + 0,25 × bubbles, bọt to = 0,2 + 1,5 × bubbles lần/giây | 1 s |

### 5. Thuật toán

**deep**

1. BrownNoise độc lập L, R → highpass 25 Hz → hai Biquad lowpass Q 0,5412 và 1,3066 với fc(t) = 180 + 220 × RandomWalk(min 4; max 12 s); biên độ nhân 10^(((RandomWalk(4–12 s) − 0,5) × 6) / 20), tức ±3 dB.
2. Chuỗi bọt (`debugEventCount` tăng mỗi chuỗi): n = số nguyên rng.range(3; 12) bọt cách nhau rng.range(40; 90) ms. Bọt thứ k: tần số đầu rng.range(250; 900) × (1 + 0,05 × k) Hz, quét lên gấp 1,6 lần trong thời gian sống rng.range(40; 120) ms; ExpDecay(attack 3 ms, decay 50 ms); biên độ rng.range(0,15; 0,35). Cả chuỗi qua Biquad lowpass 2 kHz Q 0,707; pan của chuỗi rng.range(−0,6; 0,6), trôi nhẹ ±0,1.

**aquarium**

3. Hum: SineOsc 50 Hz (mức 0,02), 100 Hz (0,012), 150 Hz (0,006) — điện lưới 50 Hz; biên độ điều biến ±0,5% bằng SineLFO 0,3 Hz cho bớt cứng.
4. Nước lọc rơi: PinkNoise → bandpass 800 Hz Q 0,8 × RandomWalk(0,05–0,25 s), mức 0,12; cộng 30 bọt/giây kiểu WaterEngine với f0 600–1 800 Hz.
5. Sủi tăm (`debugEventCount` tăng mỗi lần sủi): mỗi lần là SineOsc rng.range(1 500; 4 000) Hz × ExpDecay(0,5 ms; rng.range(5; 15) ms), biên độ rng.range(0,02; 0,06) × (mức sủi / 0,3), pan rng.range(−0,3; 0,3).
6. Bọt to vỡ: SineOsc rng.range(300; 700) Hz quét lên gấp 1,4 lần trong 60 ms, cộng click ngắn, biên độ 0,25.
7. `kGain` khởi đầu: deep 1,6; aquarium 1,3.

### 6. Bộ nhớ cấp phát sẵn

deep: 4 chuỗi × 12 bọt. aquarium: 24 giọng sủi, 16 bọt lọc, 4 bọt to.

### 7. Ngân sách CPU

Khoảng 0,02 đến 0,04 giây cho 60 giây.

### 8. Test riêng

| Test | Ngưỡng |
|---|---|
| RMS từng âm | −20 ± 1,5 dBFS |
| Trọng tâm phổ | deep dưới 450 Hz; aquarium 600–2 500 Hz |
| Hum aquarium | đỉnh 50 Hz cao hơn nền lân cận (40–60 Hz trừ đỉnh) 6–20 dB |
| Mật độ (60 s) | deep bubbles 0,3 → 61 chuỗi ± 20%; aquarium bubbles 0,75 → 500 ± 12% lần sủi/giây |
| Không lặp, xác định, reset, không bụp | theo Test chung (đổi bubbles) |

### 9. Lỗi hay gặp

- Ù 50 Hz méo trên loa điện thoại: giữ mức thấp, chỉ dùng sine.
- Lowpass hai tầng đổi fc liên tục gây rè: cập nhật mỗi 32 mẫu từ fc đã làm mượt.

---

## 8. WindEngine

### 1. Âm dùng engine này

| id | Tên | variant | params |
|---|---|---|---|
| wind_soft | Gió nhẹ | soft | strength 0,3; gustiness 0,3 |
| wind_strong | Gió mạnh | strong | strength 0,8; gustiness 0,7 |
| wind_forest | Gió qua rừng | forest | strength 0,5; gustiness 0,5 |
| wind_mountain | Gió núi | mountain | strength 0,6; gustiness 0,6 |

### 2. Mô tả nghe

- soft: gió thổi nhẹ, lên xuống chậm như hơi thở, không rít.
- strong: từng cơn gió lớn, rít cao khi giật, ù trầm vỗ vào cửa, có tiếng hú qua khe.
- forest: gió lùa qua tán cây: lá xào xạc dày khi cơn gió tới, chậm hơn cơn gió một chút, trải rộng hai bên.
- mountain: gió trống trải trên núi, có tiếng hú trầm dài trượt cao độ chậm.
- Không được có: tiếng hú cao độ cố định như còi; nhịp cơn gió đều; tiếng xào xạc như mưa, không theo cơn gió (forest); rè khi cơn gió đổi nhanh.

### 3. Sơ đồ tín hiệu

```
RandomWalk chậm (6–20 s) + RandomWalk nhanh (1–4 s) × gustiness ─► g(t) cơn gió 0…1 ─► Smoother 50 ms
PinkNoise L, R ─► SVF (cutoff 250 + 900 g Hz, q theo variant) ─► 0,7 bp + 0,3 lp ─► × (0,3 + 0,7 g) ─► LP (800 + 6 000 g) ─┐
strong:   hú (WhiteNoise ─► Biquad BP Q 12, tâm 400 + 500 g) + vỗ (BrownNoise ─► LP 80 Hz × fast²) ───────────────────────┤
forest:   xào xạc (VelvetNoise L, R, mật độ theo g trễ 0,3 s ─► HP 3 kHz ─► LP 9 kHz) ──────────────────────────────────────┤─► × kGain ─► trần mềm
mountain: hú trầm (Pink ─► Biquad BP Q 8–15, tâm 120–300 Hz trượt RandomWalk) ──────────────────────────────────────────┘
```

### 4. Tham số

| Khóa | Phạm vi | Ánh xạ | Làm mượt |
|---|---|---|---|
| strength | 0…1 | base = strength; q lõi = q_variant × (1 + 0,6 × strength) | 2 s |
| gustiness | 0…1 | g = clamp(base × (0,7 + 0,3 × slow) + gustiness × 0,8 × (fast² − 0,3); 0; 1), với slow, fast là hai RandomWalk 0…1 | 2 s |

### 5. Thuật toán

1. Hai RandomWalk: slow (min 6; max 20 s; mountain 10–30 s) và fast (min 1; max 4 s). Tính g mỗi 32 mẫu, rồi làm mượt bằng Smoother 50 ms.
2. Lõi: PinkNoise L, R độc lập → `SVF.set(cutoffHz: 250 + 900 × g, q: q lõi)` → x = 0,7 × bp + 0,3 × lp → × (0,3 + 0,7 × g) → Biquad lowpass fc = 800 + 6 000 × g Hz Q 0,707.
3. q_variant: soft 0,7; strong 1,6; forest 0,9; mountain 1,2.
4. strong: hú = WhiteNoise → Biquad bandpass tâm 400 + 500 × g Hz Q 12, mức 0,25 × g²; vỗ = BrownNoise → lowpass 80 Hz × fast², mức 0,3.
5. forest: xào xạc = trộn hai VelvetNoise mật độ cố định 2 000 và 6 000 xung/giây theo g_trễ (mật độ hiệu dụng 2 000 + 4 000 × g_trễ; mỗi kênh một cặp seed riêng, vì VelvetNoise chưa đổi mật độ khi đang chạy) → highpass 3 kHz → lowpass 9 kHz, mức 0,35 × g_trễ. g_trễ = g qua Smoother 300 ms (cây phản ứng chậm hơn gió). Lõi gió giảm 3 dB.
6. mountain: hú trầm = PinkNoise → Biquad bandpass tâm 120 + 180 × RandomWalk(5–15 s) Hz, Q chọn trong init rng.range(8; 15), mức 0,4 × (0,5 + 0,5 × g).
7. soft: nén g = 0,6 × g + 0,15 (ít động); lowpass cuối tối đa 3 500 Hz.
8. `kGain` khởi đầu: soft 1,8; strong 0,9; forest 1,2; mountain 1,1.

### 6. Bộ nhớ cấp phát sẵn

Không có bể giọng: 2 SVF, 4–6 Biquad, 3 RandomWalk, 4 VelvetNoise (forest), vài Smoother.

### 7. Ngân sách CPU

Khoảng 0,02 đến 0,03 giây cho 60 giây (SVF đổi hệ số mỗi 32 mẫu).

### 8. Test riêng

| Test | Ngưỡng |
|---|---|
| RMS từng âm | −20 ± 1,5 dBFS |
| Độ động: độ lệch chuẩn đường bao 200 ms | soft 1–3 dB; strong 3–9 dB; forest 2–6 dB; mountain 2–7 dB |
| Không chu kỳ | tự tương quan đường bao 200 ms ở độ trễ 5–60 s dưới 0,5 |
| Trọng tâm phổ (Hz) | soft 300–1 200; strong 500–2 200; forest 1 500–5 000; mountain 250–1 000 |
| forest bám cơn gió | tương quan giữa đường bao lõi gió và đường bao dải 3–9 kHz (lệch 0,3 s) ít nhất 0,5 |
| strength = 0 | vẫn có tiếng, RMS trên −34 dBFS |
| Không lặp, xác định, reset, không bụp | theo Test chung (đổi strength, gustiness) |

### 9. Lỗi hay gặp

- SVF đổi tâm và q nhanh gây rè: làm mượt g; dùng SVF cho phần điều biến, không dùng Biquad.
- Hú cao độ cố định thành tiếng còi: tâm luôn trượt theo g hoặc RandomWalk.
- strength = 0 phải còn gió rất nhẹ, không im.

---

## 9. FireEngine

### 1. Âm dùng engine này

| id | Tên | variant | params |
|---|---|---|---|
| campfire | Lửa trại | campfire | crackle 0,7; roar 0,5 |
| fireplace | Lò sưởi | fireplace | crackle 0,45; roar 0,5 |

### 2. Mô tả nghe

- campfire: lửa phừng phực trầm phía sau; củi nổ "tách", "lốp bốp" ngẫu nhiên khắp hai bên, có lúc cụm nổ liên tiếp, có lúc một tiếng "rắc" to của thanh củi gãy; xì xì nhẹ của nhựa cây sôi.
- fireplace: trong nhà: lửa ấm hơn, trầm hơn, tiếng tách thưa và tròn hơn, có chút vang phòng, hai bên hẹp hơn.
- Không được có: tiếng tách đều như đồng hồ; click chói đau tai; tiếng xì như ồn trắng trần; nền ù đứng yên.

### 3. Sơ đồ tín hiệu

```
phừng phực: BrownNoise L, R ─► HP 40 Hz ─► LP (300 + 300 × roar Hz) ─► × RandomWalk (0,5–3 s, ±4 dB) ─┐
xì:         WhiteNoise ─► BP 3–6 kHz ─► × RandomWalk nhanh (0,05–0,2 s) mũ 3 ────────────────────────┤
tách:       PoissonClock (cụm) ─► bể click [ồn × ExpDecay 0,3–1,5 ms ─► BP 1,5–6 kHz] ─► pan ──────────┤─► fireplace: FDNReverb nhỏ ─► × kGain ─► trần mềm
nổ to:      SineOsc 200–600 Hz × ExpDecay 20 ms + click to ──────────────────────────────────────────┤
sôi:        PoissonClock 30–120 lần/giây ─► click rất nhỏ BP 4–8 kHz ───────────────────────────────┘
```

### 4. Tham số

| Khóa | Phạm vi | Ánh xạ | Làm mượt |
|---|---|---|---|
| crackle | 0…1 | cụm tách/giây = 0,5 + 14 × crackle² (0,7 → 7,4; 0,45 → 3,3), fireplace nhân 0,6; nổ to = 0,05 + 0,25 × crackle lần/giây; sôi = 30 + 90 × crackle lần/giây | 300 ms |
| roar | 0…1, không nhãn | mức phừng phực = 0,2 + 0,6 × roar; fc LP = 300 + 300 × roar Hz | 1 s |

### 5. Thuật toán

1. Phừng phực: BrownNoise L, R → highpass 40 Hz → Biquad lowpass fc Q 0,707 → × 10^(((RandomWalk(0,5–3 s) − 0,5) × 8) / 20) (±4 dB).
2. Xì: WhiteNoise → bandpass (tâm chọn trong init rng.range(3 000; 6 000) Hz, Q 0,8) → × RandomWalk(0,05–0,2 s)³, mức 0,06.
3. Cụm tách (`debugEventCount` tăng mỗi cụm): một click chính và k = min(4; floor(rng.exponential(mean: 1,2))) click phụ, cách nhau rng.range(5; 60) ms. Mỗi click = WhiteNoise × ExpDecay(attack 0,05 ms, decay rng.range(0,3; 1,5) ms) → Biquad bandpass tâm rng.range(1 500; 6 000) Hz, Q rng.range(0,8; 2). Biên độ click chính a = 0,5 × min(1; 0,1 × rng.uniform()^(−0,6)) (đuôi nặng: phần lớn nhỏ, hiếm khi to); click phụ 0,6 × a. Pan click chính rng.range(−0,8; 0,8) (fireplace ±0,4); click phụ lệch ±0,1 quanh click chính.
4. Nổ to: SineOsc rng.range(200; 600) Hz × ExpDecay(1 ms; 20 ms) mức 0,4, cộng một click chính biên độ 0,9.
5. Sôi: click biên độ rng.range(0,01; 0,03), decay 0,2 ms, bandpass rng.range(4 000; 8 000) Hz.
6. fireplace: tâm click 1 000–4 000 Hz; fc phừng phực cộng thêm 100 Hz, mức nhân 1,2; FDNReverb size 0,25, decayS 0,4, damping 0,5, mix 0,12.
7. `kGain` khởi đầu: campfire 1,4; fireplace 1,5.

### 6. Bộ nhớ cấp phát sẵn

Bể 24 click (chính và phụ dùng chung), 4 giọng nổ to, 16 click sôi, hàng chờ click phụ 16 ô; fireplace thêm một FDNReverb.

### 7. Ngân sách CPU

Khoảng 0,02 đến 0,04 giây cho 60 giây.

### 8. Test riêng

| Test | Ngưỡng |
|---|---|
| RMS từng âm | −20 ± 1,5 dBFS |
| Số cụm tách (60 s) | campfire crackle 0,7 → 7,4 ± 15% cụm/giây; fireplace crackle 0,45 → 2,0 ± 15% |
| Không click đau tai | đỉnh trừ RMS không quá 18 dB |
| Trọng tâm phổ | campfire 300–1 500 Hz; fireplace 200–1 000 Hz và thấp hơn campfire ít nhất 15% |
| Không đều | hệ số biến thiên các khoảng giữa hai cụm ít nhất 0,7 (gần Poisson) |
| Không lặp, xác định, reset, không bụp | theo Test chung (đổi crackle) |

### 9. Lỗi hay gặp

- Click quá nhọn: attack 0,05 ms và luôn qua bandpass; không dùng xung một mẫu.
- Tách đều như đồng hồ: phải Poisson cộng cụm.
- Phừng phực đứng yên: thiếu RandomWalk biên độ.

---

## Đề xuất sửa hợp đồng — đã chốt

| # | Đề xuất | Quyết định |
|---|---|---|
| 1 | Hàm đo cho test | Nhận. Dùng tên trong API bắt buộc (04-DSP): `SignalStats.maxNormalizedCrossCorrelation`, `SignalStats.envelopeDb`, `SpectrumAnalyzer.averageMagnitudesDb`, `SpectrumAnalyzer.centroidHz`, `SpectrumAnalyzer.octaveBandLevelsDb`. Chữ ký có thể khác bản nháp ở trên; theo API |
| 2 | `SoftClip.ceiling` | Nhận |
| 3 | Xác định theo seed, không phụ thuộc cỡ khối | Nhận, ghi trong 04-DSP "Quy ước bổ sung" |
| 4 | `Biquad.set*` chỉ tính hệ số | Nhận, ghi trong 04-DSP |
| 5 | `VelvetNoise.setDensity` | Nhận; WindEngine dùng một nguồn và đổi mật độ |
| 6 | `debugEventCount`, `debugSmoothed` | Nhận cho mọi engine |
