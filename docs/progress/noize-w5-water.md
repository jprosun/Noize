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

---

# Mưa (việc thêm của nhóm WATER)

Lead giao thêm sau khi gộp c208b1a. Lý do: nghiên cứu chủ nhân gửi (SoundAsleep, KTH 2025) cho thấy người ở vùng nhiệt đới
chê tiếng mưa "đều đều, liên tục", không giống mưa thật họ quen. Mưa cần giống mưa Việt Nam: mưa rào hạt to, lúc dồn lúc
thưa, mưa trên mái tôn, trên lá to, mưa ngoài hiên. Phạm vi: `rain_light`, `rain_heavy`, `rain_leaves`, `rain_tent`,
`thunder_distant` (bản thu), `rain_tin_roof`, `rain_window` (thuật toán).

## Cách đo

Cùng công cụ `WaterHissReport.swift`, thêm chỉ số và tùy chọn:

```bash
NOIZE_WATER_HISS=1 NOIZE_WATER_SET=rain NOIZE_WATER_SECONDS=600 tools/swift-test.sh <scratch>-release -c release --filter testWaterHissAtDefaults
NOIZE_WATER_SEEDS=42,43,1,2 ...     # âm thuật toán: mức theo từng seed
```

- **Lệch 2 s, lệch 10 s:** độ lệch chuẩn (dB) của mức RMS theo cửa sổ 2 s và 10 s (bước 1 s). Càng nhỏ càng "đều đều".
- **Dồn/thưa:** p95 − p5 của mức cửa sổ 2 s (dB). Giới hạn ±3 dB nghĩa là không quá 6 dB.
- **Rõ hạt:** p95 − p50 của mức dải 2–8 kHz trên khung 5,3 ms (dB). Ồn trắng đo được 2,0.
- Mỗi âm render 600 s ở tham số catalog, cùng điều kiện cho cột trước và sau. Cột trước đo ở `main` 748e859.

## Trước → sau

| Âm | Nguồn | Mức (dBFS) | Xì xào >4 kHz | Rõ hạt | Lệch 2 s | Lệch 10 s | Dồn/thưa |
|---|---|---|---|---|---|---|---|
| rain_light | bản thu | −21,1 → −20,2 | −8,7 → −10,7 | 5,6 → 6,9 | 0,93 → 1,52 | 0,46 → 0,92 | 3,2 → 4,8 |
| rain_heavy | bản thu | −19,9 → −19,2 | −6,4 → −6,4 | 2,8 → 3,3 | 0,93 → 1,63 | 0,66 → 1,20 | 3,0 → 5,5 |
| rain_leaves | bản thu | −20,7 → −20,4 | −5,0 → −8,4 | **4,2 → 8,2** | 1,05 → 1,64 | 0,52 → 1,13 | 3,5 → 5,4 |
| rain_tent | bản thu | −21,2 → −21,3 | −10,4 → −10,3 | 14,4 → 14,3 | 0,95 → 1,38 | 0,46 → 0,77 | 3,1 → 4,5 |
| rain_tin_roof | **thuật toán → bản thu** | −20,5 → −19,7 | **−6,1 → −11,2** | 5,2 → 4,0 | 1,03 → 1,63 | 0,81 → 1,11 | 3,3 → 5,2 |
| rain_window | thuật toán | −20,2 → −20,3 | −15,9 (giữ) | 3,7 → 4,0 | 1,11 → 1,31 | 0,84 → 1,09 | 3,5 → 4,5 |
| thunder_distant | bản thu | không đổi | −25,4 | 4,3 | 5,72 | 6,62 | 20,4 |

Mọi âm mưa giờ dồn/thưa 4,5–5,5 dB, nằm trong ±3 dB; trước đây 3,0–3,5 dB. Đỉnh ≤ −1 dBFS.

## Giới hạn của engine (cần lead biết)

`motionDb` của engine bản thu (NoizeAudio, nhóm WATER không được sửa) là bước ngẫu nhiên mỗi 1,5–6 s. Nó cho "cơn dồn"
vài giây, nhưng không tạo được "dồn rồi thưa trong vài chục giây". Vì vậy:

- Phần dao động nhanh do `motionDb` (4–6 dB, tức ±2–3 dB).
- Phần chậm lấy từ biến thiên tự nhiên của bản thu: đoạn dài hơn (8–16 s) và crossfade dài (1–2 s, trước đây 0,25 s).
  Nhờ vậy chênh mức giữa hai đoạn thành một đợt dâng/hạ dần, không nhảy bậc.
- Lệch 10 s tăng khoảng gấp đôi nhưng vẫn chỉ 0,8–1,2 dB.

Muốn mưa dồn thưa chậm thật sự cho âm bản thu, cần một thay đổi hợp đồng. Ví dụ: thêm điều khiển độ dài bước của
`motionDb` (như `motionSeconds`), hoặc cho `Walk` có thêm một tầng chậm 10–40 s. Việc này thuộc nhóm BELLS hoặc lead.

## Bản thu mới (CC0, 6 file, 11,5 MB, ngân sách 12 MB)

