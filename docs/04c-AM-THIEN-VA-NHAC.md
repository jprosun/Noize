# Noize · Âm thiền và nhạc (04c)

Đặc tả 5 engine và một giọng chuông dùng chung của **noize-sound-tonal**. Mỗi engine một file trong `Packages/NoizeKit/Sources/NoizeDSP/Engines/`, giữ nguyên tên lớp và `init(config:)` của stub. `BellVoice` là file mới `Engines/BellVoice.swift`, cũng thuộc agent này. Test viết trong `Packages/NoizeKit/Tests/NoizeDSPTests/TonalEnginesTests.swift`.

Đọc trước: `docs/06-KIEN-TRUC.md` (luật thời gian thực), `docs/04-DSP-NEN-TANG.md` (API bắt buộc, chỉ dùng đúng các kiểu ở đó, gồm giao diện `BellVoice`), `Contracts/GeneratorContracts.swift`, `NoizeCore/Resources/catalog.json`.

| Thành phần | File | Số âm | Độ khó |
|---|---|---|---|
| ToneEngine | ToneEngine.swift | 16 | Thấp |
| BellEngine | BellEngine.swift | 3 | Cao |
| BellVoice | BellVoice.swift | (dùng cho chuông thiền, Pomodoro, âm báo thở) | Trung bình |
| ChimesEngine | ChimesEngine.swift | 2 | Trung bình |
| DroneEngine | DroneEngine.swift | 4 | Trung bình |
| PluckEngine | PluckEngine.swift | 3 | Cao |

Thứ tự làm đề xuất: Tone, Bell, BellVoice (dùng lại công thức của Bell), Chimes, Drone, Pluck. noize-engine cần BellVoice sớm cho BellNode nên làm ngay sau Bell.

## Quy ước chung

### Khung lớp

- `init(config:)`: đọc `config.variant` và chuyển thành `enum` nội bộ (variant lạ thì dùng variant đầu tiên trong catalog); đọc tham số bằng `config.value(key, mặc định)`; cấp phát mọi bể giọng, PartialBank, KarplusStrong, đường trễ, bảng hằng số ở đây.
- Bảng partial là hằng số nhưng phải chép vào `UnsafeMutablePointer<Float>` trong init. Không đọc `static let` mảng từ luồng render, vì lần truy cập đầu tiên của `static let` có thể cấp phát.
- Ô tham số: `targets: UnsafeMutablePointer<Float>` cấp phát trong init, mỗi khóa một ô. `setParameter` kẹp giá trị vào phạm vi catalog rồi ghi ô; khóa lạ thì bỏ qua.
- Làm mượt: mỗi ô một `Smoother` với thời gian ghi trong bảng tham số. Tham số "áp dụng từ sự kiện kế" (cao độ chuông, khoảng gõ, nhịp độ) chỉ đọc ô đích lúc tạo sự kiện mới.
- Tốc độ điều khiển: tính lại hệ số lọc, tốc độ sự kiện, độ lợi mỗi 32 mẫu theo bộ đếm nội bộ `controlPhase` chạy liên tục qua các lần render; lịch sự kiện tính theo bộ đếm mẫu nội bộ `sampleClock` (Int64). Không theo đầu khối, để kết quả không phụ thuộc cỡ khối.
- Ngẫu nhiên: `var seeder = Rng(seed: config.seed)`; mỗi nguồn ngẫu nhiên nhận `seeder.next()` theo thứ tự cố định ghi trong code. Cấm `Float.random`.
- `reset()`: đưa về đúng trạng thái ngay sau init: gieo lại Rng bằng seed gốc, xóa PartialBank và giọng, `sampleClock = 0`, `controlPhase = 0`.
- Gỡ lỗi cho test: `internal var debugEventCount: Int` (đếm sự kiện chính, ghi rõ ở từng engine), `internal func debugSmoothed(_ key: String) -> Float`, và với engine có giai điệu hoặc lịch gõ: bộ đệm vòng `internal` 512 ô ghi (thời điểm mẫu, chỉ số nốt hoặc ống) của mỗi sự kiện.
- Không aliasing: không tạo partial hay họa âm trên 0,45 × sampleRate; vượt thì bỏ.
- Thang âm: ngũ cung trưởng, bậc [0; 2; 4; 7; 9] nửa cung, lặp mỗi quãng tám; tần số = rootHz × 2^(bậc / 12).
- Chuẩn hóa: cuối chuỗi nhân `kGain` của variant (hằng số đo bằng test), rồi qua trần mềm:

```swift
/// Trần mềm −1 dBFS: dưới 0,7 đi thẳng, trên đó nén mượt, không bao giờ vượt 0,89.
/// Giả định SoftClip.process dạng tanh.
@inline(__always) fileprivate func softCeiling(_ x: Float) -> Float {
    let a = abs(x)
    if a <= 0.7 { return x }
    let y = 0.7 + 0.19 * SoftClip.process((a - 0.7) / 0.19)
    return x < 0 ? -y : y
}
```

### Giả định về PartialBank

Công thức chuông, chuông gió, kalimba, hộp nhạc dựa trên ngữ nghĩa sau của `PartialBank.addPartial(frequencyHz:amplitude:decayS:beatHz:pan:)`. noize-dsp cần xác nhận trong 04-DSP-NEN-TANG.md (xem đề xuất cuối file):

- `decayS` là T60, thời gian để partial giảm 60 dB.
- `beatHz` lớn hơn 0: partial gồm hai sine ở f − beatHz/2 và f + beatHz/2, mỗi sine biên độ amplitude/2, tạo phách đúng beatHz.
- Partial bắt đầu ở pha sin 0 với attack raised-cosine 2 ms, nên không click.
- `pan` từ −1 đến 1 theo luật công suất không đổi.
- Partial dưới −90 dB tự giải phóng ô.

### Mức

- Âm liên tục (Drone, tanpura): RMS trung bình công suất hai kênh trên 60 giây (bỏ 2 giây đầu) = −20 ± 1,5 dBFS.
- Âm có sự kiện thưa (Bell, Chimes, kalimba, music_box): "RMS hoạt động" = chia thành cửa sổ 400 ms, giữ cửa sổ có RMS trên −50 dBFS, lấy trung bình công suất: −20 ± 2 dBFS.
- Tone: RMS −26 ± 0,5 dBFS mỗi kênh, vì âm đơn tần dễ chói và mệt tai hơn ồn ở cùng mức.
- Đỉnh mọi engine ≤ −1 dBFS.

### Test chung

1. Đọc params của âm từ `catalog.json` thật (đi từ `#filePath` lên `Packages/NoizeKit/`, giải mã bằng struct cục bộ), gộp mặc định engine như `Catalog.resolvedParams`.
2. Render bằng `RenderHarness.render(_:seconds:blockSize:)`, sampleRate 48 000, seed 42.
3. Xác định: hai lần render cùng seed giống hệt; blockSize 512 và 333 giống hệt; seed 43 cho chuỗi sự kiện khác seed 42.
4. Reset: render 3 giây, `reset()`, render 3 giây; lần sau giống hệt lần đầu.
5. Không lặp:
   - Engine có sự kiện: trong 512 sự kiện đầu (bộ đệm gỡ lỗi), không có đoạn 16 sự kiện nào lặp lại y hệt (chỉ số nốt hoặc ống, cùng khoảng thời gian làm tròn 10 ms).
   - Drone: tự tương quan của đường bao RMS 500 ms và của trọng tâm phổ 500 ms ở độ trễ 5–60 giây dưới 0,7.
   - Tone: không áp dụng, sine là tuần hoàn theo bản chất.
