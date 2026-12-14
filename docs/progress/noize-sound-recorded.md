# noize-sound-recorded

Thiết kế cách các âm của Noize dùng bản thu thật (docs/10-BAN-THU.md). Nhánh `wave4/noize-sound-recorded`.

## Trạng thái

- **Bước 1–4 xong.** Công cụ phân tích, `recordings.json` (30 bản thu, 23 âm), 8 test tĩnh xanh, và kiểm §6 bằng engine bản thu thật (`scripts/audit-recordings.sh`, mục 7).
- **Kết quả đo bằng engine thật:** 23/23 âm đỉnh ≤ −1 dBFS; 22/23 mức −20 ± 1,5 dBFS (ngoại lệ `cave_drips` −29,6); 40/40 tham số có nhãn chỉnh được; chỗ nối mượt ở mọi bed; 10 phút không lặp ở 21/23 âm (ngoại lệ `singing_bowl`, `thunder_distant`: kho sự kiện nhỏ). Chi tiết và quyết định cho chủ nhân ở mục 7.
- Không xuất file nghe thử WAV (chủ nhân yêu cầu dọn dung lượng): chỉ có số đo. Chưa nghe bằng tai.

## 1. Công cụ phân tích

| File | Việc |
|---|---|
| `Packages/NoizeKit/Tests/NoizeToolsTests/RecordingSupport.swift` | Giải mã mp3 bằng `AVAudioFile`, tìm file theo `#filePath`, chuỗi công suất có tổng tích lũy, chuỗi đỉnh theo khối 0,1 s |
| `…/RecordingAnalyzer.swift` | Đo từng bản thu; bảng `RecordingProfiles` là quyết định của người cho từng file (kind, đoạn, crossfade, luật loại trừ) |
| `…/RecordingAnalysisReport.swift` | Chạy khi `NOIZE_ANALYZE_RECORDINGS=1`; ghi `report.md`, `analysis.json`, `recordings.measured.json` |
| `…/RecordingManifestTests.swift` | 8 test tĩnh luôn chạy (xem mục 5) |
| `scripts/analyze-recordings.sh` | Chạy Release, ~7 giây sau khi đã build. Không bao giờ sửa `recordings.json` |

Chạy: `scripts/analyze-recordings.sh` → `build/recording-analysis/`. Lọc: `NOIZE_ANALYZE_ONLY=rain-forest,tanpura`.

Luật đo (docs/10 §2, §4):

- **gainDb:** texture và cycles: RMS −20 dBFS (trung bình công suất hai kênh) trên vùng dùng được sau 0,5 s đầu file. Oneshot: đỉnh −6 dBFS. Nếu đỉnh sau gain > −1 thì gain bị kẹp xuống, nhưng không thấp hơn mức −21,5 (dung sai 1,5 dB); phần đỉnh còn vượt được ghi cờ.
- **trim:** cắt fade và im lặng ở hai đầu: cửa sổ 0,5 s đầu/cuối trong khoảng 4 dB quanh trung vị và giữ trong 8 dB suốt 1 s sau đó. Oneshot: từ −45 dB dưới đỉnh đến −55 dB (chuông tibet −30 dB, vì tiếng ngân dài tới 60 s).
- **exclude:** cửa sổ 1 s (bước 0,5 s) to hơn trung vị > 6 dB (chỉ với bản thu ổn định: mưa, suối, thác); hoặc dải trầm-trung 125–1000 Hz nổi lên ≥ 6 dB không kèm dải > 4 kHz (tiếng người, xe, va chạm), với ngưỡng tuyệt đối −55 dBFS để nhiễu codec không kích hoạt. Thêm vòng lặp loại các cửa sổ có đỉnh vượt −1 dBFS sau gain (tối đa 25% file). Mảnh còn lại ngắn hơn 3 s cũng bị loại. Âm động (gió, lửa, sóng, chim, dế, hang, chuông) tắt luật to-nhỏ vì cơn giật, đợt nổ, đợt sóng chính là bản sắc.
- **cuts cho cycles:** đáy đường bao 0,5 s nổi bật ≥ 1,5 dB so với hai bên 6 s, cách nhau ≥ 4 s, chọn đáy sâu trước. `exclude` của cycles được kéo ra ngoài tới đáy gần nhất, nên không chu kỳ nào cắt ngang vùng loại.
- **cuts cho cave (sự kiện):** onset khi đường bao 5 ms tăng > 9 dB so với trung vị 300 ms trước, cách nhau ≥ 150 ms; điểm cắt trước onset 20 ms; điểm cuối là hết vùng dùng.
- **rootHz:** đỉnh phổ trung bình (Welch 32768). Tanpura: đỉnh thấp nhất trong 12 dB dưới đỉnh mạnh nhất (77,8 Hz); bowl: lấy 10 s sau cú gõ; dế: đỉnh mạnh nhất 2–9 kHz.

## 2. Số đo 30 bản thu

RMS và đỉnh là dBFS. "RMS sau" và "đỉnh sau" là số sau `gainDb`. "LUFS sau" là độ to K-weighted có cổng (cùng thước đo với `scripts/calibrate-loudness.sh`), chỉ để tham khảo. Với oneshot, "RMS sau" là RMS có cổng của một sự kiện.

