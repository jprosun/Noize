# noize-w5-travel

Đợt 5, nhóm TRAVEL ("Đi đường và phố"): `airplane`, `car_ride`, `spaceship`, `train`, `city_distant`, `highway`, `cafe`, `library`, `crowd`. Nhánh `wave5/travel`. Góp ý gốc: docs/11 #8 (xe chạy đêm) và #9 (cả nhóm chưa đạt).

## Trạng thái

- **8 âm chuyển sang bản thu CC0** (23 file `travel-*.mp3`, **18,9 MB** trong ngân sách 20 MB): airplane, car_ride, train, city_distant, highway, cafe, library, crowd. **spaceship** giữ thuật toán (không có bản thu thật), chỉnh nhẹ (mục 3).
- Đo bằng engine bản thu thật (`scripts/audit-recordings.sh`): mức −20 ± 1,5 dBFS ở 7/8 âm (ngoại lệ có chủ ý `car_ride` −23,2, mục 2); đỉnh ≤ −1,1 dBFS ở cả 8; mọi tham số có nhãn đổi tiếng (10/10); chỗ nối mượt ở mọi bed; 10 phút không có cặp cửa sổ 20 s nào tương quan ≥ 0,9 (lớn nhất 0,74). Chi tiết ở mục 5.
- **Chưa nghe bằng tai.** Mọi lựa chọn bản thu dựa trên số đo và phổ (spectrogram), không phải nghe. Mục 4 liệt kê chỗ chủ nhân cần nghe và quyết.
- Không xuất WAV, không bật máy ảo, không chạy Debug full suite. Toàn gói Release chạy một lần ở cuối (kết quả ở mục 6).

## 1. Từng âm: trước → sau

Trước: engine thuật toán (`MotorEngine`, `TrainEngine`, `CityEngine`, `BabbleEngine`), nhiễu màu + họa âm + sự kiện mô phỏng. Sau: phát từ bản thu; id, engine/variant, tham số trong catalog giữ nguyên (catalog.json không đổi). Cột "điều khiển" là mục `sounds` trong `recordings.json`.

| âm | sau | nguồn (Freesound, CC0) | tham số → điều khiển |
|---|---|---|---|
| `airplane` | 2 bed: `travel-airplane-calm` (ù trầm, centroid 150 Hz) → `travel-airplane-cruise` (A330, sáng hơn, centroid 320 Hz, vạch ù ~120 Hz) | Kinoton 438972; FillSoko 456092 | `speed` → bedPosition 0…1, gainDb −3…+2, tilt −0,35…+0,25; `humHz` → rate 0,75…1,28 (log): kéo Hz thì cao độ tiếng ù đổi theo |
| `car_ride` | **bed `travel-road-night`** (đêm quê, côn trùng xa, không xe) + **kho 7 lần xe chạy qua** `travel-car-pass-1…7` (mỗi file một chiếc, 18–26 s, từ im lặng lên đỉnh rồi lặng dần) | lastraindrop 751916 (một file gốc 722 s, cắt từ 3 đoạn) | `speed` → eventsPerMinute 0,6…4 (log; mặc định 1,5 lần/phút, `regularity` 0,3 nên hai xe cách nhau ≥ ~12 s), eventGainDb −2…+2; `humHz` → rate 0,96…1,35 (log). Pan ngẫu nhiên −0,85…0,85, lệch mức ±3 dB, tốc độ ±3% (engine) |
| `train` | 2 bed: `travel-train-smooth` (rì rầm êm, centroid 139 Hz) → `travel-train-clack` (toa giường nằm Thái Lan: tiếng bánh gõ ray không đều lên trên nền rì rầm) | avakas 197124; Archos 468244 | `speed` → bedPosition 0,3…1, **rate 0,8…1,25 (log; nhịp gõ ray nhanh/chậm theo tốc độ tàu)**, gainDb −3…+3 |
| `city_distant` | 2 bed: `travel-city-far` (rất xa, phẳng) → `travel-city-near` (gần hơn, nhiều trầm) | BonnyOrbit 645851; Yakobb1 495866 | `traffic` → bedPosition 0…1, gainDb −2…+3, tilt +0,2…−0,3; wet 0,08 |
| `highway` | 2 bed: `travel-highway-wash` (xa lộ xa, êm) → `travel-highway-trucks` (xe tải nặng hơn, nhiều trầm) | visionear 573322; Tom_Kaszuba 658590 | `traffic` → bedPosition 0…1, gainDb −4…+1, tilt +0,25…−0,25 |
| `cafe` | 3 bed: `travel-cafe-quiet` (quán vắng, ồn phòng) → `travel-cafe-chat` (người nói chuyện, ly tách) → `travel-cafe-busy` (đông) | douglasbruce 746428; priesjensen 482990; Vecera_999 706805 | `people` → bedPosition 0…1, gainDb −4…+6; wet 0,1 |
| `library` | 2 bed: `travel-library-quiet` (phòng đọc yên, tiếng giấy/bước chân nhẹ) → `travel-library-whisper` (có tiếng thì thầm) | xkeril 620683, 613781 | `people` → bedPosition 0…1, gainDb −1…+8; wet 0,1 |
| `crowd` | 2 bed: `travel-crowd-market` (chợ, lao xao có giọng riêng lẻ) → `travel-crowd-murmur` (rì rầm đặc, đơn kênh) | felix.blume 868858; gecop 640254 | `people` → bedPosition 0…1, gainDb −9…0; lowpass cố định 6,5 kHz và wet 0,18 (luôn "ở xa") |
| `spaceship` | thuật toán, chỉnh nhẹ (mục 3) | — | không đổi |