6. Không bụp khi đổi tham số: render 2 giây, `setParameter` nhảy từ min lên max, render thêm 1 giây.
   - (a) Đỉnh trong 50 ms sau khi đổi không vượt đỉnh lớn nhất của 2 giây trước quá 3 dB.
   - (b) Bước nhảy mẫu lớn nhất `abs(x[n] − x[n−1])` trong 100 ms sau khi đổi không vượt bước nhảy lớn nhất của 1 giây trước quá 0,05.
   - (c) Với tham số làm mượt: `debugSmoothed(key)` sau 10 ms chưa đi quá 25% quãng đường.
7. Không click khi có sự kiện: trong 5 ms đầu mỗi lần gõ hoặc gảy, bước nhảy mẫu không vượt bước nhảy lớn nhất của 1 giây trước quá 0,05.
8. Không NaN, Inf; DC dưới 0,005.
9. Hiệu năng ở Release: 60 giây stereo dưới ngưỡng của engine (mặc định 0,15 giây trên Mac Apple Silicon).
10. Nghe thử: `NOIZE_AUDITION=1` thì xuất 30 giây mỗi âm (Bell 90 giây) thành `build/auditions/<id>.wav`.
11. Hiệu chỉnh: `testPrintCalibration` in mức đo được; chỉnh `kGain` tới khi lệch ±0,5 dB rồi mới khóa test mức.

### Ghi chú trung thực

Hiệu quả của binaural, isochronic và các tần số Solfeggio đối với giấc ngủ, sự tập trung hay sức khỏe chưa được khoa học xác nhận chắc chắn. Engine chỉ tạo âm đúng tần số; mô tả trong app phải trung lập và không hứa chữa bệnh.

---

## 1. BellEngine

### 1. Âm dùng engine này

| id | Tên | variant | params |
|---|---|---|---|
| singing_bowl | Chuông xoay | singing_bowl | rootHz 165 (đợt 5; đặc tả đầu 220); interval 16 (đợt 6; đặc tả đầu 18) |
| temple_bell | Chuông chùa | temple | rootHz 82; interval 19,5 (chủ nhân 15/12: nhanh hơn 1,5 s so với 21 của đợt 6; đặc tả đầu 40) |
| gong | Cồng | gong | rootHz 70; interval 16 (đợt 6; đặc tả đầu 45) |

### 2. Mô tả nghe

- singing_bowl: tiếng "boong" trong, ngân rất lâu, có độ "ua ua" chậm khi ngân vì các cặp âm lệch nhau; tiếng dùi mềm (gỗ bọc da); lần gõ sau đến khi lần trước còn ngân.
- temple_bell: chuông đồng lớn ở chùa: "boong" trầm và dày, bên dưới có tiếng "ừm" rất trầm, ngân 20–40 giây, phách "ung… ung" chậm; tiếng chày gỗ "thịch" nhẹ lúc thỉnh.
- gong: sau tiếng đánh trầm ban đầu, âm sáng dần lên trong 1–3 giây như "bùng" ra, rồi lan rộng với nhiều âm không hòa, ngân dài.
- Không được có: âm điện tử (sine trần không có tiếng dùi); phách nhanh trên 3 Hz gây rung khó chịu; click khi gõ; nhịp gõ đều tăm tắp; các lần gõ giống hệt nhau.

### 3. Sơ đồ tín hiệu

```
lịch gõ (interval × U(0,8; 1,2)) ─► BellRecipe.strike(variant, rootHz, velocity 0,8–1,0) ─► PartialBank ─┐
                                └─► tiếng dùi: ồn ngắn ─► lọc ─► × ExpDecay ───────────────────────────┤
gong: đầu ra ─► SVF lowpass "bùng" (300 Hz → 6 kHz trong 2,5 s, rồi về 1 kHz) + ánh kim (ồn BP 3 kHz) ──┤
singing_bowl: xoay stereo chậm (SineLFO 0,15 Hz, ±8%) ──────────────────────────────────────────────────┘
─► × kGain ─► trần mềm
```

### 4. Tham số

| Khóa | Phạm vi | Ánh xạ | Làm mượt |
|---|---|---|---|
| rootHz | 50–800 Hz | nốt chính; mọi partial = rootHz × tỉ lệ trong bảng của variant | Áp dụng từ lần gõ kế; lần đang ngân giữ cao độ như chuông thật |
| interval | 4–120 s | khoảng giữa hai lần gõ = interval × rng.range(0,8; 1,2) | Áp dụng từ lần gõ kế |

Đợt 6: khoảng gõ mặc định bằng thời gian một nhát ngân hết (đỉnh xuống 40 dB, kể cả vang của sảnh): singing_bowl (thuật toán) 18 s, temple 20 s, gong 15 s; ±20% giữ nguyên (vẫn là biến thiên tự nhiên, hệ số biến thiên 0,115). Nhát sau đến khi nhát trước còn dưới −30 dB, không để quãng im dài (số đo ở `docs/progress/noize-w6-bells.md`). Thanh "Khoảng gõ" vẫn là khoảng giữa hai nhát: kéo xuống dưới thời gian ngân thì chuông chồng lên nhau, đó là lựa chọn của người nghe.

### 5. Thuật toán

Một lần gõ là `BellRecipe.strike(kind:rootHz:velocity:bank:rng:)`, một hàm `internal` trong `BellEngine.swift`, dùng chung với BellVoice. Mỗi lần gõ: tỉ lệ partial nhân rng.range(0,997; 1,003) (gõ chỗ hơi khác), beatHz nhân rng.range(0,85; 1,15), velocity = rng.range(0,8; 1,0). `debugEventCount` tăng mỗi lần gõ. Lần gõ đầu tiên sau 0,3 giây.

**singing_bowl** (tỉ lệ theo đo đạc bát hát Himalaya):

| Tỉ lệ | Biên độ | T60 (s) | beatHz | pan |
|---|---|---|---|---|
| 1,000 | 1,00 | 30 | 0,7 | rng ±0,15 |
| 2,770 | 0,55 | 16 | 1,3 | rng ±0,2 |
| 5,150 | 0,28 | 8 | 2,1 | rng ±0,3 |
| 8,110 | 0,14 | 4 | 2,8 | rng ±0,35 |
| 11,600 | 0,06 | 2 | 0 | rng ±0,4 |

- Tiếng dùi: WhiteNoise × ExpDecay(attack 0,5 ms, decay 6 ms) → bandpass 2 500 Hz Q 0,8, mức 0,08 × velocity.
- "Ua ua": sinh từ beatHz của các cặp; thêm xoay stereo L × (1 + 0,08 × lfo), R × (1 − 0,08 × lfo) với SineLFO 0,15 Hz.

**temple** (chuông đồng lớn; rootHz là nốt chính, có "hum" thấp hơn một quãng tám):