| rec | kind | dài s | RMS thô | đỉnh thô | centroid Hz | trim | loại (s) | gainDb | RMS sau | LUFS sau | đỉnh sau | cuts | rootHz |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| birds-dawn | texture | 120.0 | -25.2 | -1.2 | 4278 | 1.4–119.7 | — | +3.6 | -21.5 | -14.4 | 2.4 | — | — |
| birds-forest | texture | 124.0 | -27.6 | -1.1 | 3871 | 0–121.9 | — | +6.1 | -21.5 | -14.7 | 4.8 | — | — |
| bowl-1 | oneshot | 65.0 | -26.0 | -4.4 | 332 | 0.05–39.31 | — | -1.6 | -25.4 | -21.6 | -6.0 | — | 158.7 |
| bowl-2 | oneshot | 40.0 | -25.6 | -2.9 | 1211 | 0.04–25.83 | — | -3.1 | -26.7 | -20.6 | -6.0 | — | 316.3 |
| cave-echo | oneshot | 89.0 | -33.5 | -1.3 | 895 | 0.95–84.68 | — | -4.7 | -35.7 | -31.5 | -6.0 | 58 | — |
| cave-natural | oneshot | 120.0 | -33.9 | -0.4 | 3121 | — | — | -5.6 | -36.7 | -31.0 | -6.0 | 199 | — |
| chimes | texture | 88.0 | -24.7 | -1.4 | 1866 | 6.9–74.3 | — | +2.1 | -21.5 | -16.0 | 0.7 | — | 1617.9 |
| crickets-close | texture | 65.0 | -24.3 | -12.0 | 4296 | 3.8–65.009 | — | +4.1 | -20.0 | -13.7 | -7.9 | — | 4348.5 |
| crickets-night | texture | 58.0 | -24.3 | -8.9 | 5894 | — | — | +4.3 | -20.0 | -13.7 | -4.6 | — | 6126.6 |
| fire-crackling | texture | 120.0 | -27.9 | -0.1 | 1389 | — | — | +6.4 | -21.5 | -18.7 | 6.3 | — | — |
| fire-forest | texture | 125.0 | -23.6 | -0.9 | 584 | — | — | +2.1 | -21.5 | -19.1 | 1.2 | — | — |
| ocean-gentle | cycles | 120.0 | -21.2 | -4.2 | 933 | — | — | +1.2 | -20.0 | -16.8 | -3.0 | 15 | — |
| ocean-waves | cycles | 150.0 | -22.8 | -1.1 | 1033 | — | — | +1.3 | -21.5 | -18.2 | 0.2 | 20 | — |
| rain-forest | texture | 82.2 | -29.1 | -1.1 | 2043 | 0–81.9 | 1× 1.5 | +7.6 | -21.5 | -17.0 | 6.5 | — | — |
| rain-heavy | texture | 100.0 | -23.3 | -4.3 | 2972 | — | — | +3.3 | -20.0 | -14.7 | -1.0 | — | — |
| rain-tent | texture | 110.0 | -31.2 | -1.3 | 1645 | — | — | +9.7 | -21.5 | -17.3 | 8.4 | — | — |
| river-babbling | texture | 95.0 | -22.0 | -1.3 | 1473 | — | 1× 2.0 | +0.6 | -21.5 | -17.4 | -0.8 | — | — |
| river-flowing | texture | 120.0 | -21.4 | -2.7 | 1113 | — | — | +1.4 | -20.0 | -16.6 | -1.3 | — | — |
| storm-downpour | texture | 150.0 | -22.6 | -3.2 | 2218 | — | 1× 6.5 | +2.7 | -20.0 | -15.4 | -1.1 | — | — |
| storm-thunder | texture | 180.0 | -20.8 | -1.2 | 278 | 0–179.7 | 5× 61.0 | +9.1 | -21.5 | -17.0 | 4.0 | — | — |
| tanpura | texture | 120.0 | -19.8 | -5.8 | 311 | — | — | -0.2 | -20.0 | -18.2 | -6.1 | — | 77.8 |
| thunder-1 | oneshot | 14.8 | -27.7 | -4.0 | 208 | 0–13.21 | — | -2.0 | -28.6 | -21.9 | -6.0 | — | — |
| thunder-2 | oneshot | 9.1 | -22.5 | -1.5 | 267 | 0.11–9.1 | — | -4.5 | -26.2 | -21.5 | -6.0 | — | — |
| thunder-3 | oneshot | 13.2 | -25.0 | -5.5 | 264 | 0–11.85 | — | -0.5 | -23.2 | -19.3 | -6.1 | — | — |
| thunder-4 | oneshot | 14.0 | -26.3 | -1.0 | 255 | 0–13.63 | — | -5.0 | -29.5 | -25.8 | -6.0 | — | — |
| thunder-5 | oneshot | 48.0 | -25.7 | -1.1 | 141 | 0–46.17 | — | -4.9 | -29.5 | -25.8 | -6.0 | — | — |
| thunder-6 | oneshot | 30.0 | -25.6 | -2.3 | 332 | 0.02–29.19 | — | -3.7 | -28.6 | -22.7 | -6.0 | — | — |
| waterfall | texture | 70.0 | -21.9 | -2.0 | 1754 | — | 2× 4.0 | +1.9 | -20.0 | -16.1 | -2.6 | — | — |
| wind-howling | texture | 83.0 | -20.4 | -1.4 | 128 | 0–81.5 | — | +0.3 | -20.0 | -20.7 | -1.1 | — | — |
| wind-trees | texture | 88.0 | -22.9 | -2.4 | 2297 | — | 2× 8.0 | +3.7 | -20.0 | -15.3 | -1.7 | — | — |

Nhận xét số đo:

- Các file đã được kho nguồn cân mức gần đỉnh −1 dBFS, nên RMS thô thấp hơn −20 nhiều ở file có xung (mưa trên lá/lều, lửa, chim): **hệ số đỉnh 25–30 dB**. Với `gainDb` đưa về −20, đỉnh vượt −1 dBFS tới 8 dB (rain-tent +8,4; rain-forest +6,5; fire-crackling +6,3; birds-forest +4,8; storm-thunder +4,0; birds-dawn +2,4; …). Đã thử loại cửa sổ có xung: với mưa thì xung nằm ở mọi giây của file (loại sẽ mất 100%), nên không loại được. Giữ mức ≥ −21,5 theo §4 và gắn cờ cho lead; đo bằng engine thật cho thấy trần mềm chỉ lấy đi ≤ 1,4 dB (mục 7.1).
- Độ to K-weighted cao hơn RMS 2,5–8 dB (file sáng cao hơn), cùng quan sát với QA (`docs/progress/noize-qa.md`). Âm thuật toán hiện ở RMS −20 với `gainDb` catalog = 0, nên `gainDb` bản thu theo RMS (§4) để cùng mức. Nếu lead áp bảng `gainDb` K-weighted của QA vào catalog thì bảng đó **không còn đúng cho các âm dùng bản thu** (nó được hiệu chỉnh trên engine thuật toán, mà catalog `gainDb` vẫn áp lên cả lớp bản thu).
- `storm-thunder` bị loại 61 s (5 đoạn) là các tiếng sấm lớn, đúng ý: sấm do sự kiện thunder-N cấp; phần còn lại là mưa và ầm xa làm nền.
- Phát hiện bằng phổ (dải trầm-trung 125–1000 Hz nổi lên mà dải > 4 kHz không nổi theo) chỉ thấy **2 chỗ**: `rain-forest` 41,75–43,25 s và `river-babbling` 8,25–10,25 s (có thể là va chạm, xe hay tiếng người); đã loại, chưa nghe lại nên chưa biết đó có thật là tạp âm. Các bản thu khác không có cửa sổ trầm-trung trội. Thêm loại theo đỉnh: `storm-downpour` 6,5 s (tiếng sấm xa), `wind-trees` 8 s, `waterfall` 4 s.
- **Cave** đổi `kind` từ texture sang **oneshot**: dùng làm kho sự kiện (cave-echo 57 lát, cave-natural 198 lát). Cả hai có hệ số đỉnh ~ 30 dB (đỉnh −0,4 dBFS, RMS −34): mức trung bình của chuỗi giọt thấp hơn −20 nhiều (mục 4).
- **Bowl:** bowl-1 gốc 158,7 Hz; bowl-2 gốc 316,3 Hz (đúng một quãng tám trên, lệch 6 cent); đỉnh 889 Hz của bowl-2 là hài thứ 2,8. Cắt cuối ở −30 dB dưới đỉnh: 39,3 s và 25,8 s (file gốc 65 s và 40 s).
- **Sóng:** chu kỳ trong khoảng 4,1–14,5 s (trung vị 7,3 và 7,0 s). `period` 4–20 s phải kết hợp chọn chu kỳ và `rate` (mục 3).

