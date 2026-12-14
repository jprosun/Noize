# noize-dsp

## Thẻ W1-DSP: xong (14/12/2026)

### Đã làm

Mọi file nằm trong `Packages/NoizeKit/Sources/NoizeDSP/`.

- `Primitives/Random.swift`: `Rng` (xoshiro256**, khởi tạo bằng SplitMix64, `derive`), `fnv1a64`.
- `Primitives/Noise.swift`: `WhiteNoise`, `PinkNoise` (Kellet), `BrownNoise`, `VelvetNoise`.
- `Primitives/Filters.swift`: `OnePole`, `Biquad` (RBJ, DF2T, hệ số tính bằng Double), `SVF` (Simper), `DCBlocker`.
- `Primitives/Control.swift`: `Smoother`, `SineLFO`, `RandomWalk`, `ExpDecay`, `PoissonClock`.
- `Primitives/Oscillators.swift`
  - `SineOsc`: pha Double, đa thức bậc 11, không rẽ nhánh.
  - `PartialBank`: rotor SIMD4 theo thời gian, nhóm 4 mẫu, chuẩn hóa lại mỗi 256 mẫu tuổi.
  - `KarplusStrong`.
- `Primitives/Space.swift`
  - `DelayLine`.
  - `FDNReverb`: 8 đường, ma trận Householder, độ dài là số nguyên tố.
  - `Panner`, `SoftClip`.
- `Chain/EventQueue.swift`: `AudioEvent`, `EventQueue` (SPSC, 64 ô cấp sẵn, rào acquire/release qua `CNoizeAtomics`).
- `Chain/SharedEngineState.swift`: viết lại theo 03 §8, gồm đồng hồ liên tục, seqlock cho lịch fade, raised cosine, `reachedZero` chỉ báo một lần, và mức fade ở cuối khối.
- `Chain/LayerChain.swift`: viết lại theo 03.
  - Âm lượng v², hiệu chỉnh dB, hiện dần 1 s, pan cân bằng.
  - Low/high cut Butterworth bậc 4, tự bypass và crossfade 256 khung.
  - Animate ±6 dB bằng `RandomWalk` theo seed lớp.
  - Master ramp, gỡ lớp có ramp, bỏ qua render khi im, chia khối theo `maxFrames`.
- `Analysis/`
  - `RealFFT`, `Correlation`.
  - `SpectrumAnalyzer`: độ dốc dB/octave, centroid, dải octave, đỉnh tần số.
  - `SignalStats`: RMS, peak, DC, bước nhảy, gated RMS, onset, tỉ lệ năng lượng dải, tương quan chéo, `literalRepeatMax`, `narrowPeakRun`.
  - `Loudness` (BS.1770), `RenderHarness`, `WavWriter`.
  - `PrimitiveBenchmarks`: internal, chỉ test dùng; vòng đo nằm trong module như engine.
- Test trong `Tests/NoizeDSPTests/`: `PrimitivesTests.swift`, `ChainTests.swift`, `AnalysisTests.swift` (Swift Testing, ngưỡng theo 04-DSP).

### Lệnh kiểm tra và kết quả

- `tools/swift-test.sh noize-dsp --filter NoizeDSPTests`: xanh, 82 test trong 17 suite, cả `ContractTests`.
- `tools/swift-test.sh noize-dsp` (cả gói): xanh, 88 test (NoizeDSP 82, các target khác 6), khoảng 68 s.
- Build sạch `swift build --build-tests` ở scratch path mới: **0 cảnh báo**.
- `tools/swift-test.sh noize-dsp-release -c release --filter Benchmark`: xanh. Đo 60 s stereo, ngưỡng < 0,1 s, máy Mac Apple Silicon:

| Tải | Thời gian |
|---|---|
| noise set (white + pink + brown mỗi kênh) | 0,033 s (1,9 ns mỗi generator mỗi mẫu) |
| Biquad | 0,036 s |
| SVF | 0,034 s |
| PartialBank 8 partial | 0,017 s (0,74 ns mỗi partial mỗi mẫu) |
| PartialBank 32 partial | 0,071 s (chỉ báo, không có ngưỡng) |
| KarplusStrong | 0,023 s |
| FDNReverb | 0,048 s |
| SineOsc ×8 | 0,080 s |
| LayerChain (cut hai đầu, animate, pan) | 0,011 ms mỗi khối 512 (ngưỡng Mac 0,04; iPhone 11 là 0,08) |

