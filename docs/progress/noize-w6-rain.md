# Đợt 6 · nhóm RAIN: mưa nhẹ hết "mưa đá", thêm "Mưa sắp tạnh", kiểm sấm xa

Nhánh `wave6/rain` (từ `main` a9e8736). Góp ý #1, #2, #6 của docs/12. Phạm vi:
- `rain_light`: thay nền;
- `rain_ending`: âm mới, trước đây chạy engine dự phòng thuật toán;
- `thunder_distant`: kiểm mức và nhịp sấm.

Không đổi id, tham số, catalog, hợp đồng, engine NoizeAudio, `scenes.json`.

## Cách đo

Công cụ mới `Packages/NoizeKit/Tests/NoizeToolsTests/RecordingRainTests.swift`:
- render qua engine bản thu thật, nạp và cấp dữ liệu như `RecordingHomeTests`;
- 48 kHz, bỏ 2 s đầu;
- báo cáo chỉ chạy khi bật cờ và không ghi file âm.

```bash
NOIZE_RAIN_REPORT=1 tools/swift-test.sh <scratch>-release -c release --filter testRainReport
NOIZE_RAIN_ONLY=rain_light,after_rain   # chỉ các âm này
NOIZE_RAIN_PARAMS=intensity=1,distance=0 # ghi đè tham số catalog
NOIZE_RAIN_SECONDS=900                   # độ dài render (mặc định 120)
NOIZE_RAIN_MANIFEST=/abs/recordings.json # đo một manifest khác (ví dụ của main)
```

Các cột:
- **Nhô hạt** (`dropRise`) = p95 − p50 của mức dải 2–8 kHz, khung 256 mẫu (5,3 ms), tính bằng dB. Hạt to, cứng, gần làm số này cao; mưa lâm râm đều thì thấp.
- **Hạt/s**: số lần dải 2–8 kHz vọt lên ≥ 9 dB, cách nhau ít nhất 60 ms. Đây là số "tách" nghe được rõ.
- **Ấm**: năng lượng < 250 Hz so với 250 Hz–4 kHz.
- **Xì**: năng lượng 4–16 kHz so với 200 Hz–4 kHz.
- **Dao động**: p95 − p5 của mức trên cửa sổ 2 s.
- **Nóng**: % mẫu vượt −3 dBFS.
- **Render**: thời gian nằm trong `render` cho 60 s âm (luồng âm thanh).

Ba test chặn hồi quy, chỉ chạy ở Release hoặc khi `NOIZE_FULL_TESTS=1`:
- `testRainLightIsFineAndEvenNotHail`;
- `testRainEndingIsSparseColdAndUnlikeAfterRainAndRainLight`;
- `testDistantThunderKeepsItsSpacingAndLevel`.

## Mưa nhẹ (`rain_light`)

**Trước.** Ở mặc định (`intensity` 0,3), nền chính là `rain-porch-plants`: mưa hiên, hạt to, gần, rời. Chính hạt này làm chủ nhân nghe ra mưa đá.

**Sau.** Ba nền nối `bedPosition`, đều là mưa nhiệt đới:

| Vị trí | Bản thu | Đặc điểm |
|---|---|---|
| 0 | `rain-light-puddle` (felix.blume, rừng Amazon) | Mưa lâm râm rơi xuống đất và vũng nước, hạt rất nhỏ và dày |
| 0,55 | `rain-light-banana` (felix.blume, vườn chuối ở Veracruz) | Mưa nhẹ đều trên lá to, rất gần cảm giác mưa vườn ở Việt Nam |
| 1,0 | `rain-monsoon-muine` (đã có, mưa mùa ở Mũi Né) | Mưa vừa, đều |

Ánh xạ tham số:
- `intensity` → `bedPosition` 0…0,9, `gainDb` −3…+4, `motionDb` 3…5,5. Mưa phùn đi dần lên mưa vừa.
- `distance` → `gainDb` +1,2…−2,8, `lowpassHz` 16000…2500 (log), `wet` 0…0,5.

Bỏ `tilt` và `highpass` của bản cũ cho nhẹ CPU.

Đo trên render 120 s. Cột "trước" là `main` a9e8736:

