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