Nguồn đầy đủ (URL trang Freesound, người thu) ở `CREDITS.md`. Giấy phép đã đối chiếu trên trang Freesound của từng file đã chọn: mọi trang đều ghi `creativecommons.org/publicdomain/zero/1.0/`.

### Cách làm bản thu

- Tìm bằng bộ lọc `license:"Creative Commons 0"`, tải bản xem trước HQ (~180 kbps) hoặc LQ (66 kbps, 24 kHz) bằng HTTP Range để chỉ lấy đoạn cần, **cắt theo khung MP3 (không mã hóa lại)**, kiểm bằng `afinfo` và giải mã thử. Công cụ tạm (tải, đo phổ, vẽ spectrogram, tìm xe chạy qua) nằm ngoài repo.
- **Bed tối, đều (airplane, city, highway) dùng bản LQ** (66 kbps, băng thông ~11 kHz): phổ khớp bản HQ trong 1 dB tới 8 kHz, nhỏ hơn 3 lần, nên được 90–100 s mỗi bed trong ngân sách. Bed có tiếng người, ray gõ, xe chạy qua giữ HQ.
- Các bản thu quá nhỏ (`travel-road-night`, cafe, library: RMS −47…−52 dBFS) cần gainDb tới +31 dB. Test tĩnh cũ giới hạn ±12 dB nên đã nới thành ±36 (mục 6).
- Nhiều khúc ngắn cho giọng nói: cafe, library, crowd dùng `segmentSeconds [3, 7]`, crossfade 0,75 s; với khúc 5–12 s, cafe và crowd lặp 0,91 và 0,92 (≥ 0,9, trượt) vì bed chỉ 41–48 s.

## 2. car_ride (góp ý #8): thiết kế

Chủ nhân muốn không gian rộng hơn, xe qua lại thưa, có khoảng lặng. Hiểu là cảnh **đường đêm rộng có xe thỉnh thoảng chạy qua** (như lead nói); id và tham số giữ nguyên.

- **Bed** là đoạn vắng xe của một bản thu đường quê ban đêm: tiếng côn trùng xa (dải ~3–6 kHz), thỉnh thoảng chim nhỏ, hầu như không có gì dưới 1 kHz. Lowpass 7 kHz và tilt −0,25 làm nó dịu hơn.
- **Xe chạy qua**: bản gốc có khoảng 20 lần xe chạy qua trong 12 phút, mỗi lần đỉnh nhọn 1–2 s, hai bên là đoạn tiến lại/đi xa ~10 s, giữa các xe thường 20–60 s im lặng. Chọn 7 lần (30–39 dB trên nền đo trong dải 100–4000 Hz: có xe gần, xe xa), mỗi lần một file riêng để engine phát từng chiếc một (cắt `cuts` trong một file sẽ sinh thêm "sự kiện" là đoạn nghỉ).
- **Chung một gainDb (−1,1 dB) cho cả 7 chiếc**, không chuẩn hóa từng chiếc về −6 dBFS, để xe xa vẫn nhỏ hơn xe gần (hai chiếc xa nhất, pass-4 và pass-5, đỉnh thấp hơn 5–7 dB).
- Mặc định 1,5 xe/phút (`speed` 0,5), `regularity` 0,3 (không dồn hai chiếc sát nhau); kéo `speed` lên 1 thì 4 xe/phút (tăng sự kiện +78% đo được), xuống 0 thì 0,6 xe/phút.
- **Mức: ngoại lệ có chủ ý.** RMS toàn cục −23,2 dBFS (thấp hơn chuẩn 3,2 dB), đỉnh xe tới khoảng −2 dBFS. Không thể đạt −20 mà vẫn giữ nền yên: xe chỉ chiếm 1–2 s năng lượng mỗi lần, nên RMS −20 buộc nền phải ~−21 dBFS (côn trùng ù to, xe chìm vào nền). Muốn −20 thì tăng `car_ride.bed` (gainDb của mục `sounds.car_ride`), đổi lại nền ồn hơn. **Chủ nhân nghe và quyết.**
- Mô tả trong catalog ("Ngồi trong xe chạy đường dài ban đêm") không còn đúng; đề xuất sửa ở `docs/CONTRACT-CHANGES.md`.