## 3. 23 âm dùng bản thu

Mọi id, engine/variant, tham số có nhãn giữ nguyên. Mọi tham số có nhãn đều nối với ít nhất một điều khiển đổi tiếng (test `testEveryLabelledParamChangesAControl`, và đo bằng engine thật ở mục 7.2). Cột mức và đỉnh là **số đo bằng engine bản thu thật** ở tham số mặc định (mục 7.1; RMS có cổng cho âm thưa), không phải dự đoán.

| âm | nguồn | tham số có nhãn → điều khiển | RMS (dBFS) | RMS có cổng | đỉnh (dBFS) | ghi chú |
|---|---|---|---|---|---|---|
| rain_light | bed rain-forest → rain-heavy | intensity → bedPosition, gainDb; distance → gainDb, lowpassHz, wet | -21.0 | -20.9 | -1.0 |  |
| rain_leaves | bed rain-forest → rain-heavy | intensity → bedPosition, gainDb, tilt; distance → gainDb, lowpassHz, wet | -20.6 | -20.6 | -1.0 |  |
| rain_heavy | bed rain-forest → rain-heavy → storm-downpour | intensity → bedPosition, gainDb; distance → gainDb, lowpassHz, wet | -20.1 | -20.1 | -2.6 |  |
| rain_tent | bed rain-tent | intensity → gainDb, tilt; distance → gainDb, lowpassHz | -21.3 | -21.3 | -1.0 | mất 1,4 dB do trần (crest cao) |
| thunder_distant | bed storm-thunder; sự kiện thunder-1, thunder-2, thunder-3, thunder-4, thunder-5, thunder-6 | interval → eventsPerMinute; intensity → eventGainDb, lowpassHz | -20.9 | -21.0 | -1.0 | mức theo RMS có cổng; lặp 0,971, xem 7.4 |
| stream | bed river-flowing → river-babbling → waterfall | flow → bedPosition, gainDb, tilt | -21.1 | -21.0 | -1.3 |  |
| waterfall | bed river-babbling → waterfall | flow → bedPosition, gainDb, tilt | -19.9 | -19.9 | -3.1 |  |
| ocean_waves | bed ocean-gentle → ocean-waves | period → cycleSeconds, rate; size → bedPosition, gainDb | -20.2 | -20.4 | -1.1 |  |
| distant_surf | bed ocean-gentle → ocean-waves | period → cycleSeconds, rate; size → bedPosition, gainDb | -20.5 | -20.6 | -2.5 | bù −4,7 dB cho bộ vang `wet` |
| cave_drips | sự kiện cave-echo, cave-natural | rate → eventsPerMinute; space → lowpassHz, wet | -29.6 | -27.5 | -1.0 | thấp hơn mục tiêu ~9 dB, xem 7.4 |
| wind_soft | bed wind-trees → wind-howling | strength → bedPosition, gainDb; gustiness → gainDb, motionDb | -20.1 | -20.1 | -3.3 |  |
| wind_forest | bed wind-trees → wind-howling | strength → bedPosition, gainDb; gustiness → gainDb, motionDb | -20.1 | -20.1 | -2.7 |  |
| wind_strong | bed wind-trees → wind-howling | strength → bedPosition, gainDb; gustiness → gainDb, motionDb | -20.7 | -20.8 | -1.9 |  |
| wind_mountain | bed wind-trees → wind-howling | strength → bedPosition, gainDb; gustiness → gainDb, motionDb | -19.7 | -19.8 | -1.4 |  |
| campfire | bed fire-forest → fire-crackling | crackle → bedPosition, tilt | -20.5 | -20.5 | -1.0 |  |
| fireplace | bed fire-forest → fire-crackling | crackle → bedPosition, tilt | -20.3 | -20.4 | -1.0 |  |
| crickets | bed crickets-close → crickets-night | density → bedPosition, gainDb; pitchHz → rate | -19.9 | -19.9 | -5.1 |  |
| night_insects | bed crickets-close → crickets-night | density → bedPosition, gainDb; pitchHz → rate | -20.0 | -20.0 | -4.8 |  |
| birds_morning | bed birds-forest → birds-dawn | density → bedPosition, gainDb | -20.5 | -20.6 | -1.0 |  |
| birds_forest | bed birds-forest → birds-dawn | density → bedPosition, gainDb | -20.2 | -20.2 | -1.0 |  |
| wind_chimes | bed chimes | wind → gainDb, motionDb; rootHz → rate | -20.9 | -21.0 | -1.0 |  |
| singing_bowl | sự kiện bowl-1, bowl-2 | rootHz → rate; interval → eventsPerMinute | -21.0 | -20.5 | -1.3 | mức theo RMS có cổng; lặp 1,000, xem 7.4 |
| tanpura | bed tanpura; overlay thuật toán | rootHz → rate; tempo → overlayDb | -19.9 | -19.9 | -6.8 | `tempo` qua overlay, xem 7.4 |

Quy ước ánh xạ:

- Mọi chênh gain theo tham số đều **tương đối so với mặc định** của từng âm (bằng 0 ở giá trị mặc định), để âm khởi đầu ở mức chuẩn rồi mới đổi theo thanh chỉnh. Hằng số bù `gainDb` được chỉnh theo số đo thật ở mục 7.1 (từ −4,7 đến +1,5 dB).
- `curve: "log"` của engine là nội suy log(output) tuyến tính theo input (đã đọc code của noize-engine), nên `interval → eventsPerMinute` chỉ xấp xỉ 60/interval: mặc định đúng (thunder 1,05 lần/phút; bowl 3,45 lần/phút), đầu mút lệch (interval 15 s thành 1,5 lần/phút thay vì 4; interval 4 s thành 4,5 lần/phút thay vì 15). Nếu cần chính xác: đề xuất thêm `curve: "recip"` (output = k/input) vào hợp đồng, xem `docs/CONTRACT-CHANGES.md`.
- Cao độ: bowl `rate = rootHz/158,7` (bowl-2 lên đúng một quãng tám so với bowl-1); tanpura `rate = rootHz/155,6` (cùng tên nốt Eb với 77,8 Hz nhưng một quãng tám trên, để mặc định 130,8 Hz ra rate 0,84 thay vì 1,68); chimes và dế dùng `rate` **tương đối** (đúng 1,0 ở mặc định) vì nhãn Hz của engine thuật toán không trùng cao độ thật của bản thu (dế đêm thật ở 6,1 kHz, dế gần 4,35 kHz).
- **thunder_distant:** thêm nền `storm-thunder` (đã loại các cú sấm lớn) hạ 12 dB, sự kiện được cộng lại: `gainDb −12`, `eventGainDb +23` (đã chỉnh theo số đo thật, đưa RMS có cổng về −21,0) rồi ±theo `intensity`, để giữa hai tiếng sấm không im lặng chết. Xóa mục `beds` là bỏ nền.
- **tanpura:** `rootHz → rate`; `tempo` không có tương đương trong bản thu (không đổi được nhịp gảy mà giữ cao độ), nên `tempo → overlayDb` đưa engine tanpura thuật toán chạy kèm: tắt khi tempo ≤ 0,4, vào dần tới −1 dB ở tempo 1. Ở mặc định (0,5) overlay đã nhỏ hơn −50 dB tức là chỉ nghe bản thu; kéo tempo lên mới nghe thêm tiếng gảy tổng hợp.
- **cave_drips:** `rate` 0,2–10 giọt/giây → `eventsPerMinute = 60·rate` (12–600) chính xác; `space → wet` và `lowpassHz`.
- **wind_chimes:** `wind → gainDb, motionDb`; bản thu chimes là một nền (không đổi được số lần chạm), `rootHz → rate` tương đối.
- Gió, sóng, mưa, lửa, nước, chim, dế khác nhau giữa các âm cùng engine ở **khoảng chạy của bedPosition** (ví dụ `rain_light` chỉ đi tới 0,7 trên trục, `rain_heavy` có 3 bed) và ở hằng số `tilt`/`lowpassHz`.

### Âm không dùng bản thu

Mọi âm trong bảng §5 của docs/10 đều có mục `sounds`; không âm nào bị trả về thuật toán. Âm còn lại (ồn màu, tin_roof, window, fountain, lake, after_rain, …) giữ thuật toán như §5. Ba chỗ cần chủ nhân nghe và quyết nằm ở mục 7.3.

## 4. Dự đoán "chỉnh được" bằng mô hình (trước khi có engine)

Mô hình: so min và max của từng tham số có nhãn (các tham số khác ở mặc định). Ngưỡng §6: mức ≥ 1,5 dB, hoặc trọng tâm phổ ≥ 15%, hoặc tần suất sự kiện ≥ 30%; với sóng dùng thêm độ dài chu kỳ nghe được. Tham số điều khiển bằng `motionDb` và `wet` không có số dự đoán nên đã được ghép với `gainDb` hoặc lọc để chắc chắn có tác dụng đo được.

| âm | tham số | Δ mức (dB) | Δ trọng tâm phổ (%) | Δ tần suất sự kiện (%) | Δ độ dài chu kỳ nghe được (%) | đạt §6 |
|---|---|---|---|---|---|---|
| rain_light | intensity (0→1) | 9.3 | 63 | 0 | 0 | có |
| rain_light | distance (0→1) | 5.4 | 129 | 0 | 0 | có |
| rain_leaves | intensity (0→1) | 9.8 | 122 | 0 | 0 | có |
| rain_leaves | distance (0→1) | 6.1 | 139 | 0 | 0 | có |
| rain_heavy | intensity (0→1) | 9.6 | 26 | 0 | 0 | có |
| rain_heavy | distance (0→1) | 5.8 | 92 | 0 | 0 | có |
| rain_tent | intensity (0→1) | 8.1 | 61 | 0 | 0 | có |
| rain_tent | distance (0→1) | 5.4 | 83 | 0 | 0 | có |
| thunder_distant | interval (15→240) | 5.1 | 4 | 500 | 0 | có |
| thunder_distant | intensity (0→1) | 6.0 | 32 | 0 | 0 | có |
| stream | flow (0→1) | 4.9 | 92 | 0 | 0 | có |
| waterfall | flow (0→1) | 7.5 | 60 | 0 | 0 | có |
| ocean_waves | period (4→20) | 0.0 | 40 | 0 | 351 | có |
| ocean_waves | size (0→1) | 4.5 | 9 | 0 | 0 | có |
| distant_surf | period (4→20) | 0.0 | 35 | 0 | 336 | có |
| distant_surf | size (0→1) | 4.4 | 9 | 0 | 0 | có |
| cave_drips | rate (0.2→10) | 17.0 | 0 | 4900 | 0 | có |
| cave_drips | space (0→1) | 0.5 | 50 | 0 | 0 | có |
| wind_soft | strength (0→1) | 7.9 | 161 | 0 | 0 | có |
| wind_soft | gustiness (0→1) | 3.0 | 0 | 0 | 0 | có |
| wind_forest | strength (0→1) | 7.9 | 88 | 0 | 0 | có |
| wind_forest | gustiness (0→1) | 3.0 | 0 | 0 | 0 | có |
| wind_strong | strength (0→1) | 7.8 | 1802 | 0 | 0 | có |
| wind_strong | gustiness (0→1) | 3.0 | 0 | 0 | 0 | có |
| wind_mountain | strength (0→1) | 7.9 | 1495 | 0 | 0 | có |
| wind_mountain | gustiness (0→1) | 3.0 | 0 | 0 | 0 | có |
| campfire | crackle (0→1) | 1.3 | 320 | 0 | 0 | có |
| fireplace | crackle (0→1) | 1.7 | 178 | 0 | 0 | có |
| crickets | density (0→1) | 7.9 | 69 | 0 | 0 | có |
| crickets | pitchHz (2000→8000) | 0.0 | 73 | 0 | 0 | có |
| night_insects | density (0→1) | 7.9 | 65 | 0 | 0 | có |
| night_insects | pitchHz (2000→8000) | 0.0 | 73 | 0 | 0 | có |
| birds_morning | density (0→1) | 6.0 | 8 | 0 | 0 | có |
| birds_forest | density (0→1) | 6.0 | 7 | 0 | 0 | có |
| wind_chimes | wind (0→1) | 8.0 | 0 | 0 | 0 | có |
| wind_chimes | rootHz (200→1200) | 0.0 | 208 | 0 | 0 | có |
| singing_bowl | rootHz (50→800) | 0.0 | 300 | 0 | 0 | có |
| singing_bowl | interval (4→120) | 9.5 | 0 | 800 | 0 | có |
| tanpura | rootHz (60→1000) | 0.0 | 183 | 0 | 0 | có |
| tanpura | tempo (0→1) | 2.5 | 0 | 0 | 0 | có |

