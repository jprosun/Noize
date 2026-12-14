# noize-w5-home (đợt 5, nhóm HOME)

Sửa theo góp ý nghe thử của chủ nhân (docs/11-GOP-Y-DOT-5.md, hàng 2–7): `fan`, `wind_soft`, `ac`, `washer`, `clock`, `typing`. Nhánh `wave5/home`. Sau đó chủ nhân quyết chuyển **toàn bộ nhóm "Trong nhà" sang bản thu**, nên làm thêm `ceiling_fan`, `fridge`, `vacuum`, `hair_dryer` (mục cuối từng âm bên dưới; ngân sách HOME 22 MB).

## Tóm tắt

- **Cả 9 âm đồ gia dụng chuyển sang bản thu CC0** (15 file `home-….mp3`, 17,27 MB trên ngân sách 22 MB, nguồn ở `CREDITS.md`): fan, ac, washer, clock, typing (đợt đầu) và ceiling_fan, fridge, vacuum, hair_dryer (đợt hai). Không âm nào phải giữ thuật toán; engine cũ (MotorEngine, TicksEngine, TypingEngine) vẫn là đường dự phòng khi thiếu file (test sẵn có chạy xanh).
- **`wind_soft`** không thêm file: dùng lại wind-trees/wind-howling với lowpass mềm, mức thấp hơn, cơn giật nhỏ hơn.
- Id âm, `engine`/`variant`, tham số trong `catalog.json` giữ nguyên; mọi tham số có nhãn vẫn đổi được tiếng (kiểm bằng engine bản thu thật).
- **Chưa nghe bằng tai.** Mọi kết luận dưới đây là số đo. Mục "Chủ nhân nghe giúp" ở từng âm là điểm cần nghe.
- Kiểm xong: `scripts/audit-recordings.sh` (10 âm, đủ 4 giai đoạn), `RecordingManifestTests`, `RecordingHomeTests` (mới), toàn bộ test Recording*, và toàn gói Release (`tools/swift-test.sh w5-home-release -c release`): **505 test xanh** (bốn lượt `swift test`: 30 + 268 + 120 + 87). Một lần chạy toàn gói giữa chừng báo `testSineOscBenchmark` 0,103 s > 0,1 s khi máy đang tải nặng (nhiều nhóm cùng chạy, load ~10); chạy riêng nó 0,068 s xanh và chạy lại toàn gói xanh. Không liên quan thay đổi của nhóm (primitive NoizeDSP).

## Bảng số đo (engine bản thu thật, tham số mặc định)

| âm | RMS | RMS có cổng | K-weighted | đỉnh | mất do trần | tương quan 10 phút | chỗ nối |
|---|---|---|---|---|---|---|---|
| fan | −19,7 | −19,7 | −17,5 | −5,9 | 0 | 0,805 | sâu nhất 2,8 dB; 5/16 chỗ nối tụt 1–2,8 dB (xem fan) |
| ac | **−23,1** | −23,1 | −21,1 | −10,9 | 0 | 0,707 | đạt (sâu nhất 2,7) |
| washer | −20,4 | −20,5 | −17,2 | −2,5 | 0 | 0,688 | đạt |
| clock | −33,9 | **−27,4** | −24,0 | −1,5 | 0 | 0,225 | (sự kiện, không có nền) |
| typing | **−25,3** | −24,4 | −19,7 | −1,0 | 0,6 dB | 0,792 | đạt |
| wind_soft | **−27,6** | −27,6 | −24,5 | −11,5 | 0 | 0,561 | đạt |
| ceiling_fan | −20,5 | −20,5 | −23,4 | −1,2 | 0 | 0,845 | đạt; sâu nhất 4,1 dB do nhịp cánh (xem ceiling_fan) |
| fridge | **−23,2** | −23,2 | −23,6 | −8,0 | 0 | 0,572 | đạt (sâu nhất 2,5) |
| vacuum | −20,2 | −20,2 | −15,7 | −5,2 | 0 | 0,581 | đạt (sâu nhất 1,4) |
| hair_dryer | −19,8 | −19,9 | −15,3 | −4,2 | 0 | 0,479 | đạt (sâu nhất 1,2) |