| Tỉ lệ | Biên độ | T60 (s) | beatHz |
|---|---|---|---|
| 0,500 (hum) | 0,50 | 40 | 0,3 |
| 1,000 (nốt chính) | 1,00 | 30 | 0,6 |
| 2,040 | 0,50 | 18 | 0,8 |
| 2,660 | 0,35 | 12 | 1,0 |
| 3,980 | 0,25 | 8 | 1,2 |
| 5,200 | 0,15 | 5 | 1,5 |
| 6,800 | 0,08 | 3 | 0 |

- Pan mọi partial rng ±0,1 (chuông lớn ở giữa, độ rộng đến từ phách).
- Tiếng chày gỗ: BrownNoise × ExpDecay(attack 2 ms, decay 40 ms) → lowpass 400 Hz, mức 0,25 × velocity; cộng WhiteNoise × ExpDecay(0,5 ms; 8 ms) → bandpass 1 200 Hz, mức 0,05.
- Ở rootHz 82, hum 41 Hz gần như không nghe trên loa điện thoại; các partial 167–558 Hz vẫn mang tiếng chuông. Không tăng hum để bù.

**gong** (nhiều partial không hòa âm):

| Tỉ lệ | 1,00 | 1,52 | 2,10 | 2,66 | 3,24 | 3,90 | 4,47 | 5,20 | 6,01 | 6,90 | 7,70 | 8,90 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Biên độ | 1,0 | 0,7 | 0,6 | 0,55 | 0,5 | 0,45 | 0,4 | 0,35 | 0,3 | 0,25 | 0,2 | 0,15 |
| T60 (s) | 28 | 24 | 20 | 18 | 16 | 14 | 12 | 10 | 9 | 8 | 7 | 6 |
| beatHz | 0,4 | 0 | 0,9 | 0 | 1,3 | 0 | 0 | 1,8 | 0 | 0 | 0 | 0 |

- Pan mỗi partial rng ±0,4.
- "Bùng": SVF lowpass q 0,8 trên L và R: cutoff = 300 × 20^(min(t / 2,5; 1)) Hz (300 Hz lên 6 kHz trong 2,5 giây), sau đó giảm hàm mũ về 1 000 Hz với hằng số 8 giây. Tính cutoff mỗi 32 mẫu. Lần gõ mới chạy lại đường cong từ max(cutoff hiện tại × 0,5; 300).
- Ánh kim: WhiteNoise → bandpass 3 000 Hz Q 1,5 × (cutoff hiện tại / 6 000), mức 0,04.
- Tiếng dùi: BrownNoise × ExpDecay(attack 3 ms, decay 60 ms) → lowpass 300 Hz, mức 0,3.

**Chung**

- Khi `PartialBank.activeCount` trên 40 lúc gõ mới, velocity nhân 0,8 để tránh cộng dồn vượt trần.
- `kGain` khởi đầu (theo RMS hoạt động): singing_bowl 0,45; temple 0,5; gong 0,35.

### 6. Bộ nhớ cấp phát sẵn

PartialBank capacity 64 (mỗi lần gõ tối đa 12 partial, gấp đôi khi có beat; chồng tối đa 3 lần gõ); 3 giọng tiếng dùi; gong thêm 2 SVF; bảng partial 3 variant chép vào con trỏ trong init.

### 7. Ngân sách CPU

Số dao động đang chạy: singing_bowl khoảng 18, temple khoảng 26, gong khoảng 32. Nếu PartialBank dùng dao động đệ quy (khoảng 1,5 ns mỗi dao động mỗi mẫu) thì 60 giây mất 0,06 đến 0,14 giây. Nếu vượt 0,15 giây: giảm T60 các partial từ thứ 4 trở đi 30%.

### 8. Test riêng

| Test | Ngưỡng |
|---|---|
| RMS hoạt động (180 s) | −20 ± 1,5 dBFS (đợt 6; đặc tả đầu ± 2) |
| Số lần gõ (600 s) | 600 / interval ± 15% (đợt 6: singing_bowl 16 → 37,5; temple 19,5 → 30,8; gong 16 → 37,5) |
| Nhịp không đều | hệ số biến thiên khoảng gõ 0,08–0,15 (phân bố đều ±20% cho khoảng 0,115) |
| Cao độ | phổ trung bình 10 giây đầu có đỉnh trong ±1% quanh rootHz (temple: quanh rootHz hoặc 0,5 × rootHz) |
| Phách singing_bowl | đường bao của dải ±3 Hz quanh rootHz dao động ở 0,4–1,0 Hz |
| Ngân temple | interval 120, mức ở giây thứ 20 sau gõ vẫn trên −60 dBFS |
| Bùng gong | trọng tâm phổ ở 2 giây sau gõ cao hơn ở 0,1 giây ít nhất 40% |
| Đổi rootHz khi đang ngân | không bụp; lần gõ sau có đỉnh ở cao độ mới ± 1% |
| Không lặp, xác định, reset | theo Test chung |
| Hiệu năng | dưới 0,15 s |

### 9. Lỗi hay gặp

- Partial bắt đầu ở pha cos gây click: phải pha sin 0 hoặc có attack 2 ms.
- Phách quá nhanh nghe như rung: beatHz tối đa 3 Hz.
- Đổi rootHz làm trượt cao độ của lần đang ngân: chỉ áp dụng từ lần gõ sau.
- Nhiều lần gõ chồng nhau vượt trần: hạ velocity khi bank còn nhiều partial.

---

## 2. ChimesEngine

### 1. Âm dùng engine này

| id | Tên | variant | params |
|---|---|---|---|
| wind_chimes | Chuông gió | metal | wind 0,4; rootHz 520 |
| bamboo_chimes | Chuông tre | bamboo | wind 0,4; rootHz 330 |

### 2. Mô tả nghe

- metal: chuông gió kim loại treo hiên: các ống ngân trong "leng keng", chồng lên nhau thành hợp âm ngũ cung dễ chịu. Gió mạnh thì nhiều ống va liên tiếp; gió nhẹ thì thỉnh thoảng một tiếng.
- bamboo: ống tre gõ vào nhau "lốc cốc", ấm, gỗ, tắt nhanh, hay va thành chuỗi 2–4 tiếng.
- Không được có: nốt nghịch tai ngoài ngũ cung; nhịp đều; các ống va cùng một lúc như hợp âm bấm sẵn; tiếng chói gắt.

### 3. Sơ đồ tín hiệu

```
gió w ─► PoissonClock (tốc độ va) ─► chọn ống ─► chuỗi va (0–3 tiếng tiếp, ống lân cận, cách 60–250 ms)
mỗi tiếng va: metal ─► PartialBank × 4 partial; bamboo ─► PartialBank × 2 partial + tiếng gõ ồn ngắn
─► pan theo vị trí ống ─► FDNReverb nhỏ ─► × kGain ─► trần mềm
```

### 4. Tham số

| Khóa | Phạm vi | Ánh xạ | Làm mượt |
|---|---|---|---|
| wind | 0…1 | tốc độ va = 0,2 + 3,0 × wind² lần/giây (0,4 → 0,68); velocity = rng.range(0,3; 1,0) × (0,5 + 0,5 × wind); xác suất kéo theo chuỗi = 0,3 + 0,4 × wind | 1 s |
| rootHz | 200–1 200 Hz | tần số ống k = rootHz × 2^(bậc_k / 12); metal 6 ống bậc [0; 2; 4; 7; 9; 12]; bamboo 5 ống bậc [0; 2; 4; 7; 9] | Áp dụng từ lần va kế |

