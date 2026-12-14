# noize-engine

## Đợt 1 — thẻ W1-ENGINE (xong)

### Đã làm

`NoizeAudioEngine` (public, `@MainActor`, đủ `AudioEngineControlling`) theo docs/03. Mọi file ở `Packages/NoizeKit/Sources/NoizeAudio/Engine/`; không sửa file nào ngoài `Engine/`, `Tests/NoizeAudioTests/` và file này.

- **Kiến trúc:** mặt tiền main actor `NoizeAudioEngine` → `EngineCore` chạy trên hàng đợi điều khiển `noize.engine.control`; đọc file nhập trên `noize.engine.feeder`. Core báo ngược về main qua `NoticeMailbox`. Hẹn giờ trừu tượng hóa bằng `ControlScheduler`: `QueueScheduler` cho app, `ManualScheduler` + `TestClock` cho test offline.
- **Đồ thị** (`AudioGraph`): tối đa 8 `LayerNode` + `PreviewNode` → `layerMixer` → `masterEQ` (16 dải) → `notchEQ` (bypass, Bản 2) → PeakLimiter (attack 0,012, decay 0,06, preGain +6) → `mainMixer`. `BellNode` vào thẳng `mainMixer`. Trong render không cấp phát, không khóa, không log; mọi bộ đệm cấp phát sẵn 4096 khung.
- **Lớp** (`LayerRuntime`): dùng `LayerChain(…, seed:)` bản cuối với seed `fnv1a64(soundID) &+ slot &* 0x9E37…`. Thêm, bớt, thay lớp (đổi `soundID` thì thay). Đặt tham số chỉ với khóa có trong engine spec. Gỡ node khi chain báo đã im (cưỡng bức sau 3 s), rồi đợi thêm 0,3 s mới thả.
- **Máy trạng thái:** unprepared, ready, starting, playing, pausing, idleAlive, paused, stopped, interrupted, failed. Fade chính bằng `SharedEngineState`; fade xong được nhận biết theo đồng hồ mẫu.
- **Hẹn giờ ngủ:** fade cài sẵn theo đồng hồ mẫu; neo lại mỗi 10 s nếu lệch quá 0,1 s. Hủy thì về mức đủ trong 1 s.
- **EQ** (`EQMapper` + `EQController`): ánh xạ đúng docs/03 mục 7, kể cả bù độ to bằng trung bình công suất. Đổi lớn thì ramp 8 bước × 15 ms.
- **Chuông và cue:** đi qua `EventQueue` của NoizeDSP, nhìn trước 250 ms, đúng giờ ±1 khối. Có sàn bellGain 0,15. Engine được giữ chạy (idleAlive) khi có chuông hoặc nghe thử lúc mix tắt.
- **Nghe thử:** seed slot 100, mix bị dìm −10 dB. Khi mix đang tắt vẫn nghe được, xong thì engine tự ngủ.
- **Âm nhập:**
  - Kiểm file (4 s – 60 phút).
  - `FileLoopGenerator`: ring 4 s, feeder đọc 0,5 s mỗi 100 ms; sau khi thiếu dữ liệu thì đọc 1 s mỗi lượt. Vòng lặp nối bằng crossfade equal-power 2 s.
  - Đo độ to K-weighted 60 s đầu, chuẩn hóa về −20 LUFS; trước khi đo xong dùng −6 dB.
- **Phổ** (`SpectrumTap`): FFT 2048 bằng vDSP, 64 dải log, tối đa 30 lần/giây.
- **iOS** (`#if os(iOS)`):
  - `AudioSessionController`: category, interruption, route change (rút tai nghe thì tạm dừng 0,3 s và báo `.headphonesUnplugged`), media services reset, thermal, IO buffer.
  - `NowPlayingController`: tiêu đề, play/pause/toggle, tiến độ hẹn giờ.
- **Khác:** rebuild đồ thị khi đổi sample rate, khi media reset, khi start lỗi (thử lại 1 lần); các lớp được dựng lại với cùng seed. `PerfStats` chỉ bật ở Debug, quá 80% thời gian khối thì tắt phổ.
- **Dùng lại NoizeDSP bản cuối:** `EventQueue`/`AudioEvent`, `fnv1a64`, `LayerChain(…, seed:)`; đã xóa bản tạm của tôi.
  - Giữ `SpectrumTap` riêng, vì `SpectrumAnalyzer` trả mảng mới mỗi lần mà luồng tap không được cấp phát liên tục.
  - Giữ `KWeightedMeter` dạng streaming để khỏi nạp 60 s vào RAM; có test so khớp với `Loudness.kWeightedDb` (lệch < 0,2 dB).