In đậm = **cố ý lệch khỏi −20 ± 1,5**, lý do ở từng âm. Không có underrun. Đỉnh ≤ −1 dBFS ở cả 10 âm. Thanh chỉnh: 18/18 tham số có nhãn đạt §6 (bảng ở cuối).

## fan · Quạt bàn

- **Trước:** MotorEngine/fan thuật toán (ù + nhiễu lọc); chủ nhân nghe như gió.
- **Sau:** quạt gia dụng thật ba số, một bản thu của soundstack (Freesound 361372, "Household Fan - Start and stop 3 speeds"). Tôi cắt ba đoạn ổn định ra ba file: `home-fan-low` (8–52 s, tông ù 59 Hz), `home-fan-mid` (70–122 s, 64 Hz), `home-fan-high` (150–206 s, 70 Hz). Phổ có tông ù 59/64/70 Hz nổi hẳn trên nền (khoảng 10–25 dB) cùng họa âm (120, 138, 208 Hz…), mức rất đều (trung bình 1 s: ±0,5–0,8 dB), tức là tiếng motor và cánh quạt chứ không giật như gió.
- **Ánh xạ:** `speed` → `bedPosition` 0…1 (ba bed ở 0, 0,5, 1) và `gainDb` −1,5…+1,5; `humHz` 30…400 → `rate` 0,872…1,8 theo `log`, đúng 1,0 ở mặc định 100 Hz (đổi cao độ cả tiếng ù); thêm `tilt` +0,5 (hơi sáng, để tiếng gió cánh quạt rõ trên tiếng ù; cũng giảm độ tụt ở chỗ nối từ 4,0 xuống 2,8 dB), hằng `gainDb` +2 bù lại mức mất do `tilt`, và `motionDb` 1,2 (hơi phập phồng).
- **Số đo:** RMS −19,7 (cả ba bed ở −19,1…−19,8), đỉnh −5,9. `speed` min→max: ΔRMS 3,6 dB, trọng tâm +39%. `humHz`: trọng tâm +87%. Tương quan 10 phút 0,805.
- **Chỗ nối (lệch nhẹ, nói thật):** tông ù là sóng ổn định, hai đoạn chồng nhau trong crossfade lệch pha nên tiếng tụt 1–2,8 dB một nhịp ngắn ở khoảng 5/16 chỗ nối (≈ mỗi 7 giây). Ngưỡng §6 "không tụt quá 3 dB" đạt (sâu nhất 2,81), nhưng tiêu chí đếm của audit ("chỗ nối sâu hơn nội dung ≤ 10%") báo KHÔNG ở bed vừa. Đoạn dài hơn thì hết tụt nhưng tương quan 10 phút lên 0,97 (nguồn chỉ 44–56 s), nên chọn đoạn 4–9 s, crossfade 1 s. Thực tế nghe ra là nhịp thở nhẹ của quạt: đúng ý "hơi phập phồng", nhưng nếu chủ nhân thấy giật thì đề xuất engine: crossfade có căn pha cho bản thu nhiều tông (xem "Đề xuất cho lead").
- **Chủ nhân nghe giúp:** (1) tiếng ù 59–70 Hz có "ra motor" không, hay quá trầm; (2) kéo `speed` từ 0 lên 1 nghe ba số riêng biệt, giữa hai số là trộn hai bản; (3) nhịp tụt mỗi ~7 giây có dễ chịu không; (4) `humHz` 400 (rate 1,8, lên gần một quãng tám) nghe còn giống quạt không.

## ac · Máy lạnh

