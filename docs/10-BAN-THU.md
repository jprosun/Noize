# 10 · Bản thu thật và engine bản thu

Quyết định của chủ nhân ngày 14/12/2026: âm thuật toán nghe chưa tự nhiên. Âm nào có bản thu CC0 thì phát từ bản thu; âm không có bản thu, hoặc bản thu làm mất khả năng chỉnh, thì giữ thuật toán và nâng cho thật hơn. **Người dùng vẫn phải chỉnh được thông số như trước.**

## 1. Nguyên tắc

1. **Không đổi bề mặt.** Id âm, `engine`/`variant`, tham số có nhãn, `scenes.json`, mix đã lưu đều giữ nguyên. Chỉ đổi nguồn tiếng bên dưới.
2. **Mọi thanh chỉnh vẫn có tác dụng.** Mỗi tham số có nhãn của âm dùng bản thu phải đổi được tiếng nghe thấy (§6). Tham số nào bản thu không đáp ứng nổi thì dùng lớp thuật toán chạy kèm (`overlay`) hoặc giữ cả âm ở thuật toán.
3. **Không lặp nhận ra được.** Không phát vòng lặp nguyên file; ghép đoạn ngẫu nhiên (§3).
4. **Không bao giờ im lặng.** Thiếu file hoặc giải mã lỗi thì lớp đó chạy engine thuật toán như cũ, ghi log.
5. **Một thư mục data duy nhất:** `Packages/NoizeKit/Sources/NoizeAudio/Resources/Recordings/` gồm 30 file mp3, `recordings.json`, `CREDITS.md`. Không để file âm ở chỗ khác trong repo.

## 2. `recordings.json`

Kiểu Swift: `Packages/NoizeKit/Sources/NoizeAudio/Contracts/RecordingContracts.swift` (hợp đồng, lead sở hữu). Tóm tắt:

- `recordings[recID]`: `file`, `kind` (`texture` nền đều · `cycles` có chu kỳ như sóng · `oneshot` sự kiện), `gainDb`, `trim`, `segmentSeconds`, `crossfadeSeconds`, `cuts`, `exclude`, `rootHz`, `speedSpread` (tùy chọn, đợt 5: oneshot phát ở tốc độ 1 ± spread, 0…0,1, bỏ trống = 0,03; bản thu có cao độ rõ ≤ 0,003).
- `sounds[soundID]`: `beds` (các bản thu nền, mỗi bản có vị trí `at` trên trục `bedPosition`), `events` (kho sự kiện), `overlay` (chạy kèm engine thuật toán của chính âm đó), `controls`.
- `controls`: danh sách điều khiển chung. Mỗi điều khiển là hằng số (`value`) hoặc ánh xạ từ tham số catalog (`map`: `param`, `input [a,b]`, `output [x,y]`, `curve` lin/log/recip, kẹp ngoài miền). `recip`: output = k / input với k = output[0] · input[0], dùng khi tham số là khoảng cách giữa hai sự kiện (`interval` → `eventsPerMinute` đúng 60/interval ở mọi giá trị).

| Điều khiển | Ý nghĩa | Mặc định |
|---|---|---|
| `gainDb` | dB cộng cho cả lớp | 0 |
| `bedPosition` | 0…1 trên trục bed; trộn equal-power giữa hai bed kề | 0 |
| `lowpassHz`, `highpassHz` | lọc, đổi mượt | tắt |
| `tilt` | −1 trầm … +1 sáng (cặp shelf ±6 dB) | 0 |
| `width` | 0 mono … 2 rộng | 1 |
| `wet` | 0…1 độ vang | 0 |
| `space` | 0…1 lượng gửi vào sảnh dài và rộng (`HallReverb`, T60 4,5 s, pre-delay 24 ms) sau `wet`; mix equal-power nên không đổi độ to; 0 = tắt, bit-exact như khi không khai báo (đợt 5) | 0 |
| `motionDb` | 0…12 dB dao động ngẫu nhiên chậm (cơn giật, xa gần) | 0 |
| `rate` | 0,5…2 tốc độ phát, đổi cao độ (âm có `rootHz`) | 1 |
| `cycleSeconds` | độ dài chu kỳ ưu tiên (sóng) | không ưu tiên |
| `eventsPerMinute`, `eventGainDb` | tần suất, mức sự kiện | 0, 0 |
| `overlayDb` | mức engine thuật toán chạy kèm; ≤ −60 = tắt | 0 khi có `overlay` |