### Lệnh kiểm tra và kết quả

| Lệnh | Kết quả |
|---|---|
| `tools/swift-test.sh noize-engine --filter NoizeAudioTests` | 58/58 pass (chạy 4 lần, không flaky); không bỏ qua test nào |
| `tools/swift-test.sh noize-engine` (cả gói) | 144/144 pass: 1 + 82 + 3 + 58 |
| `swift build --package-path Packages/NoizeKit --scratch-path .build/noize-engine` | 0 lỗi, 0 cảnh báo |
| `xcodebuild -scheme NoizeAudio -destination 'generic/platform=iOS Simulator' -derivedDataPath build/noize-engine build` (trong `Packages/NoizeKit`) | BUILD SUCCEEDED, 0 cảnh báo; phần `#if os(iOS)` đã biên dịch |

Test offline (render thủ công, 48 kHz, khối 512) phủ tiêu chí docs/03 mục 20:

- đồng hồ chung, không gián đoạn
- fade-in đủ mức sau 1 s
- hẹn giờ ngủ: mức giữ nguyên trước fade, −6 dB ở giữa, ≤ −60 dB ở cuối, `.fadeOutCompleted` trễ ≤ 0,5 s, engine dừng
- thêm, bớt lớp không bụp
- chuông đúng giờ ±1 khối; chuông bị hủy không kêu
- high cut ≥ 30 dB trên 4 kHz
- âm lượng −12 ± 0,5 dB; trần −6 ± 0,5 dB
- limiter: đỉnh ≤ 1,0
- nghe thử dìm −10 ± 0,5 dB
- vòng lặp âm nhập: bước nhảy < 0,1, 0 lần thiếu dữ liệu
- tất định
- gỡ node
- rebuild ở 44,1 kHz
- interruption

Benchmark: 8 lớp render bằng khoảng 0,2 × thời gian thực (Debug).

### Việc còn dở

- Chưa nối vào `AppModel` (đúng phạm vi thẻ). Lead đổi `MockAudioEngine()` thành `NoizeAudioEngine()` khi tích hợp.
- Phần chỉ có trên máy thật mới biên dịch, chưa chạy thử: AVAudioSession, interruption thật, route change, Now Playing và lệnh màn hình khóa, media services reset thật, thermal. Cần kiểm theo docs/08 mục 6 trên iPhone.

### Đề xuất sửa hợp đồng

Không có. Hợp đồng giữ nguyên; `EngineError` là kiểu public mới nằm trong `Engine/`.

### Vấn đề cần lead quyết (tài liệu mâu thuẫn, tôi đã chọn tạm)

1. **Nghe thử:** docs/03 mục 15 ghi seed `fnv1a64(soundID) ^ 0xFFFF`, docs/05 ghi seed theo slot 100 → tôi theo docs/05. Bao hình: docs/03 ghi lên 0,3 s, xuống 1 s; R-F02-7 ghi 0,5 s / 0,5 s → tôi theo R-F02-7. Âm lượng: docs/03 ghi `10^(gainDb/20) × masterGainFull`, R-F02-7 ghi `defaultVolume × masterVolume × maxVolume` → tôi dùng `10^(gainDb/20) × defaultVolume² × masterGainFull` (âm nhập 0,7²), để nghe thử to bằng lớp ở âm lượng mặc định (chain dùng đường cong v²). Mix dìm xuống trong 0,2 s, trả lại trong 0,5 s.
2. **Tiếp tục sau interruption:** docs/03 ghi fade-in 1 s, R-F14-5 ghi 3 s → tôi dùng 3 s.
3. **Hủy hẹn giờ ngủ khi đang fade:** docs/03 ghi về mức đủ trong 2 s, R-F09-10 ghi 1 s → tôi dùng 1 s.
4. **Logger subsystem:** docs/03 ghi `com.noize.app`, CLAUDE.md ghi `noize` → tôi dùng `noize`.
5. **Chạy đồng bộ trên main:**
   - `prepare` dựng đồ thị đồng bộ trên main, chỉ một lần, vài ms.
   - `registerImported` kiểm file đồng bộ trên main (giải mã 1024 khung); đo độ to chạy trên hàng đợi feeder.