- **Trước:** MotorEngine/ac thuật toán, RMS −20, nhiều dải cao; chủ nhân: quá mạnh.
- **Sau:** `home-ac` từ "Household Air Conditioner Window Mounted 02" của abhisheky948 (Freesound 625419), đoạn 2–82 s. Bản thu rất đều (1 s: p10/p90 −27,2/−26,8) và ít dải cao: octave 4 kHz thấp hơn octave 125–250 Hz tới 22 dB, octave 8 kHz thấp hơn 29 dB.
- **Cố ý nhỏ hơn chuẩn:** RMS −23,1 (thấp hơn −20 ba dB), K-weighted −21,1; thêm `lowpassHz` 2800…6000 theo `speed` (mặc định 4400) và `tilt` −0,25. Ghi rõ đây là lệch có chủ ý theo góp ý "quá mạnh"; muốn về −20 chỉ cần sửa hằng `gainDb` −4,0 thành −1,0 trong mục `ac`.
- **Ánh xạ:** `speed` → `gainDb` −2,5…+2,5 và `lowpassHz`; `humHz` 30…400 → `rate` 0,974…1,6 (log, mặc định 50 Hz = 1,0; nửa dưới của thanh gần như không đổi vì mặc định nằm sát đầu thang); `motionDb` 0,5 (gần như không dao động).
- **Số đo:** `speed` min→max: ΔRMS 5,0 dB; `humHz`: trọng tâm +60%. Chỗ nối sâu nhất 2,7 dB, không cái nào lệch khỏi nội dung. Tương quan 10 phút 0,707 (đoạn 3–7 s; đoạn dài 8–16 s từng cho 0,96–1,0).
- **Chủ nhân nghe giúp:** đã đủ êm/đều chưa; có còn "rít" không (nếu còn, hạ `lowpassHz` xuống 2000…4000); mức −23 vừa hay còn lớn.

## washer · Máy giặt

- **Trước:** MotorEngine/washer (ù + sóng sánh nhân tạo).
- **Sau:** "Washing Machine - Different speeds" của leonelmail (Freesound 429102): một máy giặt thật có nước óc ách và lồng đảo chiều. Tôi cắt hai file: `home-washer-slow` (0,3–30 s: lồng đảo mỗi ~2 s, chỗ lõm sâu 9–17 dB giữa hai nhịp, nước róc rách) và `home-washer-fast` (38–79,5 s: cùng máy ở nhịp dồn hơn, lõm nông). Tiếng motor ở 100/199/301 Hz (họa âm lưới điện).
- **Kiểu bản thu:** `texture` (đoạn 4–9 s, crossfade 1 s) thay vì `cycles`. Đã thử `cycles` cắt đúng đáy nhịp: chỉ có 6 chu kỳ 4 s nên tương quan 10 phút lên 0,97 và bed nhanh trượt chỗ nối; `texture` cho 0,688 và chỗ nối đạt.
- **Ánh xạ:** `speed` → `bedPosition` (0,45…0,9; dưới 0,45 chỉ bản chậm, trên 0,9 chỉ bản nhanh, mặc định 0,5 gần như thuần chậm để nghe rõ nhịp lồng), `gainDb` −2,5…+2, `lowpassHz` 2500…12000; `humHz` 30…400 → `rate` 0,954…1,7 (log, 1,0 ở 60 Hz).
- **Số đo:** RMS −20,4, đỉnh −2,5; `speed` min→max: ΔRMS 5,2 dB, trọng tâm +37%, dao động mức +4,7 dB. `humHz`: trọng tâm +59%. Tương quan 10 phút 0,688.
- **Chủ nhân nghe giúp:** nhịp đảo mỗi ~2 s và tiếng nước có ra "máy giặt" không; ở `speed` khoảng 0,45–0,9 nghe trộn hai nhịp (có thể thấy rối); có muốn thanh `speed` mặc định thấp hơn không.

## clock · Đồng hồ tích tắc