## 5. Test tĩnh (`RecordingManifestTests`, 8 test, xanh)

1. Manifest giải mã được bằng `RecordingManifest`; đủ 30 mục, mỗi file mp3 có và chỉ có một mục.
2. `rec` trong `beds` có kind texture/cycles; trong `events` có kind oneshot; `at` tăng dần trong 0…1; không có bản thu nào không được dùng.
3. Mọi `param` trong `map` và `overlay` có trong engine của âm trong catalog.
4. Mỗi `map` có hai input tăng dần và hai output; `log` cần output > 0; output nằm trong miền của điều khiển.
5. Mỗi tham số có nhãn làm đổi ít nhất một điều khiển giữa min và max.
6. Mặc định trung hòa: gain lớp ≤ 3 dB (trừ âm có cả nền và sự kiện), `rate` 0,7–1,45, lowpass ≥ 1500 Hz, âm sự kiện có `eventsPerMinute` > 0 và gain ròng sự kiện ≤ 6 dB.
7. `trim`, `exclude`, `cuts` nhất quán với từng file (độ dài file lấy từ `AVAudioFile.length`): `cuts` tăng dần nằm trong `trim`, texture không có cuts, cycles có cuts và chu kỳ ≥ 4 s, `exclude` tăng dần không chồng, đoạn texture và crossfade hợp lý.
8. Bản thu có cao độ khai báo `rootHz`.

Đã thử phá manifest (sai tên tham số, bed trỏ nhầm file oneshot, cuts đảo thứ tự): test báo lỗi đúng chỗ; đã khôi phục.

## 6. Ghi chú cho engine và lead

- **Cycles + exclude:** chu kỳ là đoạn giữa hai `cuts` kề nhau và bị bỏ nếu giao với `exclude`. Công cụ kéo `exclude` của cycles ra tới đáy gần nhất nên điều này khớp (planner của noize-engine đã làm đúng: "cycles between adjacent cuts that lie inside one usable span").
- **Oneshot có cuts (cave):** mỗi lát giữa hai cuts kề nhau là một sự kiện; điểm cuối của `cuts` là hết vùng dùng, nên có lát cuối. Mỗi lát gồm giọt và đuôi vang tới giọt kế (0,15–5 s).
- **overlay `{}` của tanpura:** engine thuật toán chạy kèm với tham số của lớp (rootHz, tempo) và `overlayDb` do `tempo` điều khiển; ≤ −60 dB là tắt.
- `rate` luôn là hệ số phát lại (kẹp 0,5–2); `rootHz` của bản thu chỉ là số liệu để tính ánh xạ (engine không cần dùng).
- Bản thu có nền ngắn nhất: chimes (67 s dùng được), bowl-2 (26 s mỗi sự kiện). Không lặp §6 đo bằng 10 phút render ở bước 4.
- `CREDITS.md` bổ sung cột "Dùng cho âm". Không sửa mp3, catalog, hợp đồng.

## 7. Bước 4: đo bằng engine thật

Công cụ: `scripts/audit-recordings.sh` (test `RecordingEngineAudit`, `@testable import NoizeAudio`, Release, ~4 phút cho cả 4 giai đoạn). Mỗi âm được dựng như `NoizeAudioEngine` dựng lớp (`makeRecordedGenerator`, seed `LayerSeed.make`), 48 kHz, feeder chạy mỗi 100 ms âm thanh. Đọc `recordings.json` trực tiếp từ nguồn nên không phụ thuộc bản copy trong bundle. Lọc: `NOIZE_AUDIT_ONLY=a,b`, `NOIZE_AUDIT_STAGES=level,adjust,seams,repeat`, `NOIZE_AUDIT_DROP=wet,lowpassHz` (bỏ một loại điều khiển để xem nó góp bao nhiêu). Kết quả ghi `build/recording-audit/{level,adjust,seams,repeat}.md`. Không ghi file âm.

### 7.1 Mức và đỉnh ở tham số mặc định (60 s, sau 2 s đầu)

"Mất do trần" là mức mà trần mềm −1 dBFS của engine lấy đi (so với cùng âm hạ 12 dB rồi cộng lại): đo méo do đỉnh cao. "Mẫu > 0,7" là phần mẫu nằm trong đoạn gập của trần.

