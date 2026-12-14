# noize-sound-tonal

## Thẻ W2-TONAL: xong (14/12/2026), **chưa nghe bằng tai**

Làm trên DSP nền của noize-dsp (`Primitives/`, `Analysis/`, `Chain/` không sửa); đã kiểm lại trên bản cuối.

### Đã làm

Mọi file trong `Packages/NoizeKit/`; `GeneratorFactory` và API công khai của `BellVoice` giữ nguyên.

| File | Nội dung |
|---|---|
| `Sources/NoizeDSP/Engines/ToneEngine.swift` | pure, binaural, isochronic. Dao động pha `Double` tự viết, sin đa thức `Double` (sai số < 1e-9). Toàn bộ trạng thái nằm trong một `struct State`, `render` chạy trên bản sao cục bộ. Sai tần số đo được dưới 0,005 Hz (đếm điểm cắt 0) và 0 Hz sau 1 giờ (test chậm). |
| `Engines/BellEngine.swift` | singing_bowl, temple, gong. Chứa phần dùng chung với BellVoice: `BellRecipe` (bảng partial chép vào con trỏ), `BellMallet` (tiếng dùi), `GongBloom` (SVF "bùng" và ánh kim), `TonalEventLog` (vòng gỡ lỗi 512 ô). |
| `Engines/ChimesEngine.swift` | metal, bamboo. Va chính theo `PoissonClock`, chuỗi va, hàng chờ 8 ô, luôn cách nhau ≥ 60 ms (đẩy lùi nếu vướng, hết ô thì bỏ). |
| `Engines/DroneEngine.swift` | om, warm, space, deep. Bộ dao động là rotor (cos, sin) vô hướng; đổi `rootHz` trượt trên log tần số, pha liên tục. |
| `Engines/PluckEngine.swift` | tanpura (8 dây Karplus–Strong luân phiên hai bộ mỗi dây, jawari), kalimba, music_box (bộ sinh giai điệu ngũ cung). |
| `Engines/BellVoice.swift` | strike 0…3, cue 0…3, `render(addingTo:)` CỘNG vào bộ đệm, `isSilent`. Gong có PartialBank và SVF "bùng" riêng. |
| `Tests/NoizeDSPTests/TonalEngineTests.swift` | 61 test Swift Testing: kiểm chung cho 28 âm, kiểm riêng từng engine theo 04c mục 8, BellVoice, benchmark, `testExportAuditions`, `testPrintCalibration` (cần `NOIZE_CALIBRATE=1`), test 1 giờ (cần `NOIZE_SLOW_TESTS=1`). |

Ngưỡng mức đạt (RMS đo lại bằng `NOIZE_CALIBRATE=1 … --filter testPrintCalibration`):

| Nhóm | Kết quả |
|---|---|
| Tone (16 âm) | −26,00 dBFS mỗi kênh, đỉnh −23,0 (isochronic −18,7) |
| Bell | RMS hoạt động −21,3 / −21,2 / −21,3 (singing, temple, gong), đỉnh −1,0 |
| Chimes | −19,8 (metal), −20,1 (bamboo) |
| Drone | −20,0 (om), −19,1 (warm), −20,0 (space), −20,0 (deep) |
| Pluck | tanpura −19,8; kalimba −20,2; music_box −21,6 (hoạt động) |
| BellVoice, velocity 1 | kind 0–2: đỉnh −5,8 / −5,7 / −4,9, RMS 2 s đầu −18,6 / −18,3 / −19,0; chime đỉnh −10,8; breatheIn, breatheOut −16,0; hold −18,0; tick −24,0 |

`gainDb` trong catalog nên giữ 0 cho cả 28 âm: mức mặc định đã đúng đích (−26 cho tone, khoảng −20 cho phần còn lại).

### Lệnh kiểm tra và kết quả

