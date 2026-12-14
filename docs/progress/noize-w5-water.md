# Đợt 5 · nhóm WATER: bớt xì xào, rõ tiếng nước

Nhánh `wave5/water`. Góp ý #12 (docs/11): "âm nước không rõ tiếng nước, bị tiếng xì xào át". Phạm vi: `stream`, `waterfall`,
`ocean_waves`, `distant_surf`, `cave_drips` (bản thu) và `fountain`, `lake_lapping`, `after_rain`, `underwater`, `aquarium`
(thuật toán). Không đổi id, tham số, catalog, hợp đồng, engine NoizeAudio, primitive dùng chung.

## Cách đo

Công cụ mới `Packages/NoizeKit/Tests/NoizeToolsTests/WaterHissReport.swift`. Chỉ chạy khi bật cờ và không ghi file âm.

```bash
NOIZE_WATER_HISS=1 tools/swift-test.sh <scratch>-release -c release --filter WaterHissReport
NOIZE_WATER_HISS=1 NOIZE_WATER_LAYERS=1 ...                  # thêm: mức từng lớp của engine thuật toán (debugLayers)
NOIZE_WATER_HISS=1 NOIZE_WATER_FILES=/abs/a.mp3,/abs/b.mp3 ... # đo file thô (ứng viên): cửa sổ 5 s và hệ số đỉnh
```

Mỗi âm render 60 s ở tham số catalog, 48 kHz, bỏ 2 s đầu. Âm bản thu chạy qua engine bản thu thật, giống `audit-recordings.sh`.

- **Xì xào** = 10·log10(năng lượng 4–16 kHz / năng lượng 200 Hz–4 kHz) của phổ trung bình. Số càng âm càng ít xì xào. Ồn trắng đo được +5 dB.
- **Có cao độ**: lấy phổ từng khung 43 ms, dải 200 Hz–4 kHz, chia cho phổ trung bình. Tính −10·log10(độ phẳng phổ) của
  khung, lấy trung bình mọi khung, rồi trừ giá trị của ồn dừng (2,5 dB). Bằng 0 là chỉ có ồn. Càng cao thì bọt, róc rách,
  giọt, tiếng vỗ càng nổi khỏi nền.
- **Nhô** = p95 − p50 của mức dải 200 Hz–4 kHz, khung 5,3 ms (dB). Đây là độ cao sự kiện nước nhô lên trên nền.
- **Render**: thời gian nằm trong các lần gọi `render` cho 60 s âm (phần của luồng âm thanh). Với âm bản thu, phần giải
  mã mp3 chạy ở luồng nạp nên không tính.

## Trước → sau

- Cột "trước" đo ở `main` 05b959d.
- Mức là RMS. Riêng cave_drips là RMS / RMS có cổng; chủ nhân đã chấp nhận âm này nhỏ hơn.
- Đỉnh mọi âm ≤ −1,0 dBFS.

| Âm | Nguồn | Mức (dBFS) | Xì xào >4 kHz (dB) | Có cao độ | Nhô (dB) | Trọng tâm (Hz) | Render 60 s |
|---|---|---|---|---|---|---|---|
| stream | bản thu | −21,1 → −19,7 | **−14,8 → −16,9** | **0,53 → 2,52** | 5,2 → 10,8 | 1354 → 1514 | 0,081 s |
| waterfall | bản thu | −19,9 → −20,2 | **−7,3 → −12,6** | 0,10 → 0,33 | 3,1 → 3,9 | 1936 → 1116 | 0,083 s |
| ocean_waves | bản thu | −20,2 → −20,2 | **−12,8 → −16,4** | 0,10 → 0,10 | 6,2 → 6,3 | 1025 → 776 | 0,080 s |
| distant_surf | bản thu | −20,5 (giữ) | −29,7 (giữ) | 0,05 | 5,2 | 622 | 0,064 s |
| cave_drips | bản thu | −29,7 / −27,5 → −29,8 / −27,5 | −18,7 → −19,6 | 7,68 → 7,69 | 23,6 → 23,7 | 1123 → 1104 | 0,048 s |
| fountain | thuật toán | −19,8 → −20,0 | **−5,9 → −14,1** | **1,17 → 2,03** | 9,6 → 10,5 | 2669 → 1568 | 0,084 s |
| lake_lapping | thuật toán | −19,8 → −20,0 | **−10,2 → −25,6** | 5,66 → 5,26 | 17,7 → 17,6 | 1041 → 699 | 0,082 s |
| after_rain | thuật toán | −19,9 → −19,8 | −17,8 → −18,0 | **4,54 → 5,98** | 17,5 → 18,5 | 1667 → 1664 | 0,068 s |
| underwater | thuật toán | −21,3 (giữ) | −41,8 (giữ) | 12,71 | 16,8 | 416 | 0,053 s |
| aquarium | thuật toán | −20,1 → −20,0 | **−7,7 → −14,2** | 1,86 → 2,02 | 8,9 → 7,2 | 1849 → 1384 | 0,090 s |