Đã đo 42 bản thu CC0. Tìm theo: tropical rain, monsoon, rain tin roof / metal roof, rain banana (không có kết quả), rain
leaves, rain gutter / downpipe, porch / veranda, Vietnam, Thailand, Malaysia, India. Các bản đã chọn:

| File | Nguồn | Dùng cho | Vì sao |
|---|---|---|---|
| rain-monsoon-muine.mp3 | Marschal 748463, mưa rào ở Mũi Né, Phan Thiết | rain_heavy (nền chính) | Thu ở Việt Nam, mưa rào dày, sạch (không tiếng người, xe) |
| rain-tin-tropical.mp3 | felix.blume 673487, mái tôn ở French Guiana, khoảng 100 s quanh phút thứ 5 | rain_tin_roof (nền chính, mặc định) | Mái tôn nhiệt đới, tự dâng hạ chậm |
| rain-tin-medium.mp3 | Sassaby 771981 | rain_tin_roof (mưa nhẹ) | Sạch, có cộng hưởng tôn 1–3 kHz |
| rain-tin-heavy.mp3 | TRP 717874, khoảng 80 s quanh phút thứ 5 | rain_tin_roof (mưa to) | Dồn rồi thưa tự nhiên khoảng 7 dB trong 40 s; bỏ hai đoạn có chim hót rất nhỏ |
| rain-leaves-close.mp3 | TRP 577303, mưa trên lá cận cảnh | rain_leaves (nền chính, mặc định) | Hạt rõ nhất trong các bản về lá (rõ hạt 8,8) |
| rain-porch-plants.mp3 | kyles 637783, mưa trên cây, hiên và nền đất | rain_light (mưa nhẹ) | "Mưa ngoài hiên", hạt rõ (6,5) |

Hai bản cắt một đoạn được tải bằng HTTP Range và cắt đúng khung MP3, không mã hóa lại; `CREDITS.md` ghi rõ.

Không xóa file nào: `rain-forest`, `rain-heavy`, `rain-tent`, `storm-downpour` vẫn được dùng. `rain-forest`, `rain-heavy` và
`thunder-1…6` còn nằm trong fixture của `NoizeAudioTests`.

**Đã đo mà không dùng** (để lần sau khỏi đo lại):

- **Việt Nam:**
  - 812780 "Rain in the VietNam" (46 phút, đo ba đoạn): có tiếng tắc kè hoặc chim kêu đều khoảng 20 s một lần.
  - 748480 (Mũi Né, sân khách sạn): rất tối và nhỏ.
  - 854391: gần như im lặng.
- **Mưa nhiệt đới, gió mùa:**
  - 883604 (Kerala) và 614204: đều đều như ồn.
  - 576487 (Calcutta): có xe.
  - 592485 (Ipoh): có chim hót đều.
  - 688468 (Johor Bahru) và 671587: sấm át.
  - 349328, 135821 (Amazon): côn trùng; dao động quá 10 dB.
  - 222637 (Kauai): cơn mưa qua, dao động 18 dB.
  - 615747, 400178, 188636, 422052.
- **Mái tôn, mái kim loại:**
  - 577507: rất đều.
  - 400825 (Florida, hiên mái tôn): xì xào −2,6.
  - 611424: dao động 14 dB.
  - 789544, 607074, 451152, 521773, 239939.
- **Máng xối, ống thoát, hiên:**
  - 465698 (ống thoát nước, có cao độ 2,5): hay, nhưng không có chỗ trong trục bed. Có thể dùng sau.
  - 652260, 747532, 864339, 708168, 826025: xì xào 0…+4,5 dB.
  - 554581, 554576.
- **Lá:** 735714 (chỉ 28 s).

## Từng âm

- **rain_heavy:** bed rain-heavy (0) · rain-monsoon-muine (0,75) · storm-downpour (1). `intensity` → vị trí 0…0,95; mặc định
  0,85 là gần như chỉ mưa Mũi Né (trọng số 0,93, kèm downpour 0,37). `motionDb` theo intensity 3,5 → 6 dB.
  Phần "hạt to" chỉ cải thiện ít (rõ hạt 2,8 → 3,3), vì mưa rào thật là tiếng ào dày.
- **rain_tin_roof:** chuyển sang bản thu. Bed medium (0) · tropical (0,55) · heavy (1), `intensity` → vị trí 0…1; mặc định
  0,55 là bản French Guiana.
  - `distance` → gainDb, lowpass 16 → 2,5 kHz, độ vang, như các âm mưa khác. `resonanceHz` là tham số ẩn, bản thu không dùng.
  - `motionDb` 5. Engine thuật toán vẫn còn làm dự phòng và giữ nguyên từng bit.
  - Rõ hạt giảm (5,2 → 4,0) vì tiếng trống mái tôn thật dày hơn tiếng "tách" tổng hợp, còn xì xào giảm 5 dB.
- **rain_leaves:** bed rain-forest (0) · rain-leaves-close (0,5) · rain-heavy (1); mặc định 0,5 là lá cận cảnh, hạt rõ gấp đôi.
  `motionDb` 5,5.