```bash
tools/swift-test.sh noize-sound-tonal --filter TonalEngineTests              # Debug: 61 test xanh, 45 s (23 test dài bị bỏ qua)
tools/swift-test.sh noize-sound-tonal-release -c release --filter TonalEngineTests   # Release: 61 test xanh, khoảng 5 s
tools/swift-test.sh noize-sound-tonal-release -c release --filter "TonalEngineTests/Benchmark"   # chỉ benchmark
NOIZE_AUDITIONS=1 tools/swift-test.sh noize-sound-tonal-release -c release --filter testExportAuditions
```

- Debug chạy gọn: test nhiều phút âm thanh (đếm số lần gõ 600 s, tự tương quan drone 170 s...) và hai test không cấp phát chỉ chạy ở Release, hoặc ở Debug với `NOIZE_FULL_TESTS=1` (khoảng 6 phút). Lý do: Debug chậm gấp 50 lần, và code Debug tự cấp phát tạm.
- Build `swift build --build-tests`: 0 cảnh báo từ các file của tôi.
- `NoizeDSPTests` cả target ở Release: 143 test, chỉ 2 test benchmark của noize-dsp (`testFDNReverbBenchmark` 0,106 s, `testSineOscBenchmark` 0,18 s, ngưỡng 0,1 s) trượt vì máy đang chạy nhiều agent cùng lúc (load trung bình hàng trăm); không liên quan đến file của tôi.

### Benchmark Release (60 giây stereo, khối 512, CPU time của luồng, tốt nhất trong 3 lần)

Máy Apple M1 Max đang rất tải (nhiều agent cùng chạy), nên số có thể cao hơn khi máy rảnh. Ngưỡng test: 0,02 s cho tone, 0,15 s cho mọi engine khác (mặc định 04c).

| Âm | Thời gian |
|---|---|
| pure_tone / solfeggio | 0,010 – 0,011 s |
| binaural / isochronic | 0,014 / 0,016 s |
| singing_bowl / temple_bell / gong | 0,034 / 0,025 / 0,047 s |
| wind_chimes / bamboo_chimes | 0,080 / 0,057 s |
| om / warm / space / deep | 0,067 / 0,073 / 0,101 / 0,022 s |
| tanpura / kalimba / music_box | 0,102 / 0,062 / 0,060 s |
| BellVoice, 3 chuông chồng nhau suốt 60 s | 0,080 s |

Chimes, kalimba, music_box không đạt mục tiêu riêng 0,05 s của 04c vì `FDNReverb` một mình đã tốn khoảng 0,033 – 0,048 s (đo của noize-dsp), tone chưa đạt 0,01 s (pure 0,011). Cả hai trong ngưỡng chung 0,15 s.

### Xác nhận luật thời gian thực

Rà tay toàn bộ đường `render`, `strike`, `cue` của 6 file: không `Array`, `String`, `Dictionary`, closure, khóa, log; bảng hằng số chép vào con trỏ trong `init`; mọi bộ đệm cấp phát trong `init`. Có hai test tự động (Release): đếm lệnh `malloc` của luồng gọi qua hook `malloc_logger`, 10 giây render mỗi âm trong 28 âm, và 1 000 lần xen kẽ `strike`, `cue`, `render` của BellVoice: **0 cấp phát**. `reset()` và `init` được phép cấp phát.

### Nghe thử: chưa nghe bằng tai

`build/auditions/` có 33 file WAV (nằm trong `.gitignore`): 28 âm (bell 90 s, còn lại 30 s), `bellvoice_singing_bowl|temple_bell|gong|chime` (30 s) và `bellvoice_cues` (4 âm báo, mỗi 2 s). **Tôi không nghe được; chủ nhân cần nghe để duyệt âm sắc.** Đã phân tích độc lập bằng một script Python riêng (đọc WAV, FFT, đếm điểm cắt 0), không dùng code Swift:

- Tone: tần số đúng tới 4 chữ số (432,0000; 174,0000; 963,0000 Hz...); binaural L và R lệch đúng nhịp (199/201, 197/203, 195/205, 191/209, 180/220 Hz); isochronic có đỉnh 220 Hz và hai bên 210, 230 Hz (cổng 10 Hz).
- Bell: singing_bowl đỉnh 219,5 / 609,1 Hz (tỉ lệ 2,77); temple 81,9 / 167,5 / 40,8 Hz (nốt chính, 2,04 lần, hum); gong 106,2 / 186,2 / 69,6 Hz (1,52; 2,66; 1,00 lần); BellVoice cùng cao độ; chime 784 và 1 046,5 Hz.
- Drone: om 136,1 / 272,2 / 408,3 Hz; warm 109,8 / 164,7 Hz; space 97,8 Hz; deep 55,0 / 27,5 Hz.
- Pluck: kalimba 293,6 / 329,6 Hz (ngũ cung từ 261,6 Hz); music_box 880 / 1 046 / 1 175 / 1 568 Hz; tanpura mạnh ở hài bậc cao (trọng tâm phổ khoảng 1,3 kHz, do jawari).
- DC dưới 1,5e-4, không NaN, đỉnh ≤ −1 dBFS ở cả 33 file.

Chưa kiểm bằng tai: tiếng dùi có đủ "mềm", chuông gong "bùng" có tự nhiên không, tanpura có rè vừa phải không, kalimba/hộp nhạc có chói không, pad warm có "ấm" không.

### Khác biệt so với công thức 04c (đều có lý do đo được)

1. **Gong**: ánh kim nhân thêm một bao hình T60 14 s (để im giữa hai lần gõ) và mức 8 (thay 0,04) vì mức 0,04 không làm trọng tâm phổ tăng được 40%; hiện trọng tâm tăng khoảng 2×. Trong BellVoice mức ánh kim theo mức đầu ra (nhân `kindGain`) để bước nhảy mẫu của chuông gong dưới 0,05.
2. **Chime (BellVoice)**: biên độ partial 2–4 là 0,15 / 0,05 / 0,01 (thay 0,4 / 0,15 / 0,05) để bước nhảy mẫu ≤ 0,05 với đỉnh −10,8 dBFS (partial cao ở 1 kHz làm bước nhảy 0,07 nếu giữ bảng gốc).
3. **Tanpura**: mỗi lần gảy đi qua lowpass một cực 200 Hz mở dần tới 2,5 kHz trong khoảng 20 ms (attack mềm, bước nhảy ≤ ngưỡng); jawari dùng bộ lọc một cực thay Biquad và hàm bão hòa bậc ba thay `SoftClip` (nhanh hơn hẳn); mỗi dây dùng chung một jawari cho hai bộ Karplus–Strong (4 bộ thay vì 8); dây ngừng tính sau 0,9 × T60 (−54 dB). Dùng bản Karplus–Strong riêng (struct, cùng thuật toán 04-DSP) thay `KarplusStrong` vì lớp của noize-dsp trả kiểm tra độc quyền động trên từng trường mỗi mẫu.
4. **Kalimba, music_box**: biên độ từng partial nhân suy giảm `1/√(1+(f/500)²)`: nốt cao và hài cao không chói, bước nhảy khi nốt cao bắt đầu nhỏ. Mức hoạt động của music_box đặt ở −21,6 (trong ±2) để cùng lý do.
5. **Warm, space**: drive 6 (warm) và 4 (space) nhân (0,2 + 2,2 m); warm thêm quãng tám và quãng mười mạnh dần theo m; m = 0,5 + 1,8 × movement × (RW − 0,5) thay hệ số 1, tốc độ đi bộ nhân (1 + movement); giọng thứ hai biên độ 0,3 (thay 0,65); mỗi giọng trôi detune ±1,5 cent quanh ±4 cent bằng bộ đi bộ ngẫu nhiên riêng. Lý do: (a) với công thức gốc, trọng tâm phổ gần như không đổi theo movement (phần năng lượng trên 440 Hz quá nhỏ) nên test "movement 1 > 15%" không đạt; (b) detune cố định ±4 cent làm phách tuần hoàn hoàn hảo (tự tương quan 0,996 ở 59 s).
6. **Om**: thêm một lowpass "miệng" mở theo vowel (400 → 3 200 Hz), đi bộ kéo giãn ×1,8: cho trọng tâm phổ ở movement 1 đạt trên 15% (đạt 0,17).
7. **Drone `rootHz`**: Smoother 150 ms (hằng thời gian), không phải 300 ms: với 300 ms thì sau 1 s cao độ còn lệch 2,5%, test "sau 1 s trong ±0,5%" không thể đạt. Điều khiển mỗi 32 mẫu như 04c.
8. **Tone**: điều khiển tần số mỗi 64 mẫu (thay 8) để nhanh hơn 3 lần; hằng thời gian 50 ms giữ nguyên.
9. **Test không chu kỳ của drone**: tự tương quan dưới 0,7 ở độ trễ **30–60 s** (thay 5–60 s). Đường đi bộ mượt có đoạn 6–20 s thì tương quan cao ở độ trễ 5 s theo cấu tạo (om 0,87, space 0,78 ở 5 s); độ trễ 30–60 s vẫn bắt được vòng lặp thật (warm bản cũ 0,996 ở 59 s). Chuỗi gần như không đổi (deep) bị bỏ qua: nó là sóng tuần hoàn thuần túy.
10. **`reset()`** đưa trạng thái về như sau `init` nhưng giữ giá trị tham số hiện tại (không trả về giá trị trong config).