| Tham số | Mức RMS | Đỉnh | Nóng | Trọng tâm (Hz) | Nhô hạt | Hạt/s | Ấm | Xì | Dao động |
|---|---|---|---|---|---|---|---|---|---|
| mặc định | −20,4 → −19,9 | −1,0 | 0,109 → 0,024 % | 1526 → 1719 | **6,8 → 3,6** | **2,90 → 0,24** | −8,2 → −11,9 | −10,8 → −9,8 | 4,4 → 2,9 |
| intensity 0 | −22,1 → −21,9 | −1,0 | | 1636 → 1801 | 6,2 → 3,1 | 2,25 → 0,20 | | | |
| intensity 1 | −14,6 → −14,5 | −1,0 | 0,356 → 0,095 % | 2344 → 2046 | 4,9 → 3,3 | 0,55 → 0,00 | | | |
| distance 0 | −19,7 → −19,0 | −1,0 | | 1891 → 1952 | 7,5 → 3,6 | | | | |
| distance 1 | −20,7 → −21,1 | −1,3 | | 900 → 999 | 6,0 → 4,3 | | | | |

Kết quả:
- Số hạt nhô rõ giảm từ 2,9/s xuống 0,24/s. Nhô hạt giảm một nửa. Mức dao động giảm.
- Render 60 s: 0,065 → 0,064 s.

**Chủ nhân nghe gì:**
- Ở mặc định nên là mưa lâm râm mịn, dày, đều, không còn hạt cứng gõ gần tai.
- Hơi sáng hơn bản cũ (trọng tâm 1719 Hz). Nếu thấy chói, kéo `distance` lên.
- Kéo `intensity` lên thì thành mưa vừa (Mũi Né) và to hơn khoảng 7 dB.
- Kéo `distance` lên thì mưa tối dần và có không gian.

## Mưa sắp tạnh (`rain_ending`, mới)

**Trước.** Âm này chưa có bản thu, nên chạy engine dự phòng `rain`/`light`: một lớp ồn mưa đều, không có tiếng tí tách (nhô hạt 3,6, hạt 0,03/s).

**Sau.** Gồm nền và sự kiện:

- Hai nền nối `bedPosition`:

  | Vị trí | Bản thu | Đặc điểm |
  |---|---|---|
  | 0 | `rain-ending-leaves` (kyles) | Giọt rơi trên lá ướt khi mưa gần tạnh, nền rất mỏng |
  | 1 | `rain-ending-drizzle` (morsine) | Mưa nhỏ còn rơi đều |

  Các đoạn có tiếng xe, tiếng người hoặc tiếng ù có cao độ đã loại bằng `exclude` hoặc cắt bỏ.
- Sự kiện: 99 giọt nước rơi vào máng xối, cắt rời từ `rain-ending-gutter` (majkanolan).
  - Pan ngẫu nhiên −0,8…0,8.
  - `speedSpread` 0,06 để mỗi giọt hơi khác cao độ.
  - `regularity` 0,2 để nhịp không đều mà cũng không dồn cục.
- Không có sấm, không có chim.
- `highpassHz` 200 và `width` 1,3 bỏ phần trầm ấm, cho cảm giác lạnh và thoáng.

Ánh xạ tham số:
- `intensity` = lượng mưa còn lại:
  - `bedPosition` 0…1, từ giọt lá sang mưa nhỏ;
  - `gainDb` −1,5…+2,5;
  - `eventsPerMinute` 10…36.
- `distance`:
  - `gainDb` +1,5…−2,5;
  - `eventGainDb` +3…−5, nên giọt máng xối xa thì nhỏ hẳn;
  - `lowpassHz` 14000…3000 (log);
  - `wet` 0,1…0,45;
  - `space` bật từ `distance` 0,5, lên tới 0,4 ở 1. Mặc định 0,4 nên `space` tắt ở mặc định, để tiết kiệm CPU.

Đo trên render 120 s. "Trước" là engine dự phòng ở `main`:

| Tham số | Mức RMS | Đỉnh | Nóng | Trọng tâm (Hz) | Nhô hạt | Hạt/s | Ấm | Xì | Render 60 s |
|---|---|---|---|---|---|---|---|---|---|
| mặc định | −20,5 → −20,3 | −1,3 → −1,0 | 0,001 → 0,198 % | 2644 → 2131 | **3,6 → 7,7** | **0,03 → 3,14** | −14,5 → −19,2 | −5,0 → −9,1 | 0,045 → 0,100 s |
| intensity 0 | −24,0 → −21,4 | | | | 2,7 → 9,3 | 0,07 → 4,44 | → −25,8 | | 0,081 s |
| intensity 1 | −15,8 → −15,8 | | | → 1730 | 4,1 → 3,8 | | | | 0,080 s |
| distance 0 | −19,7 → −20,0 | | | 3823 → 2770 | | | | | 0,099 s |
| distance 1 | −22,3 → −21,1 | | | 1290 → 1481 | | | | | 0,152 s (có `space`) |