Cùng một loại xuất hiện nhiều lần: các loại dB cộng dồn, loại khác lấy mục cuối. `gainDb` của catalog (hiệu chỉnh độ to) vẫn áp lên cả lớp sau cùng.

## 3. Engine bản thu (NoizeAudio)

- **Đọc file trên luồng nền**, không bao giờ trên luồng render. Luồng nền giải mã, chọn đoạn, làm crossfade rồi ghi vào ring buffer; luồng render chỉ đọc ring buffer và chạy DSP nhẹ (lọc, tilt, width, vang, gain). Dùng lại cách của `ImportedFeeder`/`ImportedLoopReader`/`FloatRingBuffer`.
- **texture:** mỗi đoạn bắt đầu ở vị trí ngẫu nhiên trong vùng dùng được (`trim` trừ `exclude`), dài ngẫu nhiên trong `segmentSeconds`, nối bằng crossfade equal-power. Không chọn lại vùng vừa phát trong một cửa sổ bằng 60% độ dài vùng dùng được (tối thiểu 30 giây, tối đa 5 phút), để một tiếng nổi bật (tiếng kêu, xe chạy qua, tiếng nước vỗ) chỉ quay lại sau khi phần lớn bản thu đã được phát.
- **cycles:** mỗi chu kỳ là đoạn giữa hai `cuts` kề nhau; xếp ngẫu nhiên, không lặp chu kỳ vừa phát; `cycleSeconds` làm chu kỳ có độ dài gần hơn được chọn thường hơn.
- **oneshot:** sự kiện là cả file hoặc từng lát giữa các `cuts`; thời điểm theo `eventsPerMinute` và `regularity`; mỗi sự kiện có pan ngẫu nhiên trong `pan` và mức lệch ±3 dB.
- **overlay:** tạo engine thuật toán bằng `GeneratorFactory.make` với engine/variant của âm, tham số của lớp cộng ghi đè trong `overlay`, trộn ở `overlayDb`.
- **Đổi tham số mượt:** mọi điều khiển đổi dần ít nhất 50 ms; `bedPosition` ít nhất 300 ms.
- **Nghe thử** (PreviewPlayer) dùng cùng nguồn.
- **Chọn nguồn:** khi tạo lớp, `sounds[soundID]` có trong manifest và nạp được mọi file liên quan thì dùng bản thu; ngược lại dùng `GeneratorFactory.make` như cũ.

## 4. Mức chuẩn

`RecordingSpec.gainDb` đưa bản thu về mức chuẩn trước khi áp điều khiển: texture và cycles về RMS −20 dBFS (đo trên vùng dùng được, sau 0,5 giây đầu); oneshot về đỉnh −6 dBFS. Ở tham số mặc định, âm dùng bản thu phải ra −20 ± 1,5 dBFS (âm thưa như sấm: active RMS), đỉnh ≤ −1 dBFS, giống âm thuật toán (04 mục hiệu chỉnh).

## 5. Ánh xạ đề xuất (noize-sound-recorded chốt)