### 5. Thuật toán

1. Tốc độ va theo bảng. Khi PoissonClock kích (`debugEventCount` tăng, chỉ đếm va chính): chọn ống ngẫu nhiên đều, đánh với velocity. Với xác suất chuỗi, thêm n = 1 + floor(rng.uniform() × 3) tiếng tiếp theo, mỗi tiếng sau rng.range(60; 250) ms, sang ống lân cận (±1 hoặc ±2, phản xạ ở biên), velocity × 0,7.
2. **metal**: mỗi tiếng va thêm 4 partial theo tỉ lệ dầm tự do hai đầu 1; 2,756; 5,404; 8,933; biên độ 1; 0,5; 0,25; 0,12 × velocity; T60 = [6; 3; 1,5; 0,8] × (520 / f)^0,5 giây (ống cao tắt nhanh hơn); beatHz 0; pan cố định của ống, trải đều từ −0,5 tới 0,5 theo thứ tự ống.
3. **bamboo**: 2 partial tỉ lệ 1 và 2,5, biên độ 1 và 0,3 × velocity, T60 = rng.range(0,3; 0,8) giây và 0,2 giây; cộng tiếng gõ WhiteNoise × ExpDecay(0,2 ms; 5 ms) → bandpass 2 × f Q 3, mức 0,3 × velocity.
4. Vang: FDNReverb size 0,35, decayS 1,2, damping 0,4; mix 0,15 (metal), 0,08 (bamboo).
5. Bỏ partial vượt 0,45 × sampleRate (ví dụ rootHz 1 200 × 2 × 8,933).
6. `kGain` khởi đầu (theo RMS hoạt động): metal 0,9; bamboo 1,3.

### 6. Bộ nhớ cấp phát sẵn

PartialBank capacity 48; 6 giọng tiếng gõ (bamboo); hàng chờ chuỗi va 8 ô; FDNReverb; bộ đệm gỡ lỗi 512 sự kiện.

### 7. Ngân sách CPU

Dưới 0,05 giây cho 60 giây.

### 8. Test riêng

| Test | Ngưỡng |
|---|---|
| RMS hoạt động | −20 ± 2 dBFS |
| Mật độ va chính (120 s) | wind 0,4 → 0,68 ± 20% lần/giây; wind 1 → 3,2 ± 15% |
| Thang âm | mọi đỉnh phổ chính đo 50 ms sau mỗi tiếng va nằm trong ±1,5% quanh tần số một ống |
| Chuỗi va | không có hai tiếng va nào cách nhau dưới 60 ms |
| Tắt nhanh (bamboo) | 1 giây sau một tiếng va, năng lượng thấp hơn đỉnh ít nhất 40 dB |
| Không lặp, xác định, reset, không bụp | theo Test chung (đổi wind; rootHz áp dụng từ lần kế) |

### 9. Lỗi hay gặp

- Nhiều ống va cùng mẫu tạo hợp âm cứng: các tiếng trong chuỗi luôn cách nhau ít nhất 60 ms.
- Ống cao chói: biên độ partial 8,933 nhỏ và T60 ngắn.
- rootHz cao làm partial vượt Nyquist: bỏ partial đó.

---

## 3. DroneEngine

### 1. Âm dùng engine này

| id | Tên | variant | params |
|---|---|---|---|
| om_drone | Âm Om | om | rootHz 136,1; movement 0,3 |
| warm_pad | Nền ấm | warm | rootHz 110; movement 0,4 |
| space_pad | Không gian | space | rootHz 98; movement 0,6 |
| deep_drone | Trầm vũ trụ | deep | rootHz 55; movement 0,2 |

### 2. Mô tả nghe

- om: một âm "ôm…" liên tục như nhiều người tụng, chậm chuyển giữa "o" mở và "m" ngậm; ấm, không chói.
- warm: hợp âm trưởng êm, dày, như đàn dây nền trong phim; sáng tối chậm theo chuyển động.
- space: rộng, vang, xa; thỉnh thoảng có âm cao lấp lánh hiện ra rồi tan.
- deep: một nốt rất trầm, tròn, rung nhẹ; trên loa điện thoại nghe nhỏ, hợp với tai nghe.
- Không được có: phách nhanh trên 2 Hz nghe "rung rung"; méo rè; chuyển động đều như dao động máy; bụp khi đổi rootHz.

### 3. Sơ đồ tín hiệu

```
om:    8 SineOsc họa âm (biên độ 1/n) ─► 2 Biquad peak formant (chuyển O ↔ M chậm) + sub 0,5 × rootHz + hơi thở (Pink ─► BP 500 Hz)
       ─► L trực tiếp, R qua DelayLine 11 ms ± 0,5 ms (SineLFO 0,1 Hz) ───────────────────────────────────────────────┐
warm:  4 nốt [1; 1,5; 2; 2,5] × 2 giọng ±4 cent; giọng = SoftClip(drive × sin φ) + 0,3 sin 2φ ─► SVF lowpass theo m(t) ─┤
space: 3 nốt [1; 1,5; 2] × 2 giọng + 3 partial lấp lánh (×4; ×6; ×8) ─► FDNReverb lớn ──────────────────────────────────┤─► × kGain ─► trần mềm
deep:  sine rootHz + 0,5 × rootHz + họa âm 2, 3 rất nhỏ ─► LP 300 Hz ───────────────────────────────────────────────────┘
```

### 4. Tham số

| Khóa | Phạm vi | Ánh xạ | Làm mượt |
|---|---|---|---|
| rootHz | 40–400 Hz | tần số gốc; trượt theo log tần số, pha liên tục | 300 ms |
| movement | 0…1 | om: chu kỳ O ↔ M = 16 − 10 × movement giây; độ sâu formant d = 0,2 + 0,8 × movement; m(t) = 0,5 + d × (RandomWalk − 0,5). warm, space: m(t) = 0,5 + movement × (RandomWalk − 0,5); cutoff SVF = rootHz × (4 + 20 × m(t)), tối đa 0,4 × sampleRate. space: biên độ partial lấp lánh tối đa 0,15 × movement. deep: biên độ × (1 + 0,05 × movement × (RandomWalk − 0,5)) | 1 s |

RandomWalk của om dùng minPeriodS = 0,6 × chu kỳ, maxPeriodS = 1,4 × chu kỳ; của warm, space dùng 6–20 giây; của deep 8–20 giây.

### 5. Thuật toán

**om**

1. Nguồn mono: 8 SineOsc ở n × rootHz (n = 1…8), biên độ 1/n.
2. Formant: m(t) từ 0 ("m") tới 1 ("o"). Chế độ "o": peak 450 Hz Q 4 +12 dB và peak 800 Hz Q 5 +8 dB. Chế độ "m": peak 250 Hz Q 3 +10 dB và peak 1 000 Hz Q 2 −10 dB. Nội suy tần số, Q, gain tuyến tính theo m; tính hệ số hai Biquad mỗi 32 mẫu.
3. Sub: SineOsc 0,5 × rootHz, biên độ 0,35.
4. Hơi thở: PinkNoise → bandpass 500 Hz Q 0,7, mức 0,02 × (0,5 + 0,5 × m).
5. Stereo: L là tín hiệu trực tiếp; R đọc DelayLine trễ 11 ms ± 0,5 ms (SineLFO 0,1 Hz) để rộng mà không phải chạy bộ dao động thứ hai.