| âm | RMS | RMS có cổng | K-weighted | đỉnh | mẫu > 0,7 (%) | mất do trần (dB) | underrun |
|---|---|---|---|---|---|---|---|
| birds_forest | -20.2 | -20.2 | -13.7 | -1.0 | 0.05 | 0.0 | 0 |
| birds_morning | -20.5 | -20.6 | -14.2 | -1.0 | 0.07 | 0.0 | 0 |
| campfire | -20.5 | -20.5 | -17.9 | -1.0 | 0.05 | 0.1 | 0 |
| cave_drips | -29.6 | -27.5 | -22.2 | -1.0 | 0.01 | 0.0 | 0 |
| crickets | -19.9 | -19.9 | -13.6 | -5.1 | 0.00 | -0.0 | 0 |
| distant_surf | -20.5 | -20.6 | -17.9 | -2.5 | 0.00 | -0.0 | 0 |
| fireplace | -20.3 | -20.4 | -18.3 | -1.0 | 0.01 | 0.0 | 0 |
| night_insects | -20.0 | -20.0 | -13.8 | -4.8 | 0.00 | -0.0 | 0 |
| ocean_waves | -20.2 | -20.4 | -17.0 | -1.1 | 0.00 | 0.0 | 0 |
| rain_heavy | -20.1 | -20.1 | -15.5 | -2.6 | 0.00 | -0.0 | 0 |
| rain_leaves | -20.6 | -20.6 | -15.8 | -1.0 | 0.06 | 0.1 | 0 |
| rain_light | -21.0 | -20.9 | -16.7 | -1.0 | 0.15 | 0.3 | 0 |
| rain_tent | -21.3 | -21.3 | -17.2 | -1.0 | 0.34 | 1.4 | 0 |
| singing_bowl | -21.0 | -20.5 | -15.2 | -1.3 | 0.00 | 0.0 | 0 |
| stream | -21.1 | -21.0 | -17.2 | -1.3 | 0.00 | 0.0 | 0 |
| tanpura | -19.9 | -19.9 | -18.4 | -6.8 | 0.00 | -0.0 | 0 |
| thunder_distant | -20.9 | -21.0 | -13.4 | -1.0 | 0.32 | 0.4 | 0 |
| waterfall | -19.9 | -19.9 | -15.8 | -3.1 | 0.00 | -0.0 | 0 |
| wind_chimes | -20.9 | -21.0 | -15.7 | -1.0 | 0.06 | 0.0 | 0 |
| wind_forest | -20.1 | -20.1 | -15.8 | -2.7 | 0.00 | -0.0 | 0 |
| wind_mountain | -19.7 | -19.8 | -19.5 | -1.4 | 0.12 | 0.0 | 0 |
| wind_soft | -20.1 | -20.1 | -15.6 | -3.3 | 0.00 | -0.0 | 0 |
| wind_strong | -20.7 | -20.8 | -21.0 | -1.9 | 0.01 | 0.0 | 0 |

- **Đỉnh:** 23/23 ≤ −1 dBFS (trần của engine). **Méo do trần nhỏ:** mất tối đa 1,4 dB ở `rain_tent`, ≤ 0,4 dB ở mọi âm khác; chỉ 0,34% mẫu trở xuống chạm đoạn gập. Nên **không hạ `gainDb`** các bản thu crest cao (rain-forest, fire-crackling…) như engine nhắc: mức mất vì trần là nhỏ, hạ thêm chỉ làm âm nhỏ đi.
- **Mức −20 ± 1,5:** 22/23 đạt. Với âm thưa dùng RMS có cổng: `singing_bowl` −20,5, `thunder_distant` −21,0. Riêng **`cave_drips` −29,6 (RMS có cổng −27,5)** hụt 8–9 dB (xem 7.3).
- Điều chỉnh sau khi đo: `distant_surf` −4,7 dB (bộ vang `wet` 0,48 cộng thêm 4,7 dB với sóng nên bù lại; tắt `wet` thì ra −20,5); `birds_*` +1,0, `campfire`/`fireplace` +0,8, `wind_chimes` +1,0, `rain_tent` +1,5, `wind_mountain` −0,7, `wind_strong` −0,5, `thunder_distant` sự kiện +7 dB (nền −12, sự kiện +23), `singing_bowl` sự kiện +3,2 dB. Không có underrun ở bất kỳ âm nào.

### 7.2 Chỉnh được (§6): 20 s min và max của từng tham số có nhãn

Sự kiện đếm trên 160 s; chu kỳ sóng đếm số chỗ nối cycles trong 120 s. Đạt khi ΔRMS ≥ 1,5 dB, hoặc Δ trọng tâm ≥ 15%, hoặc Δ sự kiện ≥ 30%, hoặc Δ chu kỳ ≥ 30%, hoặc Δ dao động mức ≥ 1,5 dB. **40/40 tham số đạt.**