- **Trước:** TicksEngine/clock thuật toán (xung tổng hợp).
- **Sau:** "TicTac of a wall clock" của felix.blume (Freesound 170445): đồng hồ treo tường thật, mỗi giây một tiếng tích (có tiếng vang phụ ngay sau), nền phòng rất im (xung cao hơn nền 50 dB). Đoạn 0,2–66 s, **65 tiếng cắt thành 64 lát đúng 1 giây** (`cuts` tại 0,517 + k, mỗi lát bắt đầu 30 ms trước tiếng tích), kiểu `oneshot`.
- **Nhịp:** `bpm` 40…120 → `eventsPerMinute` 40…120 (đúng tỉ lệ, đường thẳng), `regularity` 1,0 (đều tuyệt đối). Test mới `testClockTicksOnTheBeatAtEveryBpm`: ở bpm 40/60/90/120 mọi khoảng giữa hai tiếng sai < 2 ms so với 60/bpm; ở 60 bpm đúng 1 giây.
- **Mức (lệch có lý do):** RMS có cổng −27,4, đỉnh −1,5. Tiếng tích là xung ngắn (~100 ms) với hệ số đỉnh ~25 dB; muốn RMS có cổng −20 phải đẩy đỉnh lên +5 dBFS và để trần mềm bóp méo tiếng tích. Giữ đỉnh −1,5 dBFS (sự kiện còn ±3 dB ngẫu nhiên theo engine) nên nhỏ hơn chuẩn ~7 dB; `defaultVolume` 0,3 của catalog làm nó nhỏ nữa, chủ nhân có thể cần nâng âm lượng lớp.
- **Số đo:** `bpm` min→max: tần suất sự kiện chênh 67% (công thức audit: |a−b|/max). Tương quan 10 phút 0,225.
- **Chủ nhân nghe giúp:** (1) tiếng tích có "ra đồng hồ" không; (2) engine cho mỗi tiếng ±3 dB và ±3% cao độ ngẫu nhiên (cố định trong engine bản thu): nghe có hơi lệch nhịp/đều không; (3) có đủ to ở âm lượng mặc định.

## typing · Gõ phím

- **Trước:** TypingEngine/keyboard thuật toán.
- **Sau:** ba bản gõ thật, đều CC0 (không dùng link Facebook): `home-typing-slow` (yottasounds, Freesound 380135, đoạn 26–66 s: gõ thưa có nghỉ, khoảng 3 xung/giây theo máy dò), `home-typing-mid` (olehenriksen, Freesound 771251, 0–58 s: bàn phím cơ, khoảng 5 xung/giây), `home-typing-fast` (grcekh, Freesound 546167 "WhiteFox, Mechanical", 2–92 s: gõ dồn, khoảng 10 xung/giây; một lần nhấn phím cho 1–2 xung). Tổng nguồn 188 s; engine ghép đoạn 4–10 s ngẫu nhiên nên 10 phút không có cửa sổ 20 s nào lặp (tương quan 0,792).
- **Ánh xạ:** `pace` → `bedPosition` 0…1 (ba bed ở 0, 0,5, 1) và `gainDb` −1…+1; hằng `gainDb` +2.
- **Mức (lệch có lý do):** RMS −25,3 ở mặc định (bed vừa), −28,6 ở `pace` 0 (bed thưa), −20,4 ở `pace` 1. Bản thu gõ phím có hệ số đỉnh 30–37 dB: kéo RMS lên −20 làm đỉnh vượt trần 8–14 dB. Đã chọn `gainDb` để trần mềm chỉ lấy ≤ 0,6 dB ở mặc định và ≤ 2,4 dB ở bed thưa (tiếng gõ dồn không mất). Đỉnh −1,0.
- **Số đo:** `pace` min→max: ΔRMS 8,3 dB, trọng tâm +37%, dao động mức +7,9 dB.
- **Chủ nhân nghe giúp:** (1) đã "không nghe ra lặp" chưa (nguồn 40–90 s mỗi bed); (2) ba bàn phím khác nhau: giữa hai bed nghe như hai người gõ cùng lúc, có chấp nhận được không (nếu không: cắt cả ba bed từ cùng một bàn phím); (3) bed thưa hơi nhỏ hơn bed dồn.

## wind_soft · Gió nhẹ