**warm**

6. Bốn nốt tỉ lệ [1; 1,5; 2; 2,5] (gốc, quãng năm, quãng tám, quãng mười trưởng), biên độ [1; 0,7; 0,6; 0,4]. Mỗi nốt hai giọng lệch −4 và +4 cent, biên độ giọng 1 và 0,65 (không bằng nhau để phách nông). Phách cao nhất ở nốt 2,5 × 110 Hz ≈ 1,3 Hz.
7. Mỗi giọng: y = SoftClip.process(drive × sin φ) + 0,3 × sin 2φ, với drive = 1,8 × min(1; 200 / f) (tránh họa âm vượt Nyquist ở nốt cao). sin 2φ lấy từ một SineOsc chạy gấp đôi tần số.
8. Giọng −4 cent pan −0,3, giọng +4 cent pan +0,3.
9. SVF lowpass q 0,7 trên L và R, cutoff theo bảng.

**space**

10. Như warm với ba nốt [1; 1,5; 2], drive 1,3.
11. Ba partial lấp lánh: SineOsc ở 4, 6, 8 × rootHz; biên độ mỗi cái = 0,15 × movement × RandomWalk(min 6; max 18 s)² (hiện ra rồi tan).
12. FDNReverb size 0,95, decayS 8, damping 0,3, mix 0,55.

**deep**

13. SineOsc rootHz (biên độ 1,0) + 0,5 × rootHz (0,5) + 2 × rootHz (0,12) + 3 × rootHz (0,05); nhân dao động biên độ theo bảng; Biquad lowpass 300 Hz.

**Chung**

14. Đổi rootHz: Smoother chạy trên log2 tần số; mỗi 32 mẫu gọi `setFrequency` cho mọi SineOsc theo tỉ lệ; không bao giờ đặt lại pha.
15. `kGain` khởi đầu: om 0,35; warm 0,25; space 0,3; deep 0,3.

### 6. Bộ nhớ cấp phát sẵn

om: 9 SineOsc, 2 Biquad, DelayLine 0,02 × sampleRate. warm: 16 SineOsc, 2 SVF. space: 15 SineOsc, 2 SVF, FDNReverb. deep: 4 SineOsc, 2 Biquad.

### 7. Ngân sách CPU

Phụ thuộc tốc độ SineOsc. Nếu SineOsc khoảng 2 ns mỗi mẫu: om khoảng 0,06 giây; warm khoảng 0,11 giây (16 sine cộng 8 SoftClip); space khoảng 0,12 giây (gồm FDNReverb); deep dưới 0,03 giây. Nếu SineOsc dùng `sin()` của thư viện (5–10 ns), warm và space vượt 0,15 giây (xem đề xuất).

### 8. Test riêng

| Test | Ngưỡng |
|---|---|
| RMS (60 s) | −20 ± 1,5 dBFS |
| Cao độ | đỉnh phổ rõ thấp nhất trong ±0,5% quanh rootHz; deep: quanh rootHz hoặc 0,5 × rootHz trong ±1% |
| Không rung rung | độ sâu điều biến biên độ của kênh L trong dải 1–4 Hz không quá 12% |
| Chuyển động | độ lệch chuẩn tương đối của trọng tâm phổ 500 ms: movement 0 → dưới 8%; movement 1 → trên 15% (om, warm, space) |
| Không chu kỳ | tự tương quan đường bao và trọng tâm phổ 500 ms ở độ trễ 5–60 s dưới 0,7 |
| Đổi rootHz 110 → 220 | không bụp (Test chung); sau 1 s cao độ trong ±0,5% quanh 220 Hz |
| Không aliasing | năng lượng trên 0,45 × sampleRate dưới −80 dBFS |
| Xác định, reset | theo Test chung |

### 9. Lỗi hay gặp

- Detune nhiều làm phách nhanh: giữ ±4 cent, kiểm phách ở nốt cao nhất dưới 2 Hz.
- Đổi rootHz bằng cách đặt lại pha gây bụp: chỉ đổi tần số, pha liên tục.
- drive của SoftClip cao tạo họa âm vượt Nyquist ở nốt cao: giới hạn drive theo tần số như bước 7.
- Formant chuyển nhanh nghe như "wa-wa" điện tử: chu kỳ tối thiểu 6 giây.

---

## 4. PluckEngine

### 1. Âm dùng engine này

| id | Tên | variant | params |
|---|---|---|---|
| tanpura | Tanpura | tanpura | rootHz 130,8; tempo 0,5 |
| kalimba | Kalimba ngẫu hứng | kalimba | rootHz 261,6; tempo 0,35 |
| music_box | Hộp nhạc | music_box | rootHz 523,3; tempo 0,3 |

### 2. Mô tả nghe

- tanpura: bốn dây gảy lần lượt "Pa – Sa – Sa – Sa trầm", ngân chồng lên nhau thành một nền liên tục; có tiếng rè vo ve đặc trưng (jawari) khi dây vừa gảy rồi nhạt dần; nhịp đều mà mềm như người gảy.
- kalimba: những nốt "tinh tang" trong, tắt nhanh; giai điệu ngẫu hứng đi từng bước nhỏ trong ngũ cung; có khoảng nghỉ như người chơi thả lỏng; đôi khi hai nốt cùng lúc.
- music_box: hộp nhạc lên dây cót: nốt cao, trong, ngân ngắn, chậm rãi, nhịp hơi co giãn, cuối câu chậm lại; thỉnh thoảng rải ba nốt.
- Không được có: nốt ngoài thang; nhịp đều tuyệt đối như máy (kalimba, music_box); bụp khi gảy (tanpura); câu nhạc lặp lại y hệt.

### 3. Sơ đồ tín hiệu

```
tanpura:   chu kỳ T ─► 4 lần gảy ─► 8 KarplusStrong (2 bộ mỗi dây, luân phiên)
           ─► jawari từng dây (HP 800 Hz ─► SoftClip(6 × bao) ─► LP 6 kHz, trộn 0,2) ─► pan ─► FDNReverb nhẹ ─┐
kalimba:   bộ sinh giai điệu (bước ngũ cung, nhịp, nghỉ, hai nốt) ─► PartialBank (1; 3,9; 8,2) + tiếng chạm ─► FDNReverb ─┤─► × kGain ─► trần mềm
music_box: bộ sinh giai điệu (rubato, rải hợp âm, nốt trầm mỗi 4 phách) ─► PartialBank (1; 2; 4,2; 5,4) ─► FDNReverb ───┘
```

### 4. Tham số

| Khóa | Phạm vi | Ánh xạ | Làm mượt |
|---|---|---|---|
| rootHz | 60–1 000 Hz | tanpura: Sa = rootHz, Pa = 0,75 × rootHz, Sa trầm = 0,5 × rootHz. kalimba, music_box: nốt = rootHz × 2^(bậc / 12), bậc ngũ cung qua hai quãng tám [0; 2; 4; 7; 9; 12; 14; 16; 19; 21] | Áp dụng từ lần gảy hoặc nốt kế |
| tempo | 0…1 | tanpura: T = 6,5 − 4 × tempo giây (0,5 → 4,5 s); kalimba: nhịp = 0,8 + 2,4 × tempo phách/giây; music_box: 0,6 + 1,8 × tempo phách/giây | Áp dụng từ chu kỳ hoặc nốt kế |