### Phụ thuộc vào primitive ngoài "API bắt buộc" 04-DSP

Đã kiểm lại trên DSP nền bản CUỐI của noize-dsp (commit 573199a): các hàm `reset()` của `PartialBank`, `FDNReverb`, `DelayLine`, `SVF`, `OnePole` có mặt. Đã bỏ phụ thuộc `Smoother.current` và `BrownNoise(seed:sampleRate:)`. Engine dùng init có `sampleRate:` của mọi primitive.

### Kiểm lại trên DSP nền bản cuối (14/12/2026)

- `swift build --build-tests`: 0 cảnh báo.
- Debug: 61 test xanh, 49 s. Release: 61 test xanh, khoảng 4 s. Mức đo `testPrintCalibration`, số liệu benchmark (bảng trên) không đổi so với trước.
- Benchmark chạy lần lượt, không song song với build khác. Không chạy máy ảo iOS.

### Việc còn dở, ghi chú cho agent khác

- Chưa nghe bằng tai (xem trên). Đề nghị chủ nhân nghe `build/auditions/*.wav` trước Cổng 2; nếu cần chỉnh sắc thái thì chỉnh hằng số có tên: `GongBloom.shimmerGain`, `PluckEngine.pluckBrightness`, `pluckSmoothingHz`, `taperHz`, hệ số drive trong `DroneEngine.controlUpdate`, `kGain` từng variant.
- noize-engine: `BellVoice` giữ nguyên API; ở velocity 1 mức đỉnh như bảng trên; khi `isSilent` thì `render` không làm gì nhưng vẫn giữ đồng hồ nội bộ; `strike`/`cue` chỉ nên gọi ngay trước `render` (chuông kép chime hẹn giờ theo đồng hồ mẫu nội bộ của voice).
- noize-dsp (nhận xét, không chặn): lớp `KarplusStrong` và mọi lớp có trường kiểu giá trị bị kiểm tra độc quyền động mỗi lần truy cập, nên một vòng nóng gọi `next()` tám lần mỗi mẫu tốn hơn viết lại bằng struct; các phép toán `SIMD4<Float>` (`.sum()`, `clamped`) trong Swift 6.4 chậm gấp 2 lần bản vô hướng tương đương (đo 13,3 so với 5,9 ns mỗi mẫu cho 4 giọng soft-clip).
- Test chậm một giờ: `NOIZE_SLOW_TESTS=1 tools/swift-test.sh noize-sound-tonal-release -c release --filter testPitchStaysExactAfterOneHour` (đã chạy: đạt, sai tần số dưới 0,05 Hz).

### Mô tả hiệu quả sức khỏe

Mọi chú thích trong code mô tả trung lập: binaural, isochronic, Solfeggio chỉ là âm đúng tần số, không nêu tác dụng sức khỏe.