- **Trước:** bed wind-trees → wind-howling, `strength` → bedPosition 0…0,6 và gainDb −2,4…+5,6; RMS −20,1 nhưng K-weighted **−15,6**, sáng (bed wind-trees có trọng tâm 2,3 kHz, dải 2,8–5,6 kHz là dải mạnh nhất). wind_strong cùng RMS nhưng K −21,7 vì thiên về trầm, nên gió nhẹ nghe mạnh hơn gió mạnh.
- **Sau (không thêm file):** vẫn wind-trees → wind-howling nhưng `bedPosition` 0…0,45 (mặc định 0,135: gần như toàn lá xào xạc), **`lowpassHz` 1400…3200 theo `strength`** (mặc định 1940), `gainDb` −3,5 hằng và −3…+3 theo `strength`, `motionDb` 0…3,5 theo `gustiness` (trước 0…6), `gainDb` −1…+1,2 theo `gustiness`.
- **Số đo:** RMS −27,6 (trước −20,1), K-weighted **−24,5** (trước −15,6; wind_strong −21,7, wind_forest −15,8). Gió nhẹ nhỏ hơn gió mạnh 2,8 dB K-weighted và 7 dB RMS, tối hơn wind_forest (trọng tâm < 60%). Test mới `testWindSoftIsSofterThanWindStrongAndDarkerThanWindForest` giữ điều này. `strength` min→max: ΔRMS 8,7 dB, trọng tâm +53%; `gustiness`: ΔRMS 2,1 dB. Tương quan 10 phút 0,561; chỗ nối đạt.
- **Cố ý nhỏ hơn chuẩn** (RMS −27,6): đúng lõi góp ý. Muốn gần chuẩn hơn thì tăng hằng `gainDb` (−3,5).
- **Chủ nhân nghe giúp:** gió nhẹ đã "nhẹ" chưa; còn phân biệt rõ với gió mạnh và gió qua rừng; `lowpassHz` 1940 có làm tiếng bí không (nếu có, nâng khoảng 2400…3600).

## ceiling_fan · Quạt trần (đợt hai)

- **Trước:** MotorEngine/ceiling_fan thuật toán.
- **Sau:** hai bản thu quạt trần, đều CC0: `home-ceilingfan-slow` = "Ceiling Fan " của zmadyun (Freesound 343793, 30,8 s) và `home-ceilingfan-fast` = "ceiling fan high speed smooth" của kyles (Freesound 455671, 42,4 s). Dùng bản xem trước bitrate thấp (66 kbps, 24 kHz): bed trầm và tối, phổ khớp bản HQ tới 8 kHz (theo ghi chú TRAVEL), file chỉ 0,25 và 0,35 MB.
- **Điểm nhận dạng:** bản chậm có tiếng cánh quay đều rất rõ (điều biến mức 5,2 Hz và họa âm 10,4 Hz, nổi 14–19 dB trên nền), tông ù 120 Hz, trọng tâm 268 Hz; bản nhanh trơn hơn, điều biến 11 Hz, trọng tâm 440 Hz. Bản chậm có vài tông 1,0–1,2 kHz (có thể là "lách cách" nhẹ của cánh); `lowpassHz` 1800 giữ chúng ở mức rất nhỏ.
- **Khác quạt bàn:** ở mặc định trọng tâm 193 Hz (quạt bàn 505 Hz), bên/giữa +2,9 dB (quạt bàn −4,2 dB; `width` 1,6), chạy chậm hơn 17% và trầm hơn (`rate` mặc định 0,83 theo `humHz` 50, nhịp cánh khoảng 4,3 Hz). Test mới `testCeilingFanIsDarkerAndWiderThanTheDeskFan` giữ điều này.
- **Ánh xạ:** `speed` → `bedPosition` (0,4…0,9 → bản chậm … bản nhanh; mặc định 0,4 là thuần bản chậm) và `gainDb` −2,5…+2,5; `humHz` 30…400 → `rate` 0,8…1,6 (log); `motionDb` 0,8.
- **Số đo:** RMS −20,5, đỉnh −1,2 (trần chạm 0,01% mẫu). `speed` min→max: ΔRMS 5,8 dB, trọng tâm +88%; `humHz`: trọng tâm +59%. Tương quan 10 phút 0,845 (nguồn chỉ 31–42 s, đoạn 3–7 s). Chỗ nối: sâu nhất 4,1 dB nhưng không sâu hơn nhịp cánh của chính bản thu (trung vị nội dung 0,58 dB), audit ĐẠT.
- **Chủ nhân nghe giúp:** nhịp cánh có "đều, chậm, vù vù" không; có nghe ra tiếng lách cách nhẹ; rộng/trầm đủ khác quạt bàn chưa; hai bản (chậm/nhanh) là hai quạt khác nhau nên giữa 0,4–0,9 nghe trộn hai quạt.