### 5. Thuật toán

**tanpura**

1. Mỗi chu kỳ T gảy bốn lần: Pa ở 0, Sa ở 0,22 T, Sa ở 0,44 T, Sa trầm ở 0,66 T; mỗi thời điểm lệch rng.range(−0,03; 0,03) × T. `debugEventCount` tăng mỗi lần gảy.
2. Mỗi dây có hai KarplusStrong dùng luân phiên: lần gảy mới dùng bộ đang rảnh để bộ cũ tiếp tục ngân, tránh cắt đuôi. `pluck(frequencyHz: f, brightness: 0,55, decayS: 7 (Sa trầm 9), amplitude: rng.range(0,85; 1,0), rng: &rng)`.
3. Jawari từng dây: e = bao biên độ (OnePole lowpass 20 Hz trên trị tuyệt đối của tín hiệu dây); j = lowpass 6 kHz của SoftClip.process(6 × e × highpass 800 Hz của tín hiệu dây); đầu ra = x + 0,2 × j. Dây vừa gảy (e lớn) rè nhiều, khi tắt dần rè giảm.
4. Pan: Pa −0,3; hai dây Sa 0 và +0,15; Sa trầm +0,3.
5. FDNReverb size 0,4, decayS 1,5, mix 0,15.

**kalimba**

6. Giai điệu: chỉ số bậc i từ 0 đến 9, bắt đầu ở 2. Mỗi nốt bước Δ thuộc {−2; −1; +1; +2} với xác suất {0,15; 0,35; 0,35; 0,15}, phản xạ ở biên; 10% giữ nguyên nốt; 15% nốt kèm nốt thứ hai ở bậc i − 2 hoặc i + 3 (trong biên). `debugEventCount` tăng mỗi nốt chính.
7. Nhịp: độ dài nốt = (1 / nhịp) × hệ số chọn từ {1; 1; 1; 2; 0,5}; một câu dài 4–8 nốt rồi nghỉ rng.range(1,5; 4) giây; mỗi nốt lệch thời điểm ±12 ms.
8. Tiếng tine: thêm 3 partial tỉ lệ 1; 3,9; 8,2, biên độ 1; 0,18; 0,06 × velocity (velocity rng.range(0,5; 1)); T60 = [2,5; 0,4; 0,15] × (261,6 / f)^0,3 giây; pan theo cao độ từ −0,4 (thấp) tới +0,4 (cao). Tiếng chạm: WhiteNoise × ExpDecay(0,1 ms; 3 ms) → bandpass 3 kHz, mức 0,05.
9. FDNReverb size 0,4, decayS 1,2, mix 0,18.

**music_box**

10. Như kalimba nhưng: bậc bắt đầu ở 4; 25% nốt thay bằng rải hợp âm 3 nốt bậc [i; i + 2; i + 4] cách nhau nửa phách; partial 1; 2; 4,2; 5,4 biên độ 1; 0,3; 0,15; 0,1; T60 [1,8; 0,9; 0,5; 0,35] giây.
11. Rubato: độ dài mỗi nốt nhân rng.range(0,92; 1,08); hai nốt cuối câu nhân 1,3.
12. Mỗi 4 phách thêm một nốt trầm (bậc 0 hoặc 7, hạ một quãng tám), biên độ 0,35.
13. FDNReverb size 0,3, decayS 0,9, mix 0,12.

**Chung**

14. Bỏ partial vượt 0,45 × sampleRate (ví dụ rootHz 1 000 × 2^(21/12) × 8,2).
15. `kGain` khởi đầu: tanpura 0,6 (theo RMS thường vì liên tục); kalimba 1,4 và music_box 1,6 (theo RMS hoạt động).

### 6. Bộ nhớ cấp phát sẵn

tanpura: 8 KarplusStrong với maxDelaySamples = ceil(sampleRate / 25) + 4; 8 bộ jawari (OnePole, 2 Biquad); FDNReverb. kalimba, music_box: PartialBank capacity 48, 4 giọng tiếng chạm, hàng chờ 16 nốt (rải hợp âm, nốt thứ hai), bộ đệm gỡ lỗi 512 sự kiện, FDNReverb.

### 7. Ngân sách CPU

tanpura 8 KarplusStrong cộng 8 jawari: khoảng 0,06 đến 0,09 giây cho 60 giây. kalimba, music_box: dưới 0,05 giây.

### 8. Test riêng

| Test | Ngưỡng |
|---|---|
| Mức | tanpura RMS −20 ± 1,5 dBFS; kalimba, music_box RMS hoạt động −20 ± 2 dBFS |
| tanpura nhịp | số lần gảy trong 90 s ở tempo 0,5 = 80 ± 5% |
| tanpura cao độ | phổ trung bình có đỉnh trong ±1% quanh 0,5; 0,75 và 1 × rootHz |
| Thang âm | mọi nốt trong bộ đệm gỡ lỗi là bậc ngũ cung hợp lệ |
| Mật độ nốt chính (120 s, gồm nghỉ) | kalimba tempo 0,35: 0,6–1,6 nốt/giây; music_box tempo 0,3: 0,5–1,3 nốt/giây |
| Bước nhảy giai điệu | mọi bước giữa hai nốt chính liên tiếp tối đa 2 bậc |
| Không lặp | trong 512 nốt không có đoạn 16 nốt (bậc và độ dài làm tròn 10 ms) lặp y hệt |
| Không click khi gảy | Test chung mục 7 |
| Xác định, reset, không bụp | theo Test chung |

### 9. Lỗi hay gặp

- Gọi `pluck` trên dây đang ngân cắt đuôi gây bụp: luân phiên hai bộ mỗi dây.
- Jawari mạnh quá nghe như loa rè: trộn 0,2 và chỉ phụ thuộc bao biên độ.
- Giai điệu nhảy xa nghe vô nghĩa: bước tối đa ±2 bậc.
- Nốt cao vượt Nyquist: bỏ partial vượt ngưỡng.

---

## 5. ToneEngine

### 1. Âm dùng engine này

| id | Tên | variant | params |
|---|---|---|---|
| pure_tone | Âm đơn tần | pure | carrierHz 432 (beatHz ẩn) |
| binaural_delta | Binaural Delta 2 Hz | binaural | carrierHz 200; beatHz 2 |
| binaural_theta | Binaural Theta 6 Hz | binaural | carrierHz 200; beatHz 6 |
| binaural_alpha | Binaural Alpha 10 Hz | binaural | carrierHz 200; beatHz 10 |
| binaural_beta | Binaural Beta 18 Hz | binaural | carrierHz 200; beatHz 18 |
| binaural_gamma | Binaural Gamma 40 Hz | binaural | carrierHz 200; beatHz 40 |
| isochronic_alpha | Isochronic Alpha 10 Hz | isochronic | carrierHz 220; beatHz 10 |
| solfeggio_174 | Solfeggio 174 Hz | pure | carrierHz 174 (beatHz ẩn) |
| solfeggio_285 | Solfeggio 285 Hz | pure | carrierHz 285 |
| solfeggio_396 | Solfeggio 396 Hz | pure | carrierHz 396 |
| solfeggio_417 | Solfeggio 417 Hz | pure | carrierHz 417 |
| solfeggio_528 | Solfeggio 528 Hz | pure | carrierHz 528 |
| solfeggio_639 | Solfeggio 639 Hz | pure | carrierHz 639 |
| solfeggio_741 | Solfeggio 741 Hz | pure | carrierHz 741 |
| solfeggio_852 | Solfeggio 852 Hz | pure | carrierHz 852 |
| solfeggio_963 | Solfeggio 963 Hz | pure | carrierHz 963 |