6. **Độ trễ 12 ms của PeakLimiter** trên đường mix: bell vào thẳng `mainMixer` nên sớm hơn mix 12 ms. Không đáng kể; test đã tính đến.

## W4 bản thu — engine phát bản thu thật (docs/10 §3, §6)

### Thiết kế

- **Chọn nguồn** (`NoizeAudioEngine.makeGenerator`): override → `RecordingLibrary.plan(for:)` → `RecordingGenerator`; không có plan hợp lệ thì về `GeneratorFactory` (thuật toán). Dùng chung cho lớp (`LayerRuntime`) và nghe thử (`PreviewPlayer`). `RecordingLibrary.bundled` đọc `Resources/Recordings/recordings.json` từ `Bundle.module`; plan bị loại (có log `recordings`) khi thiếu recording/file, sai kind, file không giải mã được, bed < 2 s, events khác sample rate.
- **Luồng:** feeder (`noize.engine.feeder`, tick 100 ms, giao diện mới `FeederClient` dùng chung với `FileLoopGenerator`) giải mã mp3 bằng `AVAudioFile`, ghép đoạn, ghi vào `FloatRingBuffer` 4 s ở sample rate gốc. Render chỉ đọc ring, resample Catmull-Rom (tỉ lệ nguồn/engine × `rate`), rồi DSP nhẹ. Thiếu dữ liệu: fade-out 64 khung, đếm underrun, fade-in khi có lại.
- **texture** (`RecordingSegmentPlanner`): đoạn 3–8 s trong `trim` trừ `exclude`, chọn trong vùng chưa phát 30 s gần nhất, crossfade equal-power 0,25 s (2 deck AVAudioFile). **cycles:** đoạn giữa các `cuts`, không lặp 2 chu kỳ gần nhất, không lặp cặp nối gần đây, ưu tiên độ dài theo `cycleSeconds`, crossfade 0,6 s; không có cut hợp lệ → chạy như texture. **oneshot** (`RecordingEventStream`): Poisson/regularity, tối đa 6 voice, pan, ±3 dB, tránh lặp nguồn/lát liền trước.
- **Điều khiển** (`RecordingControlValues`): đủ 13 `ControlKind`, map lin/log, kẹp; các kind dB cộng dồn. Ramp 50 ms (bedPosition 300 ms). Filter HP/LP/tilt (RBJ, cập nhật hệ số mỗi 32 khung khi đang đổi, không tính lại khi đứng yên), width M/S, `wet` qua `RecordingRoom` (FDN 4 đường tự viết, ~4,5 ns/khung; `FDNReverb` quá nặng), `motionDb` = dao động mức ±motionDb/2 chậm, `overlay` = engine thuật toán của âm (chỉ chạy khi > −60 dB), trần `SoftClip.ceiling`.
- **Dự phòng lúc chạy:** bed lỗi đọc > 8 lần liên tiếp hoặc không mở được → feeder dựng engine thuật toán, render chuyển sang và fade-in 100 ms.
- Trong module có bản sao `RecordingStereoFilter` (= `Biquad`) và `ceiling` (= `SoftClip.ceiling`), có test so khớp: NoizeDSP không có `@inlinable` nên gọi qua module mỗi mẫu tốn ~6 ns/kênh.

### Số đo (Mac, Release, `--filter RecordingBenchmarkTests`, CPU luồng, lần nhanh nhất / 3)

- 8 lớp 60 s offline (rain_light có overlay, ocean_waves, thunder_distant, wind_soft + cafe, train, space_pad, rain_tin_roof): **render 0,767 s CPU** (< 0,8); feeder + control 0,627 s; 0 underrun.
- Riêng generator, 60 s: bed đơn ~0,037 s; rain_light 0,112 (overlay chiếm ~0,05); campfire 0,079; thunder 0,035; bowl 0,021. Feeder (giải mã + ghép) 0,06–0,35 s / 60 s mỗi âm.
- Bộ nhớ: 8 lớp bản thu fixture thêm **18 MB** footprint (≤ 80 MB).
- Mức mặc định khớp tham chiếu −20 dBFS trong 1 dB với các âm bed (ocean −19,14 lệch nhất); 10 phút không có cửa sổ 20 s nào tương quan ≥ 0,9 (rain 0,47, ocean 0,76).
- `NoizeAudioTests` Release: 86/86 pass. Toàn gói Release: 475/476 pass, không cảnh báo; test hỏng duy nhất là `NoizeToolsTests.testPeakLimitedGainKeepsPeakUnderCeiling` (có từ commit b68634d của qa, không liên quan: `peakLimitedGainDb(peak: 1.0)` trả −1,5, test chờ −1).