## fridge · Tủ lạnh (đợt hai)

- **Trước:** MotorEngine/fridge thuật toán.
- **Sau:** `home-fridge` = "Refrigerator compressor" của beckmen (Freesound 784615, 119,8 s, bản xem trước 66 kbps): ù máy nén 59 Hz (nổi 26 dB) và 120 Hz (21 dB), trọng tâm 171 Hz, mức đều ±0,5 dB suốt 2 phút.
- **Nhỏ có chủ ý:** RMS −23,2 (thấp hơn chuẩn ~3 dB, hằng `gainDb` −2,3 và −0,7 theo `speed` mặc định), `lowpassHz` 1000…3500 theo `speed` (mặc định 1750). Muốn về −20 chỉ cần sửa hằng −2,3 thành +0,7.
- **Ánh xạ:** `speed` → `gainDb` −2,5…+3,5 và `lowpassHz`; `humHz` 30…400 → `rate` 0,97…1,7 (log, 1,0 ở 50 Hz); `motionDb` 0,3.
- **Số đo:** `speed` min→max: ΔRMS 6,1 dB, trọng tâm +13%; `humHz`: trọng tâm +50%. Chỗ nối đạt (sâu nhất 2,5), tương quan 0,572. Đoạn 3–7 s: đoạn dài hơn làm chỗ nối tụt do tông 59 Hz lệch pha (đã thử 4–9 s: FAIL), hoặc tương quan lên 0,885 (8–16 s).
- **Chưa làm:** tiếng tách khi máy nén bật/tắt (lead: "có thể"). Không thêm: bản thu có tiếng tách thật (ví dụ kyles 635559, dài 38 phút) trộn lẫn đoạn máy nén dừng hẳn, nên không cắt thành sự kiện sạch trong thời gian này; chủ nhân nghe xong có muốn thì làm tiếp.
- **Chủ nhân nghe giúp:** tiếng ù có "tủ lạnh" chưa (hoặc quá trầm, như tiếng quạt xa); mức nhỏ −23 vừa hay còn lớn.

## vacuum · Máy hút bụi (đợt hai)

- **Trước:** MotorEngine/vacuum thuật toán.
- **Sau:** `home-vacuum` = "Vacuum Cleaner (4 minutes)" của Angiris (Freesound 565710), cắt đoạn 8–103 s ở bản xem trước HQ (95 s, 2,19 MB). Chọn vì đây là bản thu **đều nhất** trong 8 ứng viên: cả 4 phút mức chỉ dao động ±0,5 dB (1 s: −25,4/−24,5), không bật/tắt, không đẩy qua lại; tông động cơ 393/601 Hz, trọng tâm 2,4 kHz, đủ dải cao đến 22 kHz.
- **Ánh xạ:** `speed` → `gainDb` −3…+3 (hằng −1,2 giữ mặc định 0,7 đúng chuẩn) và `lowpassHz` 3000…14000; `humHz` 30…400 → `rate` 0,75…1,53 (log, 1,0 ở 180 Hz). Không `motionDb` (không cơn giật).
- **Số đo:** RMS −20,2, đỉnh −5,2. `speed` min→max: ΔRMS 7,6 dB, trọng tâm +96%; `humHz`: trọng tâm +72%. Tương quan 0,581; chỗ nối sâu nhất 1,4 dB. Test mới `testVacuumHairDryerAndFridgeNeverSwitchOffOrSurge`: mọi cửa sổ 0,5 s trong 90 s nằm trong ±4 dB của trung vị.
- **Chủ nhân nghe giúp:** có hơi chói (dải 2–5 kHz mạnh) hay đã dễ chịu; nếu chói thì hạ `lowpassHz` mặc định.