| Âm | Bản thu | Tham số → điều khiển gợi ý |
|---|---|---|
| rain_light | đợt 6: rain-light-puddle, rain-light-banana, rain-monsoon-muine | intensity → bedPosition, gainDb, motionDb; distance → gainDb, lowpassHz, wet |
| rain_ending | đợt 6: nền rain-ending-leaves, rain-ending-drizzle + events rain-ending-gutter | intensity → bedPosition, gainDb, eventsPerMinute; distance → gainDb, eventGainDb, lowpassHz, wet, space |
| rain_leaves | rain-forest (+ rain-heavy ở cường độ cao) | intensity → bedPosition, gainDb, overlay giọt; distance → lowpassHz, wet |
| rain_heavy | rain-heavy, storm-downpour | như trên |
| rain_tent | rain-tent | intensity → gainDb, overlay; distance → lowpassHz |
| thunder_distant | events thunder-1…6 (+ nền storm-thunder nhỏ) | interval → eventsPerMinute; intensity → eventGainDb, lowpassHz; `regularity` 0,45 (đợt 6: hai tiếng sấm cách nhau ít nhất 0,45 × khoảng trung bình) |
| stream, waterfall | river-babbling, river-flowing, waterfall | flow → bedPosition, gainDb |
| ocean_waves | ocean-gentle, ocean-waves (cycles) | size → bedPosition, gainDb; period → cycleSeconds (distant_surf đã bỏ ở đợt 6) |
| cave_drips | events cave-drips (đợt 6: 381 giọt cắt rời từ 9 hang); nền cave-air-sandstone, cave-air-stream, cave-air-chamber | rate → eventsPerMinute; space → bedPosition, space (HallReverb), eventGainDb |
| wind_soft, wind_forest, wind_strong, wind_mountain | wind-trees, wind-howling | strength → bedPosition, gainDb; gustiness → motionDb |
| campfire, fireplace | fire-forest, fire-crackling | crackle → overlayDb (tiếng nổ thuật toán), tilt |
| crickets, night_insects | crickets-close, crickets-night | density → gainDb, bedPosition; pitchHz → rate (hẹp) |
| birds_morning, birds_forest | birds-dawn, birds-forest | density → bedPosition, gainDb |
| wind_chimes | chimes | wind → motionDb, gainDb; rootHz → rate |
| singing_bowl | events bell-bowl-1…3 (đợt 5: ba nhát của một chuông, `speedSpread` 0,0015) | interval → eventsPerMinute; rootHz → rate, highpassHz; width 0,8; space 0,45; `regularity` 0,85 và `eventGainDb` 3,4 từ đợt 6 (nhát cách nhau ít nhất 0,85 × khoảng gõ, không chồng lên đuôi còn to) |
| tanpura | tanpura | rootHz → rate; tempo: overlay hoặc giữ thuật toán |

Sau đợt 5 (docs/11), 45 âm phát từ bản thu (đợt 6, docs/12: bỏ distant_surf, thêm rain_ending, vẫn 45); ánh xạ chi tiết từng nhóm ở `docs/progress/noize-w5-*.md` và `recordings.json`. Âm còn lại giữ thuật toán: ồn màu (9), toàn bộ nhóm Tần số (16), rain_window, after_rain, underwater, aquarium, spaceship, temple_bell, gong, bamboo_chimes, các drone (om, warm, space, deep), kalimba, music_box, shush, heartbeat, womb.

## 6. Tiêu chí nghiệm thu

- **Chỉnh được:** với mỗi âm dùng bản thu và mỗi tham số có nhãn, render 20 giây ở min và max khác nhau đo được: RMS chênh ≥ 1,5 dB, hoặc trọng tâm phổ chênh ≥ 15%, hoặc tần suất sự kiện chênh ≥ 30%.
- **Không lặp:** render 10 phút; không cửa sổ 20 giây nào có tương quan chuẩn hóa ≥ 0,9 với một cửa sổ khác.
- **Chỗ nối mượt:** quanh mọi chỗ nối, RMS cửa sổ 50 ms không tụt quá 3 dB so với trung bình 2 giây xung quanh; không bước nhảy mẫu bất thường.
- **Mức:** theo §4.
- **Thời gian thực:** không cấp phát, khóa, log, IO trên luồng render; ring buffer cạn thì phát im lặng mượt và đếm lỗi, không treo.
- **Bộ nhớ:** 8 lớp bản thu cùng lúc tăng ≤ 80 MB.
- **CPU:** render offline 60 giây với 8 lớp nặng (trộn bản thu và thuật toán) < 0,8 giây ở Release trên Mac.
- **Dự phòng:** xóa một file khỏi bundle trong test → lớp đó chạy engine thuật toán, không im lặng.

## 7. Sở hữu

| Session | File |
|---|---|
| noize-engine (engine bản thu, hiệu năng) | `NoizeAudio/Engine/Recording*.swift` (mới), `LayerRuntime.swift`, `PreviewPlayer.swift`, `NoizeAudioEngine.swift` khi cần, `Tests/NoizeAudioTests/` |
| noize-sound-recorded (thiết kế âm bản thu) | `Resources/Recordings/recordings.json`, `Resources/Recordings/CREDITS.md`, `Tests/NoizeToolsTests/Recording*.swift`, `scripts/analyze-recordings.sh` |
| noize-sound-algo (nâng thuật toán) | `NoizeDSP/Engines/` của các âm giữ thuật toán, file mới trong `NoizeDSP/Primitives/`, `Tests/NoizeDSPTests/` liên quan |
| lead | `RecordingContracts.swift`, `Package.swift`, `project.yml`, file mp3, `catalog.json`, `scenes.json` |

Muốn đổi hợp đồng thì ghi `docs/CONTRACT-CHANGES.md`.