## 3. spaceship: giữ thuật toán

Không có bản thu thật. Render 90 s (đo, không nghe): RMS −20,2, đỉnh −7,8, tâm phổ 100 Hz, lệch mức 10–90% chỉ 0,9 dB, gần đơn kênh (tương quan trái-phải 0,94), có nhịp đập ~1,9 s do các họa âm lệch tần. Nghe thô ở chỗ **quá tĩnh và quá hẹp**. Đổi trong `MotorEngine.swift` (chỉ nhánh `spaceship`, các variant khác không đổi):

1. `rho` (tương quan hai kênh của nền) 0,8 → 0,55: rộng hơn (tương quan 0,94 → 0,85).
2. Mức "thở" ±1,5 dB theo `RandomWalk` sẵn có (`walkB`), và tần số cắt lọc trôi ±20% theo sine 0,05 Hz.

Giữ nguyên `outputGain` (mức vẫn −20,3). 65 test của `LifeEngineTests` (có spaceship: mức, đỉnh, vạch ù 55 Hz, năng lượng trên 3 kHz < 5%, benchmark) vẫn xanh. **Chưa nghe**; đổi nhỏ nên rủi ro thấp, nhưng nếu nghe vẫn thô thì cần thêm lớp mới (ví dụ nhịp tim tàu, tiếng hệ thống xa), việc đó nên làm khi MotorEngine không còn bị nhóm HOME sửa chung.

## 4. Điều chưa chắc, cần chủ nhân nghe

1. **cafe, crowd, library (thì thầm): giọng nói có nghe rõ chữ không.** Bản thu là người thật. Chọn bản có tiếng rì rầm, chợ nước ngoài (Guyane thuộc Pháp), quán xa; lowpass 6,5 kHz và vang nhẹ cho crowd. Số đo không nói được độ rõ chữ; `travel-library-whisper` có đoạn thì thầm với họa âm rõ (đã loại 2 chỗ to nhất bằng `exclude`). Nếu nghe rõ chữ ở đâu, ghi giây tương ứng, loại bằng `exclude`.
2. **car_ride**: nền côn trùng (khoảng −25 dBFS RMS sau lowpass/tilt, suy từ tổng −23,2 trừ phần xe) có làm dịu không, hay cần bỏ hẳn (nền yên hơn, xe nổi hơn)? Xe chạy qua có đủ thưa (1,5 xe/phút) và có tiếng nào chói không (xe chạy qua gần có thể có tiếng nhựa đường, phanh).
3. **train**: tiếng gõ ray của toa Thái Lan không đều và có tiếng loảng xoảng, khác "bánh xe gõ đều" trong mô tả catalog. Nếu chủ nhân muốn êm hơn thì kéo `speed` xuống.
4. **LQ (66 kbps)** cho 6 bed tối: đo phổ khớp, nhưng chưa nghe có "bọt khí" của MP3 bitrate thấp hay không. Nếu có: tải lại bản HQ (thêm khoảng 10 MB, vượt ngân sách 20 MB, phải cắt ngắn bed).
5. **spaceship**: mục 3.
6. **highway**: `travel-highway-trucks` có xe tải nặng chạy qua theo lượt (mức dao động ~6 dB), khác "xe chạy vù vù liên tục"; có thể nghe thấy từng lượt.

## 5. Số đo (engine bản thu thật, Release, 48 kHz)

Mức ở tham số mặc định, 60 s (sau 2 s đầu):