So với hai âm gần nó, ở mặc định:

| Âm | Nhô hạt | Ấm | Ghi chú |
|---|---|---|---|
| `rain_light` | 3,6 | −11,9 | Mưa đều, không tí tách |
| `rain_ending` | 7,7 | −19,2 | Nền mỏng, giọt rời, lạnh hơn rain_light 7 dB ở dải trầm |
| `after_rain` | 24,5 | | Chỉ còn giọt đơn, có cao độ (tonal 6,0) |

Thêm về giọt máng xối:
- Ở mặc định có khoảng 13,5 giọt mỗi phút.
- Tắt giọt thì RMS gần như không đổi. Giọt chỉ thêm tiếng "tách" nổi lên (đỉnh khoảng −4 dBFS), không làm âm to lên.
- Nóng 0,2 % là do chính các giọt này. Audit: mất trần 0,9 dB, đạt.

**Chủ nhân nghe gì:**
- Nền mưa rất mỏng, lạnh, nghe giọt rơi trên lá, thỉnh thoảng có giọt máng xối kim loại "tách" ở trái hoặc phải.
- Nếu giọt máng xối quá to hoặc quá "kim loại", báo lại để hạ `eventGainDb`. Hiện mức mặc định là +4 dB, và giảm theo `distance`.
- `intensity` thấp thì gần tạnh hẳn (giọt lá, thưa). `intensity` cao thì còn mưa nhỏ đều và giọt dày hơn.

## Sấm xa (`thunder_distant`, kiểm)

**Catalog.** Lead đã đổi `interval` mặc định 60 → 45 s trên `main`. Không đổi bản thu.

**Vấn đề.** Với `regularity` 0 (khoảng cách theo phân bố mũ thuần), 15 phút có lúc hai tiếng sấm chỉ cách nhau 3,9 s. p10 của khoảng cách là 6,7 s, nên thỉnh thoảng nghe dồn thành tràng.

**Sửa.** `events.regularity` 0 → **0,45** (chỉ khóa này trong `thunder_distant`).
- Khoảng cách = trung bình × (0,45 + 0,55·Exp(1)). Hai tiếng sấm cách nhau ít nhất 0,45 × 45 ≈ 20 s.
- Nhịp trung bình giữ nguyên.

Đo trên render 900 s ở mặc định:

| | Số tiếng sấm | Cách nhau ngắn nhất | p10 | p50 | Nhiều nhất trong 60 s |
|---|---|---|---|---|---|
| trước (regularity 0) | 15 | 3,9 s | 6,7 s | | |
| sau (regularity 0,45) | 19 (1,3/phút) | 21,6 s | 23,9 s | 43,9 s | ≤ 3 (test chặn) |

**Mức.**
- Audit 60 s: RMS có cổng −20,9 dBFS, đạt −20 ± 1,5. Đỉnh −1,0. Nóng 0,32 %.
- Lưu ý cho lead: nền `storm-thunder` giữ mọi khối 100 ms trên cổng −50 dBFS. Vì vậy mức có cổng dài hạn bằng RMS thường, khoảng −23,5 dBFS trên 15 phút. Lý do: mỗi phút chỉ có khoảng 1,3 tiếng sấm, mà 60 s đầu của audit thường có sẵn một tiếng.
- Test đo theo quy ước audit (60 s đầu). Không đổi gì thêm vì chủ nhân chỉ xin "thêm chút sấm", và lead đã xử lý bằng `interval`.

**Seams.**
- Audit đo seams trên âm đã trộn nên tính cả đuôi tiếng sấm.
- Với `regularity` 0,4 audit báo FAIL giả: deepest 8,3 dB. Nền một mình (`NOIZE_AUDIT_DROP=eventGainDb`) chỉ có deepest 0,86 dB.
- Ở 0,45: deep 0, deepest 3,1 dB, đạt.

**Chủ nhân nghe gì:** sấm đều đặn hơn, khoảng 40–50 s một lần, không còn hai tiếng sát nhau.

## Nguồn