- **rain_light:** bed rain-porch-plants (0) · rain-forest (0,5) · rain-heavy (1), `intensity` → 0…0,8; mặc định (0,3) trộn
  hiên và rừng gần bằng nhau. `motionDb` 6.
- **rain_tent:** giữ bản thu; thêm `motionDb` 6, crossfade 1,25 s.
- **rain_window (`RainSurfaceEngine`, chỉ nhánh cửa kính):**
  - Thêm lớp "dồn rồi thưa" 8–32 s (FlickerDrift riêng, seed riêng): mật độ hạt và mức đổi chậm (độ lệch chuẩn khoảng 6% và 0,4 dB, tối đa khoảng ±21% và ±1,4 dB).
  - Độ sâu tăng dần trong 15 s đầu để âm bắt đầu đúng mức chuẩn.
  - Mức theo 10 seed (60 s): −21,0…−19,1 dBFS; dồn/thưa ≤ 5,8 dB. Biên độ lớn hơn làm mức 60 s lệch quá 1,5 dB ở một số seed.
  - Nhánh mái tôn không đổi.
- **thunder_distant:** không đổi. Tiếng sấm vốn đã không đều (lệch 10 s 6,6 dB); bed storm-thunder chủ yếu là tiếng ù trầm.

**Đoạn và crossfade:**
- Bed mưa dày: đoạn 8–16 s, crossfade 2 s.
- Bed mái tôn: 6–14 s, crossfade 1,5 s.
- rain-tent: 5–12 s, crossfade 1,25 s.
- Bed hạt rõ (lá, hiên, rain-forest): 4–9 hoặc 4–10 s, crossfade 1 s.

Test manifest đòi crossfade × 4 ≤ đoạn ngắn nhất. Đoạn dài hơn nữa làm rain_tent lặp (tương quan 0,94), nên đã rút lại.

## Kiểm tra (Release)

- `audit-recordings.sh` cho rain_light, rain_heavy, rain_leaves, rain_tent, rain_tin_roof, thunder_distant: mọi mục đạt.
  - **Mức (RMS):** heavy −19,5, leaves −21,1, light −20,6, tent −21,3, tin −20,2, thunder −20,9.
  - **Đỉnh:** tối đa −1,0 dBFS. Mẫu vào trần mềm: leaves 0,11%, tent 0,33% (như cũ).
  - **Thanh chỉnh đổi tiếng:** intensity ΔRMS 6,5–10,4 dB; distance đổi trọng tâm 53–149%.
  - **Chỗ nối:** mượt.
  - **Không lặp 10 phút** (tương quan lớn nhất): heavy 0,80, leaves 0,74, light 0,37, tent 0,76, tin 0,82, thunder 0,73
    (ngưỡng 0,9).
  - Không underrun.
- **Test có filter** (`Recording|NatureEngineTests|RainSurface|Golden`): Manifest 13, NatureEngine 52, NoizeAudio Recording 29,
  đều đạt.
  - Benchmark 60 s (giới hạn 0,15 s): rain_window 0,062 s.
  - Render của âm bản thu nằm trong khoảng 0,035–0,067 s/60 s (`rain_tin_roof` 0,096 → 0,065).
- **Toàn gói Release** (`tools/swift-test.sh w5-water-release -c release`, 45 s): **501 test đạt, 0 lỗi, 0 cảnh báo**.
  - Benchmark 8 lớp: 0,723 s (< 0,8).
  - Bộ đo này dùng manifest fixture: rain_light ở đó vẫn là fixture, rain_tin_roof vẫn là thuật toán (nhánh mái tôn không đổi).

## Test và công cụ đã đổi

- `WaterHissReport.swift`: thêm lệch 2 s, lệch 10 s, dồn/thưa, rõ hạt; `NOIZE_WATER_SET=rain`; `NOIZE_WATER_ONLY` nhận id bất
  kỳ (`-` là chỉ đo file); `NOIZE_WATER_SEEDS`.
- `RecordingAnalyzer.swift`: profile cho 6 bản thu mới.
- Không đổi test nào khác.

## Cần chủ nhân nghe

1. **rain_tin_roof:** bản thu thật thay bản tổng hợp. Xem có giống mưa mái tôn ở nhà không. Nếu thiếu tiếng "lộp độp" từng
   hạt thì trả về thuật toán: xóa mục `rain_tin_roof` trong `recordings.json`.
2. **rain_heavy:** mưa Mũi Né. Xem đã đủ "mưa rào" chưa, và tiếng dồn ±3 dB có gây giật mình khi ngủ không.
3. **rain_leaves:** lá cận cảnh, hạt rõ. Bản gốc là lá khô giòn, không phải lá chuối; xem có lạ tai không.
4. **rain_light:** mưa ngoài hiên trộn mưa rừng.
5. **Nhịp dồn/thưa:** nếu muốn chậm hơn (vài chục giây) thì cần đổi engine, như mục "Giới hạn của engine" ở trên.