### 2. Mô tả nghe

- pure: một âm tinh khiết, đứng yên, không rung, không méo.
- binaural: mỗi tai một âm gần giống nhau. Đeo tai nghe sẽ cảm thấy nhịp "ù… ù…" ở giữa đầu với tần số beatHz; nghe loa ngoài thì gần như một âm.
- isochronic: một âm bật tắt đều beatHz lần mỗi giây, mép mềm, không lách tách; nghe được bằng loa.
- Không được có: click khi bắt đầu, khi đổi tần số; trôi cao độ sau thời gian dài; méo hài; tiếng rít khi carrier cao.

### 3. Sơ đồ tín hiệu

```
pure:       pha Double φ (carrier) ─► sin ─► × A ─► L = R
binaural:   φL (carrier − beat/2), φR (carrier + beat/2) ─► sin ─► × A ─► L, R
isochronic: φ (carrier) ─► sin ─► × cổng raised-cosine (beatHz, bật 40%, mép 10%) ─► × A × bù RMS ─► L = R
mọi variant: fade-in 20 ms lần render đầu sau init hoặc reset; giảm mức ở carrier trên 12 kHz
```

### 4. Tham số

| Khóa | Phạm vi | Ánh xạ | Làm mượt |
|---|---|---|---|
| carrierHz | 20–20 000 Hz | tần số sóng mang | 50 ms, trên log tần số |
| beatHz | 0,5–40 Hz | binaural: fL = carrier − beat/2, fR = carrier + beat/2; isochronic: tần số cổng; pure: bỏ qua | 50 ms |

### 5. Thuật toán

1. Bộ dao động tự viết trong file (pha `Double`, hàm `sin` của Double), không dùng SineOsc: cần độ chính xác cao và méo dưới −100 dB. Mỗi mẫu φ += 2π × f / sampleRate; khi φ vượt 2π thì trừ 2π, không bao giờ đặt lại.
2. Làm mượt tần số: log2 f tiến về log2 f_đích theo Smoother 50 ms; tính f mỗi 8 mẫu.
3. Biên độ A cho RMS −26 dBFS: A = 10^(−26/20) × √2 ≈ 0,0709. Áp dụng cho pure và từng kênh của binaural.
4. Isochronic: pha cổng θ tăng beatHz / sampleRate mỗi mẫu, quay vòng trong [0; 1). Cổng g(θ): lên raised-cosine từ 0 tới 1 khi θ trong [0; 0,1); bằng 1 khi θ trong [0,1; 0,4); xuống raised-cosine khi θ trong [0,4; 0,5); bằng 0 khi θ từ 0,5 trở lên. Trung bình g² = 0,3 + 2 × 0,1 × 0,375 = 0,375, nên nhân bù 1 / √0,375 ≈ 1,633 để RMS vẫn −26 dBFS (đỉnh khi đó khoảng −18,7 dBFS).
5. Fade-in raised-cosine 20 ms ở lần render đầu tiên sau init hoặc reset. Dừng và gỡ lớp do LayerChain lo.
6. Carrier trên 12 kHz: hạ thêm mức tuyến tính theo log tần số, từ 0 dB ở 12 kHz tới −6 dB ở 20 kHz.
7. `kGain` = 1 vì A đã chuẩn; vẫn qua trần mềm.

### 6. Bộ nhớ cấp phát sẵn

Vài biến Double; không có bể giọng.

### 7. Ngân sách CPU

Dưới 0,01 giây cho 60 giây (hai `sin` Double mỗi mẫu).

### 8. Test riêng

| Test | Ngưỡng |
|---|---|
| RMS | pure, binaural −26 ± 0,3 dBFS mỗi kênh; isochronic −26 ± 0,5 dBFS |
| Đỉnh | ≤ −1 dBFS (thực tế dưới −17 dBFS) |
| Tần số | FFT 8 s có zero-padding: đỉnh ở carrierHz ± 0,05 Hz; binaural: L ở carrier − beat/2, R ở carrier + beat/2, cùng sai số |
| Ổn định dài hạn (test chậm, chạy riêng) | render 1 giờ, tần số đo ở phút cuối vẫn trong ± 0,05 Hz |
| Isochronic | đường bao có chu kỳ 1 / beatHz ± 1%; phần bật (g trên 0,5) chiếm 40% ± 2% chu kỳ |
| Méo | họa âm 2–5 thấp hơn cơ bản ít nhất 80 dB |
| Đổi tham số | carrierHz 432 → 528 và beatHz 10 → 40: không bụp (Test chung); sau 300 ms tần số đạt đích ± 0,5 Hz |
| Bắt đầu | 20 ms đầu không có bước nhảy mẫu trên 0,01 |
| Xác định, reset | theo Test chung; không áp dụng test không lặp |

### 9. Lỗi hay gặp

- Pha Float tích lũy sai sau vài phút làm trôi cao độ: dùng Double.
- Tính pha theo thời gian φ = 2πft khi đổi tần số gây nhảy pha: luôn cộng dồn.
- Cổng vuông ở isochronic gây lách tách: mép raised-cosine là bắt buộc.
- Binaural mất tác dụng nếu pan của LayerChain trộn L với R: xem đề xuất 4.

---

## 6. BellVoice

### 1. Dùng ở đâu

Không phải âm trong catalog. NoizeAudio dùng BellVoice cho BellNode (đi thẳng ra mainMixer, không qua EQ): chuông thiền, chuông Pomodoro (`BellKind`) và âm báo bài thở (`CueSound`). Engine lấy sự kiện từ `EventQueue` trên luồng render rồi gọi `strike` hoặc `cue`.

| Mã | strike(kind:) | cue(_:) |
|---|---|---|
| 0 | singing_bowl, rootHz 165 (đợt 5; trước 220) | breatheIn |
| 1 | temple_bell, rootHz 82 | breatheOut |
| 2 | gong, rootHz 70 | hold |
| 3 | chime (Pomodoro) | tick |

### 2. Mô tả nghe

- Ba chuông đầu nghe giống BellEngine ở các variant tương ứng.
- chime: "đinh – đong" hai nốt trong, 1 046,5 Hz rồi 784 Hz sau 140 ms, ngân 2–3 giây, dịu; dùng báo chuyển pha Pomodoro.
- breatheIn: âm "u" mềm trượt lên từ 220 tới 330 Hz trong 1,2 giây. breatheOut: trượt xuống từ 330 tới 220 Hz. hold: tiếng "ting" nhỏ 660 Hz. tick: tiếng "tạch" mềm, rất nhỏ.
- Không được có: click; âm báo to hơn mix làm giật mình; nhiều tiếng chồng nhau bị méo.