### Test (Swift Testing, `Tests/NoizeAudioTests/Recording*.swift`)

Manifest fixture riêng (`RecordingFixture`, 22 recording trỏ tới mp3 thật đang đóng gói, 8 âm phủ đủ 13 `ControlKind`). Phủ: map/kẹp điều khiển, planner (exclude, 30 s, cuts, không lặp), mức, mọi tham số có nhãn đổi được âm, đổi tham số không click, bedPosition 300 ms, 10 phút không lặp, chỗ nối (bed nhiễu: chính xác; bed thật: so với độ hụt tự nhiên của chính bản thu đó), events theo interval/rate, underrun, file mất → thuật toán, render không cấp phát, room giữ mức, tích hợp engine offline (lớp + nghe thử, thiếu file → RainEngine, BellVoice thật đúng giờ).

### Giới hạn, việc cho session khác

- Test manifest đóng gói hiện chạy rỗng vì `sounds` chưa có; sau khi gộp noize-sound-recorded nó kiểm mọi plan thật.
- Catmull-Rom không lọc chống alias khi `rate` > 1 (bowl chỉnh lên cao có thể alias ở dải cao). Events của một âm phải cùng sample rate.
- Đổi `eventsPerMinute`/`cycleSeconds` có hiệu lực ở sự kiện/đoạn sau phần đã nằm trong ring (tối đa ~4 s).
- Bản thu crest cao (rain-forest 28 dB, fire-crackling) chuẩn về −20 dBFS thì đỉnh vượt 0 dBFS và bị trần cắt mềm; noize-sound-recorded nên cân nhắc `gainDb`.
- `gustiness` → `motionDb` chỉ đổi độ dao động mức, không đổi mức trung bình (test đo độ lệch chuẩn mức 500 ms).
- Đề xuất cho dsp: đánh dấu `@inlinable` các primitive nóng (`Biquad.process`, `SoftClip`) để mọi engine nhanh hơn.
- Không đổi hợp đồng.

## W4 tối ưu hiệu năng (wave4/noize-perf)

- **Benchmark 8 lớp** (`testEightHeavyLayersRecordedAndAlgorithmicBenchmark`, Release, CPU luồng render, lần tốt nhất của 3 lần chạy): **0,789 s → 0,684 s** (các lần: 0,684–0,696 s).
- **Khớp từng bit:** dấu vân tay FNV của 89 âm thuật toán (20 s, có đổi tham số), LayerChain (âm lượng, pan, mute, low/high cut, animate, fade master) và đồ thị 7 lớp không có sự kiện đều trùng với main 237eb46.
- **Đã đổi:**
  - `LayerChain`: đường chạy nhanh khi đứng yên (smoother ở điểm bất động chính xác, `Smoother.isSettled(at:)`), chạy theo khối 32 mẫu theo nhịp control tick; `log2f` của cutoff chỉ tính lại khi target đổi. Đây là phần lợi chính (~0,08 s cho 8 lớp).
  - `FDNReverb.process(left:right:frameCount:)` và `LifeRoom.process(left:right:frameCount:)` xử lý theo khối, state nằm trong biến cục bộ; DroneEngine (space) và BabbleEngine dùng chúng. BabbleEngine chép state dùng mỗi mẫu ra biến cục bộ.
  - Không thêm `@inlinable`: engine nằm cùng module với primitive, WMO đã inline sẵn.
- **Sự kiện oneshot** (`RecordingEventStream`): mỗi lần phát đổi tốc độ ±3 % (nội suy tuyến tính), theo dãy tỉ lệ vàng của từng bản thu, điểm bắt đầu theo seed, nên hai lần phát cùng bản thu không bao giờ có tốc độ gần nhau. Audit không lặp §6 (10 phút): thunder_distant 0,971 → 0,607; singing_bowl 1,000 → 0,934. Các cặp > 0,9 của bowl đều là hai cửa sổ liền nhau (một tiếng chuông ngân vắt qua ranh giới 20 s), các cặp không liền nhau < 0,74. Tốc độ ±5 % cho 0,938, không khá hơn.