| âm | RMS | RMS có cổng | K-weighted | đỉnh | mẫu > 0,7 | mất do trần |
|---|---|---|---|---|---|---|
| airplane | −20,2 | −20,2 | −18,7 | −6,8 | 0 % | 0 dB |
| car_ride | **−23,2** | −23,2 | −17,6 | −6,8 (60 s này chỉ có xe xa; đỉnh xe tối đa ~−2) | 0 % | 0 dB |
| train | −21,1 | −21,0 | −20,5 | −1,2 | 0,01 % | 0 dB |
| city_distant | −19,8 | −19,8 | −17,3 | −5,8 | 0 % | 0 dB |
| highway | −20,0 | −19,9 | −21,4 | −3,6 | 0 % | 0 dB |
| cafe | −20,4 | −20,5 | −20,0 | −1,5 | 0 % | 0 dB |
| library | −21,1 | −21,1 | −19,5 | −1,1 | 0 % | 0 dB |
| crowd | −20,0 | −20,0 | −17,4 | −2,7 | 0 % | 0 dB |

Chỉnh được (§6: ≥ 1,5 dB RMS, hoặc ≥ 15% trọng tâm phổ, hoặc ≥ 30% sự kiện), 20 s ở min và max:

| âm.tham số | ΔRMS (dB) | Δ trọng tâm | Δ sự kiện |
|---|---|---|---|
| airplane.speed | 2,7 | 124 % | — |
| airplane.humHz | 0,2 | 55 % | — |
| car_ride.speed | 0,1 | 2 % | **78 %** |
| car_ride.humHz | 1,4 | 22 % | — |
| train.speed | 5,6 | 98 % | — |
| city_distant.traffic | 5,3 | 32 % | — |
| highway.traffic | 7,2 | 38 % | — |
| cafe.people | 7,1 | 7 % | — |
| library.people | 8,5 | 3 % | — |
| crowd.people | 9,3 | 5 % | — |

Cả 10/10 đạt. Chỗ nối (cửa sổ 50 ms quanh mọi chỗ nối): sâu nhất 3,9 dB (train, nội dung train cũng dao động tới 3,3 dB), 3,7 dB (highway, cafe; cafe có 1 chỗ trong 23 nối sâu quá 3 dB, audit vẫn tính đạt); trung vị dip −1,1…+0,9 dB; bước nhảy mẫu lớn nhất ở nối không vượt toàn bộ file. Không lặp 10 phút (lớn nhất giữa hai cửa sổ 20 s): airplane 0,70, car_ride 0,65, train 0,63, city_distant 0,53, highway 0,74, cafe 0,70, library 0,56, crowd 0,53. Không underrun ở âm nào.

## 6. Thay đổi file ngoài data âm

| File | Đổi gì | Lý do |
|---|---|---|
| `Resources/Recordings/recordings.json` | +23 mục `recordings`, +8 mục `sounds` | ghép theo khóa (luật 5) |
| `Resources/Recordings/CREDITS.md` | +nguồn và bảng "Dùng cho âm" | luật 3 |
| `Tests/NoizeToolsTests/RecordingAnalyzer.swift` | +23 dòng `RecordingProfiles.table` (sau `tanpura`) | công cụ phân tích đòi một profile cho mỗi bản thu |
| `Tests/NoizeToolsTests/RecordingManifestTests.swift` | `count == 30` → `>= 30` (đổi tên test); giới hạn `gainDb` ±12 → ±36 | thêm bản thu; bản thu nhỏ cần +31 dB. Các nhóm khác cũng sẽ đụng hai dòng này: giữ phiên bản `>=` |
| `NoizeDSP/Engines/MotorEngine.swift` | chỉ nhánh spaceship (2 chỗ, 8 dòng) | mục 3 |
| `docs/CONTRACT-CHANGES.md` | đề xuất sửa mô tả catalog của 5 âm | không tự sửa catalog.json |

Dung lượng thư mục data: 30 file cũ 58 MB + 18,9 MB.

## 7. Việc cho lead

- Ghép `recordings.json`: mục của tôi gồm các khóa `travel-*` trong `recordings` và 8 id trong `sounds` (airplane, car_ride, train, city_distant, highway, cafe, library, crowd). Bảng `RecordingProfiles.table` và hai dòng trong `RecordingManifestTests.swift` có thể xung đột chữ với nhóm khác: giữ hợp của mọi dòng.
- `MotorEngine.swift` cũng là engine của nhóm HOME (fan, ac, washer): tôi chỉ sửa nhánh `spaceship`, nên xung đột nếu có chỉ ở chỗ lân cận.
- Mô tả catalog (cần lead sửa): `car_ride`, `cafe`, `library`, `crowd` còn ghi "(mô phỏng)" hoặc "ngồi trong xe". Đề xuất ở `docs/CONTRACT-CHANGES.md`.
- Bộ nhớ: 8 lớp bản thu cùng lúc tăng ≤ 80 MB (§6) chưa đo lại cho 8 âm TRAVEL; mỗi lớp dùng ring buffer nhỏ như các bản thu cũ, bed LQ 24 kHz thì ít hơn.