Âm xì xào nhất trước đây là fountain, aquarium, waterfall và lake: chúng giảm 5–15 dB. Stream trước đây là hai nền ồn
(river-flowing gần như ồn thuần, có cao độ 0,13). Nay stream lấy bản thu róc rách sát suối làm nền chính: phần có cao độ
tăng gần 5 lần, sự kiện nhô cao gấp đôi.

## Từng âm

### stream (bản thu mới)

- **Nguồn mới:** `water-brook-gurgle.mp3` ← "natural brook gurgling", Garuda1982, https://freesound.org/people/Garuda1982/sounds/639128/
  (CC0, đã kiểm trên trang). Mic shotgun đặt sát suối, mono, 74 s, 2,1 MB. Trong 13 bản thu suối CC0 đã đo, đây là bản
  có cao độ cao nhất (3,7). Bản đứng thứ hai chỉ được 2,6, còn river-babbling cũ là 0,87.
- **Bed:** gurgle (0) · river-babbling (0,6) · river-flowing (1,0). `flow` 0,45→1 chạy dọc trục bed. Ở mặc định 0,5, gurgle
  chiếm phần lớn (trọng số 0,97), river-babbling (stereo) góp phần nhỏ (trọng số 0,24, thấp hơn gurgle khoảng 8 dB)
  để có độ rộng. Flow cao thì suối to, nhiều ồn chảy.
- **Điều khiển:**
  - gainDb theo flow, hai đoạn: 1,8 → 5,4 dB ở flow 0 → 0,5, rồi giảm 1,8 dB từ 0,5 → 1.
  - Bản thu rất nhỏ (RMS −36 dBFS) nên gainDb của bản thu kẹp ở +12 (giới hạn của test manifest); phần thiếu do gainDb của lớp bù.
  - tilt −0,65 → −0,35; lowpass 3,8 → 6,5 kHz (log), mặc định khoảng 5 kHz.
  - Loại đoạn 49,5–57,5 s, đoạn xì xào nhất của file.
- **Waterfall.mp3 không còn dùng cho stream.**
- **Hệ số đỉnh cao:** bọt nổ sát mic, đỉnh cao hơn RMS 30 dB. Ở mặc định có 0,25% mẫu vào vùng trần mềm (> 0,7) và mất
  0,3 dB do trần (audit: 0,23%). Mưa lều đang dùng ở mức 0,33%. Máy không có bộ mã hóa mp3 (afconvert chỉ giải mã mp3) nên không nén
  đỉnh trước khi đóng gói được.

### waterfall

- Giữ `waterfall.mp3` vì thác vốn là tiếng ào rộng. Sáu bản thu thác nhỏ CC0 đã đo đều là ồn thuần: có cao độ ≤ 0,26, xì xào −10…+0,2 dB.
- **Bớt chói:** tilt −0,2 → −0,5 theo flow, mặc định −0,47; lowpass 12 → 8 kHz theo flow (log), mặc định khoảng 8,3 kHz.
- **Thêm chi tiết:** bed river-babbling (0) · gurgle (0,5) · waterfall (1,0); `flow` 0…1 → vị trí bed 0…0,9. Ở flow mặc
  định 0,9 (vị trí 0,81), tiếng róc rách gurgle nằm dưới tiếng ào khoảng 7,5 dB; gainDb theo flow −4,6 → +1,4.

### ocean_waves, distant_surf

- **ocean_waves:** thêm tilt −0,35 và lowpass 8,5 kHz cố định. Tiếng sóng vỗ và nước rút (dưới 4 kHz) giữ nguyên, phần xì trên 4 kHz bớt 3,6 dB.
- **distant_surf:** không đổi. Lowpass theo `distance` đã làm âm này tối (xì xào −29,7 dB).

### cave_drips

Giữ bản thu theo lựa chọn của chủ nhân. Lowpass theo `space` đổi từ 14 → 5 kHz thành 10 → 4,5 kHz (mặc định khoảng 5,1 kHz
thay vì 5,8 kHz), để bớt tiếng xì của mic giữa các giọt. Mức giữ nguyên.