## hair_dryer · Máy sấy tóc (đợt hai)

- **Trước:** MotorEngine/hair_dryer thuật toán.
- **Sau:** `home-hairdryer` = "Blow Dryer" của msalvado (Freesound 512373, 52 s, bản HQ 0,99 MB): quạt và gió nóng đều, không bật/tắt (1 s: −24,9/−21,0), trọng tâm 2,4 kHz, tông nhẹ 221 Hz và 1,55 kHz.
- **Ánh xạ:** như vacuum: `speed` → `gainDb` −3…+3 (hằng −1,2) và `lowpassHz` 3000…14000; `humHz` 30…400 → `rate` 0,75…1,313 (log, 1,0 ở 220 Hz).
- **Số đo:** RMS −19,8, đỉnh −4,2. `speed` min→max: ΔRMS 7,2 dB, trọng tâm +73%; `humHz`: trọng tâm +52%. Tương quan 0,479; chỗ nối sâu nhất 1,2 dB.
- **Chủ nhân nghe giúp:** (1) đủ "ù, êm" cho bé hay còn rít; (2) nguồn chỉ 52 s nên nghe lâu có nhận ra lặp không (tương quan 10 phút 0,479, thấp).

## Thanh chỉnh (§6): 20 s ở min và max

| âm | tham số | ΔRMS (dB) | Δ trọng tâm (%) | Δ sự kiện (%) | Δ dao động (dB) | đạt |
|---|---|---|---|---|---|---|
| fan | speed | 3,6 | 39 | 0 | 0,2 | có |
| fan | humHz | 0,6 | 87 | 0 | 0,7 | có |
| ac | speed | 5,0 | 3 | 0 | 0,0 | có |
| ac | humHz | 0,3 | 60 | 0 | 0,3 | có |
| washer | speed | 5,2 | 37 | 0 | 4,7 | có |
| washer | humHz | 0,2 | 59 | 0 | 1,7 | có |
| clock | bpm | 3,8 | 2 | 67 | 54,5 | có |
| typing | pace | 8,3 | 37 | 0 | 7,9 | có |
| wind_soft | strength | 8,7 | 53 | 0 | 0,5 | có |
| wind_soft | gustiness | 2,1 | 1 | 0 | 0,4 | có |
| ceiling_fan | speed | 5,8 | 88 | 0 | 0,4 | có |
| ceiling_fan | humHz | 0,3 | 59 | 0 | 0,4 | có |
| fridge | speed | 6,1 | 13 | 0 | 0,0 | có |
| fridge | humHz | 0,3 | 50 | 0 | 0,4 | có |
| vacuum | speed | 7,6 | 96 | 0 | 0,0 | có |
| vacuum | humHz | 0,3 | 72 | 0 | 0,8 | có |
| hair_dryer | speed | 7,2 | 73 | 0 | 0,1 | có |
| hair_dryer | humHz | 0,6 | 52 | 0 | 0,3 | có |

## Thay đổi ngoài dữ liệu

- `recordings.json`: thêm 15 mục `recordings` (`home-…`), 9 mục `sounds` mới (fan, ac, washer, clock, typing, ceiling_fan, fridge, vacuum, hair_dryer) và sửa `wind_soft`.
- `CREDITS.md`: mục "Đợt 5 · nhóm HOME" ở cuối file (nguồn, người thu, đoạn cắt, âm dùng). Lead gộp với các nhóm khác: mỗi nhóm thêm mục riêng ở cuối.
- `Tests/NoizeToolsTests/RecordingAnalyzer.swift`: 15 dòng hồ sơ phân tích cho file mới (`RecordingProfiles.table`), khối cuối bảng.
- `Tests/NoizeToolsTests/RecordingManifestTests.swift`: `recordings.count == 30` thành `>= 30`, và giới hạn `gainDb` mỗi bản thu ±12 thành ±36 (tủ lạnh cần +12,8; TRAVEL đã nới cùng giới hạn). **Các nhóm đều đụng hai dòng này**: khi gộp giữ `>= 30` và ±36.
- `Tests/NoizeToolsTests/RecordingHomeTests.swift` (mới, Release hoặc `NOIZE_FULL_TESTS=1`, 6 test): nhịp đồng hồ, mức/đỉnh/không dự phòng của 9 âm, gió nhẹ nhỏ hơn gió mạnh, quạt đều hơn gió, quạt trần trầm và rộng hơn quạt bàn, máy hút bụi/máy sấy/tủ lạnh không bật tắt.
- Không sửa `catalog.json`, `scenes.json`, Contracts, `project.yml`, `Package.swift`, engine NoizeAudio, engine NoizeDSP.