| âm | tham số | ΔRMS (dB) | Δ trọng tâm (%) | Δ sự kiện (%) | Δ chu kỳ (%) | Δ dao động mức (dB) | đạt |
|---|---|---|---|---|---|---|---|
| birds_forest | density (0.0→1.0) | 3.7 | 1 | 0 | 0 | 2.7 | có |
| birds_morning | density (0.0→1.0) | 6.3 | 2 | 0 | 0 | 1.6 | có |
| campfire | crackle (0.0→1.0) | 1.9 | 226 | 0 | 0 | 0.7 | có |
| cave_drips | rate (0.2→10.0) | 44.1 | 38 | 95 | 0 | 85.0 | có |
| cave_drips | space (0.0→1.0) | 4.9 | 33 | 0 | 0 | 78.5 | có |
| crickets | density (0.0→1.0) | 7.6 | 32 | 0 | 0 | 0.6 | có |
| crickets | pitchHz (2000.0→8000.0) | 0.1 | 71 | 0 | 0 | 0.9 | có |
| distant_surf | period (4.0→20.0) | 0.9 | 24 | 0 | 38 | 0.2 | có |
| distant_surf | size (0.0→1.0) | 5.2 | 11 | 0 | 7 | 2.3 | có |
| fireplace | crackle (0.0→1.0) | 1.6 | 120 | 0 | 0 | 0.5 | có |
| night_insects | density (0.0→1.0) | 7.9 | 33 | 0 | 0 | 2.1 | có |
| night_insects | pitchHz (2000.0→8000.0) | 0.0 | 72 | 0 | 0 | 0.1 | có |
| ocean_waves | period (4.0→20.0) | 2.2 | 22 | 0 | 39 | 0.6 | có |
| ocean_waves | size (0.0→1.0) | 8.0 | 19 | 0 | 13 | 1.5 | có |
| rain_heavy | intensity (0.0→1.0) | 8.6 | 38 | 0 | 0 | 1.0 | có |
| rain_heavy | distance (0.0→1.0) | 2.5 | 124 | 0 | 0 | 0.1 | có |
| rain_leaves | intensity (0.0→1.0) | 10.5 | 118 | 0 | 0 | 0.5 | có |
| rain_leaves | distance (0.0→1.0) | 1.6 | 182 | 0 | 0 | 0.2 | có |
| rain_light | intensity (0.0→1.0) | 8.8 | 70 | 0 | 0 | 0.4 | có |
| rain_light | distance (0.0→1.0) | 0.5 | 143 | 0 | 0 | 0.3 | có |
| rain_tent | intensity (0.0→1.0) | 6.4 | 47 | 0 | 0 | 0.7 | có |
| rain_tent | distance (0.0→1.0) | 4.2 | 79 | 0 | 0 | 0.7 | có |
| singing_bowl | rootHz (50.0→800.0) | 3.9 | 198 | 8 | 0 | 35.8 | có |
| singing_bowl | interval (4.0→120.0) | 4.1 | 88 | 87 | 0 | 1.9 | có |
| stream | flow (0.0→1.0) | 5.3 | 73 | 0 | 0 | 0.2 | có |
| tanpura | rootHz (60.0→1000.0) | 0.7 | 79 | 0 | 0 | 0.8 | có |
| tanpura | tempo (0.0→1.0) | 4.2 | 220 | 0 | 0 | 0.7 | có |
| thunder_distant | interval (15.0→240.0) | 0.0 | 0 | 83 | 0 | 0.0 | có |
| thunder_distant | intensity (0.0→1.0) | 5.8 | 37 | 0 | 0 | 0.6 | có |
| waterfall | flow (0.0→1.0) | 7.5 | 43 | 0 | 0 | 0.8 | có |
| wind_chimes | wind (0.0→1.0) | 7.2 | 4 | 0 | 0 | 0.1 | có |
| wind_chimes | rootHz (200.0→1200.0) | 0.5 | 230 | 0 | 0 | 1.8 | có |
| wind_forest | strength (0.0→1.0) | 7.5 | 28 | 0 | 0 | 0.3 | có |
| wind_forest | gustiness (0.0→1.0) | 3.6 | 4 | 0 | 0 | 0.2 | có |
| wind_mountain | strength (0.0→1.0) | 9.2 | 1083 | 0 | 0 | 2.4 | có |
| wind_mountain | gustiness (0.0→1.0) | 2.3 | 4 | 0 | 0 | 0.2 | có |
| wind_soft | strength (0.0→1.0) | 7.6 | 54 | 0 | 0 | 0.5 | có |
| wind_soft | gustiness (0.0→1.0) | 3.0 | 1 | 0 | 0 | 0.9 | có |
| wind_strong | strength (0.0→1.0) | 7.8 | 1154 | 0 | 0 | 2.9 | có |
| wind_strong | gustiness (0.0→1.0) | 3.1 | 7 | 0 | 0 | 0.4 | có |

### 7.3 Chỗ nối mượt (§6) và không lặp 10 phút

Chỗ nối: mọi seam trong 120 s ở mọi bed; dip của cửa sổ 50 ms so với 2 s quanh nó, so với chính nội dung đó ở nơi không có seam (cách của engine); bước nhảy mẫu lớn nhất ở seam không vượt bước nhảy toàn bộ. **Tất cả bed đạt** sau khi tăng crossfade `birds-dawn` từ 0,5 lên 1,0 s và `fire-forest` từ 0,25 lên 0,5 s (hai bed này từng vượt ngưỡng dip 0,3–0,6 dB).

| âm | bed | số chỗ nối | dip chỗ nối (trung vị, dB) | dip nội dung (trung vị) | sâu nhất | p95 nội dung | so với ±150 ms | bước nhảy lớn nhất ở nối / toàn bộ | đạt |
|---|---|---|---|---|---|---|---|---|---|
| birds_forest | 0 | 15 | 0.42 | 1.73 | 6.83 | 9.32 | 2.51 | 0.349 / 1.066 | có |
| birds_forest | 1 | 14 | -1.39 | 1.77 | 6.71 | 9.28 | 7.70 | 0.819 / 1.066 | có |
| birds_morning | 0 | 13 | 2.90 | 2.33 | 12.05 | 10.02 | 3.44 | 0.694 / 0.727 | có |
| birds_morning | 1 | 13 | 1.82 | 2.27 | 10.19 | 10.15 | 2.09 | 0.452 / 0.727 | có |
| campfire | 0 | 15 | -0.09 | 0.81 | 4.70 | 4.46 | 3.60 | 1.770 / 1.780 | có |
| campfire | 1 | 17 | 0.69 | 0.92 | 3.15 | 4.48 | 3.81 | 1.641 / 1.780 | có |
| crickets | 0 | 15 | 0.21 | 2.83 | 4.60 | 5.59 | 5.63 | 0.324 / 0.400 | có |
| crickets | 1 | 15 | -1.22 | 2.80 | 5.25 | 5.57 | 7.66 | 0.331 / 0.400 | có |
| distant_surf | 0 | 12 | 0.29 | 0.06 | 1.28 | 1.18 | 0.79 | 0.041 / 0.086 | có |
| distant_surf | 1 | 14 | 0.05 | 0.08 | 1.51 | 1.18 | 0.61 | 0.039 / 0.086 | có |
| fireplace | 0 | 17 | 0.59 | 0.40 | 3.54 | 3.64 | 5.02 | 0.557 / 0.942 | có |
| fireplace | 1 | 16 | -0.72 | 0.47 | 3.25 | 3.64 | 1.95 | 0.557 / 0.942 | có |
| night_insects | 0 | 15 | 0.34 | 0.43 | 2.68 | 2.00 | 0.69 | 0.292 / 0.421 | có |
| night_insects | 1 | 14 | -0.69 | 0.39 | 1.93 | 2.01 | 2.74 | 0.285 / 0.421 | có |
| ocean_waves | 0 | 13 | -0.13 | 0.14 | 0.75 | 1.44 | -0.43 | 0.181 / 0.358 | có |
| ocean_waves | 1 | 14 | 0.55 | 0.11 | 1.24 | 1.44 | 0.61 | 0.089 / 0.358 | có |
| rain_heavy | 1 | 21 | 0.02 | 0.04 | 1.47 | 0.75 | 1.00 | 0.204 / 0.466 | có |
| rain_heavy | 2 | 13 | -0.06 | 0.04 | 0.56 | 0.76 | 0.38 | 0.176 / 0.466 | có |
| rain_leaves | 0 | 20 | 0.46 | 0.49 | 3.08 | 2.52 | 4.16 | 0.442 / 0.877 | có |
| rain_leaves | 1 | 22 | 0.83 | 0.54 | 2.06 | 2.44 | 0.83 | 0.632 / 0.877 | có |
| rain_light | 0 | 21 | 1.15 | 1.32 | 4.48 | 3.77 | 1.52 | 0.552 / 0.980 | có |
| rain_light | 1 | 21 | 2.19 | 1.26 | 4.70 | 3.68 | 3.78 | 0.717 / 0.980 | có |
| rain_tent | 0 | 13 | 1.59 | 4.41 | 8.63 | 10.64 | 7.66 | 1.058 / 1.571 | có |
| stream | 0 | 14 | 1.10 | 0.52 | 3.25 | 2.26 | 3.55 | 0.297 / 0.652 | có |
| stream | 1 | 14 | -0.05 | 0.54 | 2.33 | 2.28 | 2.90 | 0.223 / 0.652 | có |
| tanpura | 0 | 18 | -0.46 | 0.39 | 1.97 | 2.53 | 0.41 | 0.044 / 0.056 | có |
| thunder_distant | 0 | 14 | 0.12 | 0.25 | 15.57 | 3.79 | 0.43 | 0.037 / 0.306 | có |
| waterfall | 0 | 13 | -0.29 | 0.01 | 0.86 | 0.81 | 0.73 | 0.487 / 0.713 | có |
| waterfall | 1 | 14 | 0.07 | 0.04 | 0.37 | 0.83 | 0.08 | 0.215 / 0.713 | có |
| wind_chimes | 0 | 16 | 0.25 | 2.15 | 13.33 | 10.48 | 2.85 | 0.188 / 1.159 | có |
| wind_forest | 0 | 18 | -0.07 | 0.10 | 0.90 | 0.95 | 0.60 | 0.176 / 0.420 | có |
| wind_forest | 1 | 19 | 0.15 | 0.10 | 2.02 | 1.00 | 0.54 | 0.198 / 0.420 | có |
| wind_mountain | 0 | 21 | -0.19 | 0.34 | 7.50 | 2.91 | 1.28 | 0.066 / 0.158 | có |
| wind_mountain | 1 | 20 | -0.31 | 0.44 | 3.34 | 3.09 | 1.79 | 0.066 / 0.158 | có |
| wind_soft | 0 | 20 | 0.10 | 0.07 | 1.10 | 0.83 | 0.29 | 0.189 / 0.369 | có |
| wind_soft | 1 | 19 | 0.29 | 0.03 | 0.90 | 0.94 | 0.63 | 0.238 / 0.369 | có |
| wind_strong | 0 | 19 | 0.99 | 0.57 | 5.49 | 3.25 | 3.13 | 0.037 / 0.080 | có |
| wind_strong | 1 | 20 | -0.64 | 0.60 | 4.59 | 3.27 | 2.06 | 0.039 / 0.080 | có |