### 3. Sơ đồ tín hiệu

```
strike(kind, velocity) ─► BellRecipe.strike (dùng chung với BellEngine) ─► PartialBank (capacity 128) ─┐
                           gong: SVF "bùng" dùng chung cho mọi gong đang ngân                           │
cue(n) ─► 2 giọng sine trượt (breatheIn, breatheOut) │ hold ─► PartialBank │ tick ─► ồn ngắn + blip ──┤
─► trần mềm trên phần âm của BellVoice ─► CỘNG vào left, right                                        ┘
```

### 4. Tham số

Không có `setParameter`. Thông số đi qua lời gọi:

| Lời gọi | Ý nghĩa |
|---|---|
| `strike(kind:velocity:)` | kind 0…3; velocity 0…1 nhân biên độ mọi partial |
| `cue(_:)` | 0…3 như bảng mục 1 |

Mức tuyệt đối ở velocity 1: chuông đỉnh khoảng −6 dBFS, RMS 2 giây đầu khoảng −18 dBFS; chime đỉnh −10 dBFS; breatheIn, breatheOut đỉnh −16 dBFS; hold −18 dBFS; tick −24 dBFS. noize-engine quyết định có nhân thêm âm lượng tổng hay không (xem 03-AM-THANH.md).

### 5. Thuật toán

1. `strike` kind 0–2: gọi `BellRecipe.strike` với rootHz cố định trong bảng mục 1 và velocity truyền vào; tiếng dùi như BellEngine. Gong giữ một SVF "bùng" dùng chung; gong mới chạy lại đường cong.
2. `strike` kind 3 (chime): nốt 1 = 1 046,5 Hz ngay lập tức; nốt 2 = 784 Hz sau 140 ms (hàng chờ nội bộ theo bộ đếm mẫu). Mỗi nốt 4 partial dầm tự do: tỉ lệ 1; 2,756; 5,404; 8,933 (bỏ nếu vượt 0,45 × sampleRate), biên độ 1; 0,4; 0,15; 0,05, T60 2,5; 1,2; 0,6; 0,3 giây.
3. breatheIn và breatheOut: một giọng SineOsc, tần số trượt theo hàm mũ từ f1 tới f2 trong 1,2 giây (cập nhật mỗi 8 mẫu), cộng 0,25 × sine quãng tám để ấm; bao hình lên raised-cosine 0,25 giây, giữ, xuống raised-cosine 0,35 giây, tổng 1,2 giây. Hai giọng luân phiên để cue mới không cắt cue cũ.
4. hold: PartialBank thêm 3 partial 660 Hz × [1; 2,756; 5,404], biên độ [1; 0,35; 0,12] × 0,2, T60 [1,2; 0,6; 0,3] giây.
5. tick: WhiteNoise × ExpDecay(0,1 ms; 2 ms) → bandpass 2 500 Hz Q 1,2, mức 0,06; cộng SineOsc 1 800 Hz × ExpDecay(0,1 ms; 1 ms), mức 0,03.
6. `render(addingTo:)`: tính âm của BellVoice cho từng mẫu, qua trần mềm, rồi CỘNG vào `left[i]`, `right[i]` (không ghi đè).
7. `isSilent` = true khi `PartialBank.activeCount == 0`, hàng chờ chime rỗng và mọi giọng cue có bao hình dưới 1e-5. Engine dùng để bỏ qua render khi im.
8. `strike` và `cue` được gọi trên luồng render: không cấp phát, không khóa; mọi bảng và giọng cấp phát trong init.
9. Đa âm: 6 lần gõ chồng nhau có thể cần hơn 128 partial (gong 24 dao động mỗi lần); khi đầy, PartialBank thay partial yếu nhất. Chấp nhận được vì partial yếu nhất gần như không nghe.

### 6. Bộ nhớ cấp phát sẵn

PartialBank capacity 128; 2 giọng cue sine; 2 giọng tick; 1 SVF cho gong; hàng chờ nội bộ 4 nốt chime; bảng partial 4 loại chuông.

### 7. Ngân sách CPU

Khi im: gần 0 vì engine bỏ qua render theo `isSilent`. Khi ba chuông chồng nhau: khoảng 0,1 giây cho 60 giây.

### 8. Test riêng

| Test | Ngưỡng |
|---|---|
| Mức từng kind, velocity 1 | kind 0–2: đỉnh −6 ± 1,5 dBFS, RMS 2 s đầu −18 ± 2 dBFS; chime: đỉnh −10 ± 1,5 dBFS |
| Cao độ | như BellEngine với rootHz cố định; chime có đỉnh ở 1 046,5 và 784 Hz ± 1% |
| Cộng dồn | render vào bộ đệm đã có giá trị 0,1 ở mọi mẫu: kết quả = 0,1 + âm BellVoice (sai số dưới 1e-6) |
| breatheIn, breatheOut | tần số tức thời (đếm điểm cắt 0 trên cửa sổ 50 ms) đi từ 220 ± 5 tới 330 ± 5 Hz và tăng đơn điệu; breatheOut ngược lại |
| Không click | mọi strike và cue: bước nhảy mẫu tối đa 0,05 |
| Đa âm | 6 lần strike gong cách nhau 50 ms: không NaN, đỉnh ≤ −1 dBFS |
| isSilent | ngay sau strike singing_bowl là false; sau 60 s là true |
| Không cấp phát | gọi strike và cue 1 000 lần xen kẽ render trong test: bộ đếm cấp phát (malloc zone statistics hoặc Instruments Allocations) không tăng |

### 9. Lỗi hay gặp

- Tạo mảng partial mới mỗi lần strike là cấp phát trên luồng render: bảng chép sẵn vào con trỏ trong init.
- Chuông Pomodoro to hơn mix làm giật mình: chime giữ đỉnh −10 dBFS.
- `isSilent` sai khiến engine bỏ render sớm, cắt đuôi chuông: ngưỡng 1e-5 cho tổng biên độ.
- Ghi đè thay vì cộng vào bộ đệm làm mất âm khác trên BellNode: BellVoice luôn cộng.

---

## Đề xuất sửa hợp đồng — đã chốt

| # | Đề xuất | Quyết định |
|---|---|---|
| 1 | Ngữ nghĩa PartialBank | Nhận đúng như mục "Giả định về PartialBank"; 04-DSP đã sửa theo |
| 2 | SineOsc khoảng 2 ns/mẫu | Nhận, ghi trong API |
| 3 | ToneEngine tự viết bộ dao động pha Double | Nhận (khuyến nghị), không thêm `PrecisionSineOsc` |
| 4 | Pan của LayerChain là cân bằng | Nhận; ghi trong 03, chú thích LayerChain và test của noize-dsp |
| 5 | `pluckAdditive` | Không thêm; PluckEngine dùng hai bộ cho mỗi dây như đã viết |
| 6 | Hằng số có tên cho BellVoice | Nhận: `BellVoice.Kind.*`, `BellVoice.Cue.*` (stub và API đã có) |
| 7 | Hàm đo cho test | Nhận; thêm `SpectrumAnalyzer.peakFrequencyHz` (nội suy parabol) |
| 8 | `SoftClip.ceiling` | Nhận |