### fountain (thuật toán, `FountainEngine`)

Phân tích từng lớp ở bản cũ: phần trên 4 kHz chia đều cho nền ồn hồng (lọc tới 8,8 kHz), 740 tiếng tóe/s (1,5–11 kHz)
và tia xì (băng 4,2 kHz). Bọt là lớp duy nhất có cao độ, nhưng phần lớn là bọt li ti 5–11 kHz. Đã sửa:

- Nền: lowpass 8,8 → khoảng 4 kHz, mức −4,4 dB.
- Tia: băng 4,2 → 2,6 kHz, mức −6,7 dB.
- Tóe: 150 + 600·flow lần/s (trước 200 + 900·flow), cao độ 0,6–6 kHz (trước tới 11 kHz), biên độ −3 dB.
- Bọt: bán kính 0,6–4 mm (0,8–5,5 kHz, trước 0,3–3 mm); cục nước lớn "lõm" 0,8 + 3·flow lần/s.
- Phản xạ tắt dần nhanh hơn ở tần cao (5 → 4 kHz). kGain 2,19 → 2,35.
- Test trọng tâm phổ đổi ngưỡng từ 2000–5500 thành 1200–3000 Hz, có ghi lý do trong test.

### lake_lapping (thuật toán, `LakeEngine`)

- Nguồn xì xào là lớp "nước xả" (ồn trắng 0,9–5,5 kHz). Lớp này nay chỉ còn 0,5–2,4 kHz và nhỏ hơn 3,5 dB.
- Tiếng tóe cao của cú vỗ hạ từ 2,5–6 kHz xuống 1,2–3,2 kHz.
- Cú vỗ "óc" và thân thuyền to hơn 3,7 dB; bọt róc rách lúc nước rút to hơn 5 dB.
- Lọc xa 14 → 11 kHz × 0,1^distance; kGain 19,5 → 19,7.

Bản thu sóng hồ CC0 đã đo (7 bản) xì xào −8…−12 dB, có cao độ 0,2–4,9, tức không tốt hơn bản thuật toán mới. Vì vậy
giữ thuật toán. Bản gần nhất: "Tiny waves lapping #1" (guyburns, 464798, mono), có cao độ 4,9, xì xào −10,5.

### after_rain (thuật toán, `AfterRainEngine`)

Ít xì xào sẵn (−17,8 dB). Đã sửa:

- Mưa phùn: lowpass 4 → 2,5 kHz, mức −2,8 dB.
- Tiếng "tách" của nền xi măng hạ từ 3,5–6 kHz xuống 2–3,8 kHz.
- Máng tôn: 1,8–3 kHz (trước 2,3–3,6 kHz), partial 2,31× nhỏ một nửa.
- Bọt vũng nước to hơn 1,6 dB; bọt phụ không còn lên quá 5 kHz.
- kGain 17,8 → 16,6.

Kết quả: phần có cao độ tăng 4,54 → 5,98. Hai bản thu "giọt sau mưa" CC0 đã đo thì hoặc quá ngắn (36 s), hoặc xì xào −0,9 dB.

### underwater, aquarium (`UnderwaterEngine`)

- **underwater (deep):** không đổi, giống từng bit. Mọi sửa đổi nằm trong nhánh aquarium; số đo trước và sau trùng tới
  hai chữ số. Âm này đã rất ít xì xào (−41,8 dB): nền là ù áp suất dưới 400 Hz, có chuỗi bọt to rõ.
- **aquarium:** lớp sủi là nguồn xì xào chính, gồm 500 bọt/s nhỏ tới 0,35 mm (9 kHz). Đã sửa:
  - Bọt sủi: 0,6–2,4 mm (1,4–5,5 kHz), biên độ nhỏ hơn, tần suất giữ nguyên (test 500/s vẫn đạt).
  - Bọt vỡ mặt nước: 1,2–3,5 kHz.
  - Ồn máy lọc −4,3 dB; giọt máy lọc kèm bọt 80% (trước 50%), bọt to hơn 2,5 dB.
  - Bọt to "bóp" 0,3 + 2·bubbles lần/s, to hơn 1,9 dB. gain 2,85 → 2,66.
  - Ù 50 Hz vẫn nổi 6–20 dB (test đạt).

## Bản thu CC0 đã đo mà không dùng

Đo bằng `NOIZE_WATER_FILES` (trang Freesound đều ghi CC0). Chỉ ghi để lần sau khỏi đo lại.