- Nguồn đầy đủ ở `Recordings/CREDITS.md`, mục "Đợt 6 · nhóm RAIN".
- Cả 5 bản là CC0 1.0, đã đối chiếu trên trang Freesound của từng âm. Dùng bản nghe thử HQ mp3, không mã hóa lại; bản nào cắt thì cắt đúng khung mp3.
- Dung lượng: thêm 11,3 MB (ngân sách 12 MB), bỏ `rain-porch-plants.mp3` 1,4 MB.

| File | Dung lượng |
|---|---|
| `rain-light-puddle.mp3` | 2,75 MB |
| `rain-light-banana.mp3` | 3,04 MB |
| `rain-ending-leaves.mp3` | 2,44 MB |
| `rain-ending-drizzle.mp3` | 1,97 MB |
| `rain-ending-gutter.mp3` | 1,10 MB |

**Ứng viên đã nghe đo và loại.** Đã đo khoảng 55 bản CC0. Một số bản loại tiêu biểu:

| Bản | Lý do loại |
|---|---|
| 669487 | Có tag "metallic", nghe tiếng gõ kim loại |
| 400178 | Tiếng côn trùng có cao độ kéo dài |
| 717841 | Ù xe phố |
| 139749 | Tiếng gõ đĩa trong nhà |
| `rain-forest` | Đã có, nhô hạt 10,0, quá rời cho mưa nhẹ |

## Kiểm theo docs/10 §6

Audit cuối chạy trên manifest cuối, chỉ ba âm này:

```bash
NOIZE_AUDIT_ONLY=thunder_distant,rain_light,rain_ending scripts/audit-recordings.sh
```

| Âm | Mức RMS / có cổng | Đỉnh | Nóng | Mất trần | Seams (deepest, deep) | Lặp 10 phút (worst r) | Underrun |
|---|---|---|---|---|---|---|---|
| rain_light | −19,9 / −19,9 | −1,0 | 0,03 % | 0,0 dB | 1,14 / 0,80 dB, 0 | 0,356 | 0 |
| rain_ending | −20,2 / −20,3 | −1,0 | 0,19 % | 0,9 dB | 4,49 / 4,16 dB, 0 | 0,527 | 0 |
| thunder_distant | −20,8 / −20,9 | −1,0 | 0,32 % | 0,4 dB | 3,13 dB, 0 | 0,641 | 0 |

Thanh chỉnh nào cũng đổi âm:

| Thanh chỉnh | ΔRMS | Δtrọng tâm | Δsự kiện |
|---|---|---|---|
| `rain_light.intensity` | 6,8 dB | 20 % | |
| `rain_light.distance` | 2,1 dB | 95 % | |
| `rain_ending.intensity` | 5,9 dB | 31 % | 73 % |
| `rain_ending.distance` | 1,1 dB | 92 % | |
| `thunder_distant.interval` | 5,2 dB | | 91 % |
| `thunder_distant.intensity` | 5,8 dB | 38 % | |

Full suite Release (`tools/swift-test.sh w6-rain-release -c release`):
- xanh, 536 test qua 4 lượt chạy, không cảnh báo biên dịch mới;
- benchmark 8 lớp: render thread 0,721 s CPU cho 60 s (< 0,8). Benchmark này dùng manifest fixture trong test nên không phụ thuộc thay đổi ở đây;
- benchmark thuật toán dự phòng: `rain_ending` 0,046 s cho 60 s.

## Việc cho lead

- `docs/10-BAN-THU.md` §5: đã sửa hai dòng `rain_light`/`rain_ending` và `thunder_distant`.
  - Câu đếm "còn 44" dưới bảng nay thành 45, vì có thêm `rain_ending` từ bản thu. Câu này để lead sửa khi gộp với PRUNE.
  - Dòng `rain_leaves` vẫn ghi theo bản cũ (thực tế có thêm `rain-leaves-close`). Ngoài phạm vi RAIN nên không sửa.
- `CREDITS.md`: sửa các dòng dùng chung `rain-forest`, `rain-heavy`, `rain-monsoon-muine` trong bảng "Dùng cho âm nào", và bỏ dòng `rain-porch-plants`. Các dòng này nằm gần dòng của nhóm ocean, nên có thể xung đột khi gộp với PRUNE. Nếu xung đột, giữ cả hai phía.
- Không có đề xuất hợp đồng. Không cần sửa catalog.