Không lặp: 10 phút, 30 cửa sổ 20 s, tương quan chuẩn hóa lớn nhất giữa hai cửa sổ ở mọi độ trễ (4 kHz). **Bài học:** đoạn texture dài (6–14 s; tanpura 8–20 s) làm gió, chuông, tanpura vượt 0,9 (tanpura 1,000, wind_strong 0,96…), vì nguồn chỉ 67–83 s nên cùng một cơn giật lặp lại dưới dạng nguyên đoạn. Đoạn 3–8 s (gió 4–8, chuông 4–9, mưa 3–8, tanpura 4–8) hạ xuống 0,33–0,86.

| âm | tương quan lớn nhất giữa hai cửa sổ 20 s | underrun | đạt (< 0,9) |
|---|---|---|---|
| birds_forest | 0.593 | 0 | có |
| birds_morning | 0.490 | 0 | có |
| campfire | 0.486 | 0 | có |
| cave_drips | 0.897 | 0 | có |
| crickets | 0.456 | 0 | có |
| distant_surf | 0.767 | 0 | có |
| fireplace | 0.447 | 0 | có |
| night_insects | 0.677 | 0 | có |
| ocean_waves | 0.783 | 0 | có |
| rain_heavy | 0.619 | 0 | có |
| rain_leaves | 0.333 | 0 | có |
| rain_light | 0.433 | 0 | có |
| rain_tent | 0.670 | 0 | có |
| singing_bowl | 1.000 | 0 | KHÔNG |
| stream | 0.533 | 0 | có |
| tanpura | 0.684 | 0 | có |
| thunder_distant | 0.978 | 0 | KHÔNG |
| waterfall | 0.793 | 0 | có |
| wind_chimes | 0.733 | 0 | có |
| wind_forest | 0.543 | 0 | có |
| wind_mountain | 0.775 | 0 | có |
| wind_soft | 0.549 | 0 | có |
| wind_strong | 0.856 | 0 | có |

### 7.4 Cần chủ nhân quyết

1. **`singing_bowl` và `thunder_distant` lặp (1,000 và 0,971):** kho sự kiện nhỏ (2 tiếng chuông, 6 tiếng sấm) nên trong 10 phút cùng một tiếng được phát lại nguyên vẹn (cùng một bản thu, chỉ khác pan và ±3 dB). Đây không phải vòng lặp theo chu kỳ, nhưng tai nhận ra nếu nghe lâu. Cách giảm, thuộc engine: biến thiên cao độ nhẹ theo từng sự kiện (±2–3% `rate`), hoặc đảo/đổi kênh. Không làm được từ `recordings.json`.
2. **`cave_drips` thấp hơn các âm khác ~9 dB** (RMS −29,6, đỉnh −1): giọt hang thật có hệ số đỉnh ~30 dB; tăng nữa chỉ làm đỉnh giọt bị trần mềm cắt. Vẫn dùng bản thu theo yêu cầu của lead. Nếu muốn ngang các âm khác phải giữ thuật toán (xóa mục `cave_drips`), hoặc chấp nhận nghe nhỏ và tăng âm lượng lớp.
3. **`tanpura`:** `tempo` chỉ điều khiển qua lớp thuật toán chạy kèm (tắt dưới 0,4); ở mặc định chỉ nghe bản thu. `tempo` 1 thêm tiếng gảy tổng hợp, có thể nghe lệch phong cách với bản thu: cần chủ nhân nghe.
4. **Chưa nghe bằng tai:** mọi kết luận là số đo. Mức vang `wet`, độ tự nhiên của chỗ nối ở chim và lửa, độ giật của gió khi `gustiness` cao cần nghe.