- **Suối (12 bản):** 433589, 845781, 690325, 703167, 324207, 188296, 584269, 370870, 660506, 866281, 577837.
  - Có cao độ 0,2–2,6, xì xào −11…+2 dB.
- **Thác (6 bản):** 577820, 855677, 395377, 188295, 454340, 592800.
  - Có cao độ ≤ 0,43.
- **Đài phun (8 bản):** 863058, 235188, 240379, 434815, 169250, 169253, 683330, 457615.
  - Xì xào −11,8…+1,2 dB, có cao độ ≤ 1,1. Đều kém fountain thuật toán mới (−14,1; 2,03), nên giữ thuật toán.
- **Sóng hồ (7 bản):** 518467, 464798, 464799, 614299, 318064, 524688, 843246.
- **Giọt (2 bản):** 249927, 139749.

## Kiểm tra (Release)

- `WaterHissReport`: bảng trên.
- `scripts/audit-recordings.sh` cho 5 âm bản thu, mọi mục đạt:
  - mức;
  - mỗi thanh chỉnh đổi tiếng: stream flow ΔRMS 7,2 dB, trọng tâm 56%; waterfall ΔRMS 7,3 dB;
  - chỗ nối mượt;
  - không lặp 10 phút: tương quan lớn nhất 0,57 (stream), 0,81 (waterfall), 0,78 (ocean), 0,77 (distant_surf), 0,67 (cave);
  - không underrun.
- Test có filter:
  - `NatureEngineTests`: 51 test đạt. Gồm mức, đỉnh, 44,1 kHz, reset, không lặp, nhảy tham số không lách cách, biên tham
    số −28…−14 dBFS, hum aquarium, mật độ sủi và chuỗi bọt, benchmark mỗi âm < 0,15 s.
  - `NoizeAudioTests` Recording*: 29 đạt. `NoizeToolsTests` Recording*: 13 đạt.
- Toàn gói Release (`tools/swift-test.sh w5-water-release -c release`, không filter, 52 s): **501 test đạt, 0 lỗi, 0 cảnh
  báo** (4 lần chạy: 268 + 120 + 87 + 26).
  - Benchmark 60 s mỗi âm nước (`NatureEngineTests`): stream 0,067; waterfall 0,112; fountain 0,085; lake_lapping 0,084;
    after_rain 0,069; aquarium 0,091 s (giới hạn 0,15).
  - Benchmark 8 lớp (`testEightHeavyLayersRecordedAndAlgorithmicBenchmark`): luồng render 0,722 s CPU (< 0,8). Bộ này có
    `ocean_waves`, giờ thêm tilt + lowpass, nên tốn hơn một chút so với 0,684–0,696 s ghi ở `noize-engine.md`; phần còn
    lại là dao động của máy. Còn dư 0,08 s.
  - Không lặp 10 phút (`RecordingAcceptanceTests`): ocean_waves 0,762.

## Thay đổi test và công cụ

- `RecordingManifestTests`: `recordings.count == 30` đổi thành `>= 30`, vì đợt 5 thêm bản thu. Phép so tập file trên đĩa
  và khai báo vẫn giữ. Các nhóm khác thêm bản thu cũng sẽ cần đúng thay đổi này.
- `RecordingAnalyzer`: thêm profile `water-brook-gurgle` (texture, đoạn 4–9 s) để `analyze-recordings.sh` đo được file mới.
- `NatureEngineTests`: ngưỡng trọng tâm phổ của fountain, có lý do.
- `WaterHissReport.swift`: công cụ đo mới, như trên.

## Cần chủ nhân nghe

1. **stream:** nền chính giờ là bản thu mono sát suối, tiếng "ục ục" rõ. Cần nghe xem có quá gần, quá đục (lowpass khoảng
   5 kHz) không, và tiếng nổ bọt có bị rè ở trần không (0,25% mẫu chạm trần mềm).
2. **waterfall:** sau tilt và lowpass, tiếng thác tối hơn. Cần nghe còn đủ "dày, che ồn" không, và lớp róc rách −7,5 dB có lạ không.
3. **fountain:** nghe ra bể nước có bọt nhiều hơn tiếng tia phun. Nếu thiếu tiếng "xèo" của tia nước, nâng mức tia trong `FountainEngine`.
4. **lake_lapping:** tối hẳn (trọng tâm 1041 → 699 Hz). Nếu thấy nghẹt, nâng `dcut` gốc trong `LakeEngine`.
5. **aquarium:** sủi ít "xì" hơn, nhiều tiếng "bóp" hơn.