## Cách cắt file

Bản preview HQ của Freesound (mp3, VBR có tiêu đề Xing/LAME) được cắt **đúng ranh giới khung mp3, không mã hóa lại** bằng một script nhỏ (kèm ghi lại số khung và độ dài trong tiêu đề Xing); AVAudioFile đọc đúng độ dài. Ba khung đầu của mỗi file cắt giữ lại để bộ giải mã dựng "bit reservoir", nên `trim` của mọi file bắt đầu từ 0,2 s. Script nằm ngoài repo; chỉ file kết quả có trong kho. Đợt hai: ceiling_fan×2 và fridge dùng nguyên bản xem trước bitrate thấp (66 kbps/24 kHz, tải cả file); vacuum và hair_dryer dùng bản HQ (vacuum tải đúng đoạn 8–103 s bằng HTTP Range, căn theo khung).

## Đề xuất cho lead (không làm ở nhóm này)

1. **Engine bản thu, crossfade có căn pha cho bản thu nhiều tông** (quạt, máy lạnh, máy giặt): chọn điểm bắt đầu của đoạn kế sao cho tương quan với đoạn đang phát cao nhất trong cửa sổ crossfade (tối đa ±vài chục ms). Bỏ được các chỗ tụt 1–3 dB của `fan` mà vẫn giữ đoạn ngắn (không lặp). Thuộc nhóm engine, không phải nhóm HOME.
2. **Engine sự kiện:** `speedSpread` ±3% và ±3 dB cố định cho mọi sự kiện; với `clock` có thể muốn nhỏ hơn (ví dụ ±0,5 dB, ±0,5%) để nhịp "cơ khí" hơn. Cần một trường trong `EventSpec` (hợp đồng, lead sở hữu) nếu muốn đổi.
3. `docs/10-BAN-THU.md` §5, dòng cuối ("Âm còn lại … nhóm nhà và đi đường …") còn ghi nhóm nhà giữ thuật toán: cần bỏ fan, ceiling_fan, ac, fridge, vacuum, hair_dryer, washer, clock, typing khỏi dòng đó (cả nhóm "Trong nhà" nay phát từ bản thu).
4. Lúc gộp: `recordings.json` mỗi nhóm thêm `recordings` mới và `sounds` mới ở cuối từng đối tượng; riêng `wind_soft` (nhóm HOME) sửa tại chỗ.

## Đợt hai: nguồn đã xét

Tìm ứng viên bằng `fs.py`/`fetch.py` của TRAVEL (bản LQ để sàng, HQ khi cần dải cao) và `screen.swift` của HOME (RMS, đỉnh, mức theo giây, điều biến, tông). Đã loại: quạt trần có giọng người và tiếng cửa hàng (felix.blume 705480), bản có cả đoạn im tuyệt đối (LanDub 209148, tủ lạnh), máy hút bụi có đoạn bật/tắt và đẩy (J3TTF, hadescolossus, craigsmith), máy sấy có đoạn khởi động dài (aliceemily 262455).

## Cách chạy lại

```bash
scripts/audit-recordings.sh                       # NOIZE_AUDIT_ONLY=fan,ac,washer,clock,typing,wind_soft cho riêng nhóm này
tools/swift-test.sh w5-home-release -c release --filter Recording
tools/swift-test.sh w5-home-release -c release    # toàn gói
```