### Xác nhận đường render

Đã rà toàn bộ `Primitives/` và `Chain/`.

- **Không cấp phát**: mọi `allocate` chỉ nằm trong `init`. Mảng tĩnh `baseLengths` chỉ được đọc trong `init`.
- **Không khóa**: `SharedEngineState` dùng seqlock và atomics, `EventQueue` là SPSC không khóa.
- **Không log, không I/O, không String** trong render.
- Chống denormal bằng `+1e-20`.
- Output giống hệt từng mẫu với mọi kích thước khối: test với khối 1, 3, 64, 512, 4096 và khối ngẫu nhiên.
- `Analysis/` không thuộc đường render.

### Thêm vào API (không đổi chữ ký nào đã có trong 04-DSP)

- Init bổ sung: `BrownNoise(seed:sampleRate:)`, `DCBlocker(sampleRate:)`, `LayerChain(..., shared:, seed:)`. Init cũ vẫn giữ: hai init đầu ngầm định 48 kHz, LayerChain cũ dùng seed 0.
- `reset()` cho `OnePole`, `SVF`, `DCBlocker`, `PartialBank`, `KarplusStrong`, `DelayLine`, `FDNReverb`.
- `Smoother.current`, `ExpDecay.current`, `PartialBank.capacity`.
- `EventQueue.count`; `push` có `@discardableResult`.
- `SharedEngineState.hasPendingFade`, `discontinuityCount`.
- `@unchecked Sendable` cho `EventQueue`, `SharedEngineState`, `LayerChain`.
- `RenderHarness.render(_:seconds:blockSize:)` mặc định 48 kHz, dùng cho bản nháp 04c.
- `magnitudesDb` trả n/2 giá trị, chỉ số = bin. `maxNormalizedCrossCorrelation` trả max |r|.
- File gom theo nhóm của 04-DSP, không tách mỗi kiểu một file.

### Khác hoặc chi tiết so với chữ trong tài liệu

1. `KarplusStrong.pluck` khởi tạo lại đường trễ theo 04-DSP dòng 496. Dòng 342 lại ghi "CỘNG", hai chỗ mâu thuẫn. Tràng nhiễu được trừ trung bình để không có DC.
2. `Smoother` giữ trạng thái bằng Double. Nếu dùng Float, smoother dài sẽ dừng cách đích khoảng 0,4% (3 s ở 440 Hz). Công thức không đổi.
3. `Biquad.process` có chốt an toàn: |z1| ≥ 1e6 thì xóa trạng thái. Bình thường không kích hoạt; chỉ chặn NaN/Inf khi dùng sai, ví dụ đổi hệ số mỗi mẫu.
4. `SoftClip.process` kẹp về [−1, 1]: làm tròn Float quanh |x| = 3 có thể vượt 1 một ulp.
5. `FDNReverb`
   - Bù mất mát của bộ lọc damping, nên damping chỉ đổi màu, không đổi mức.
   - `wetNormalization = 1.0`. Đo với nhiễu trắng, damping 0, 0,5 và 1: ở decayS 2 mức ướt chênh mức khô trong ±1 dB; decayS 1 nhỏ hơn 0,7–1,8 dB; decayS 8 to hơn 2–4 dB. Test chặn ±3 dB ở decayS 2.
   - Seed làm lệch độ dài đường ±1% rồi làm tròn về số nguyên tố.
6. `SharedEngineState` bắt đầu với mức fade 1 và master 1.

### Việc còn dở

Không còn việc nào của thẻ.

### Đề xuất sửa hợp đồng

- noize-engine dùng `LayerChain(..., shared:, seed: seed lớp)`; 03 §6 bước 4 nên ghi thêm `seed:`. Đã ghi vào `docs/CONTRACT-CHANGES.md`.

### Vấn đề cần lead

- Sửa mâu thuẫn "CỘNG" / "khởi tạo lại" của `pluck` trong 04-DSP (dòng 342 và 496).
- Ba agent âm nên dùng `BrownNoise(seed:sampleRate:)` và `DCBlocker(sampleRate:)` để đúng ở 44,1 kHz.
- Build Debug chậm hơn Release khoảng 10–30 lần. Test âm dài trong Debug sẽ chậm, nhưng benchmark chỉ chặn ngưỡng ở Release.
