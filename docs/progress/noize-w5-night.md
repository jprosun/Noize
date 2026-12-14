# noize-w5-night

Đợt 5, nhóm NIGHT: danh mục "Đêm và sinh vật" (`crickets`, `night_insects`, `birds_morning`, `birds_forest`, `cicadas`, `frogs`, `owl`, `cat_purr`). Nhánh `wave5/night`. Góp ý gốc của chủ nhân (docs/11 mục 1, dòng 1): cả danh mục chưa tự nhiên. Có hai vòng: vòng 1 thay nguồn tiếng, vòng 2 theo bổ sung của lead (nghiên cứu myNoise, SoundAsleep): tiếng kêu nổi bật không nằm trong bed ngắn, `birds_forest` dịu và xa, côn trùng tần cao dịu hơn.

## Trạng thái

- **Cả 8 âm phát từ bản thu CC0**, không âm nào còn ở thuật toán (engine `insects`, `birds`, `frogs`, `purr` trong NoizeDSP giữ nguyên làm dự phòng khi thiếu file). Id, engine/variant, tham số trong catalog không đổi; mọi tham số có nhãn nối với điều khiển và đổi được tiếng (mục 6).
- **20 file `night-*.mp3`, 10,49 MB** (ngân sách 12 MB), thay 4 file cũ `crickets-close`, `crickets-night`, `birds-dawn`, `birds-forest` (đã xóa). Nguồn và đoạn dùng ở `CREDITS.md`, mục "Bản thu nhóm NIGHT".
- Số đo (mục 6): 8/8 âm mức −20 ± 1,5 dBFS (owl: RMS có cổng −19,6; côn trùng cố ý ở −21,1…−21,2, mép dưới của dung sai, cho dịu), đỉnh ≤ −1 dBFS, 12/12 tham số có nhãn chỉnh được, mọi chỗ nối mượt, 10 phút không lặp (tương quan 20 s lớn nhất 0,70 so với ngưỡng 0,9). Test `Recording*` xanh, toàn gói Release xanh (mục 9).
- **Vòng 2:** tiếng chim, ếch, cú nổi bật là **sự kiện từ kho riêng** (12–28 tiếng mỗi kho), mỗi tiếng quay lại sau trung bình 4–23 phút (mục 4); côn trùng tần cao mặc định dịu hơn (mục 5).
- **Chưa nghe bằng tai.** Mọi lựa chọn dựa trên số đo và phổ thời gian–tần số (spectrogram); xem mục 8 những chỗ cần chủ nhân nghe.

## 1. Vì sao 4 âm bản thu cũ chưa tự nhiên (số đo)

Đo bằng phổ và dải năng lượng trên chính 4 file cũ (lấy từ git):

| file cũ | phát hiện |
|---|---|
| `crickets-close` | Một con dế đơn trong hộp. 99,9% năng lượng ở 1,5–6 kHz (một xung 4,35 kHz + hài 8,7 kHz), nền **im lặng số** (cửa sổ thấp nhất thấp hơn trung vị 56 dB: bị cổng nhiễu). Tiếng dế đơn đều như máy ở giữa khoảng trống. |
| `crickets-night` | Dàn dế dày nhưng nhiễu dải rộng, 64% năng lượng trên 6 kHz, ít thân tiếng (dưới 1,5 kHz chỉ 1,6%): nghe chói và "xì". |
| `birds-dawn`, `birds-forest` | Bị **lọc bỏ tần thấp** từ kho nguồn (dưới 1,5 kHz chỉ 1,2% và 0,7% năng lượng): chim nghe mỏng, mất thân và không khí rừng. Chim nằm hết trong bed 120 s, nên một tiếng nổi bật quay lại sau chừng 2 phút. |
| ánh xạ | `crickets`/`night_insects` trộn **cùng lúc** hai bản thu khác loài (equal-power); `pitchHz` đổi `rate` ±30% (dế nghe như băng nhanh/chậm). |

## 2. Đường chuẩn bị bản thu

1. Tìm trên freesound.org (`license:"Creative Commons 0"`, đối chiếu lại dòng giấy phép trên trang từng âm; 16 bản gốc, đều CC0), tải **bản preview HQ** (`cdn.freesound.org/previews/.../*-hq.mp3`) về thư mục tạm riêng. Chỉ đọc, giải mã bằng `afconvert`; không chạy file tải về.
2. Chọn bằng số đo và spectrogram (ảnh phổ): loại bản có tiếng người, xe, chuông, máy bay, tiếng đập mic, khỉ; tìm khoảng "xung" bằng dải 30–300 Hz và 300–1200 Hz so với trung vị; bản thu có nền cổng nhiễu hoặc lọc tần thấp bị loại.
3. Cắt đoạn đẹp nhất, lọc thông cao nhẹ để bỏ ù gió (100 Hz với dế cây; 150 Hz chim rừng; 250 Hz ếch ruộng; 500 Hz chim mùa xuân vì bản gốc có 93% năng lượng dưới 200 Hz; 1 kHz dế đồng vì nền gió/bão 200–1500 Hz chiếm 45% năng lượng), chuẩn hóa RMS −22 dBFS, đỉnh ≤ −1 dBFS.
4. **Tách tiếng kêu nổi bật khỏi nền (vòng 2, `pool.py`):** dò cụm tiếng kêu bằng đường bao dải 1,2–10 kHz (ếch 0,8–4,5 kHz) vượt nền cục bộ (phân vị 25% trong ±4 s) ≥ 9 dB (chim) hoặc 14 dB (ếch, chim bình minh dày). Mỗi cụm cắt thêm 0,3 s trước và 0,5–0,6 s sau, làm mờ vào 60 ms ra 150 ms, ghép nối tiếp vào một file sự kiện, `cuts` đặt ở chỗ nối (mỗi lát một tiếng); mức các tiếng được kéo gần nhau (giảm nửa độ lệch dB so với trung vị). **Nền** là chính bản gốc đã cắt bỏ mọi cụm nổi bật (kèm 0,2 s đệm), giữ đoạn liền ≥ 3 s, nối bằng crossfade 0,5 s.
5. Mã hóa lại MP3 (LAME) 44,1 kHz, 48–96 kbps (mono nếu nguồn mono) cho vừa 12 MB. Mọi file 44,1 kHz vì engine sự kiện đòi các file của một âm cùng tần số lấy mẫu (`RecordingLibrary`).
6. `scripts/analyze-recordings.sh` → `gainDb`, `trim`, `rootHz`; `cuts` của sự kiện do bước 4 ghi lại.

## 3. Từng âm: trước → sau

| âm | trước | sau | ánh xạ chính |
|---|---|---|---|
| `crickets` | bed `crickets-close` ↔ `crickets-night` (một dế trong hộp ↔ nhiễu dày) | `night-crickets-tree` (TRP 616609: dế cây đô thị, 2,9 kHz thuần, nền yên) ↔ `night-crickets-field` (Defelozedd94 522299: dàn dế vườn, lọc ≥ 1 kHz) | density → bedPosition 0,1–0,9, gainDb −4…+4; pitchHz → rate 0,87–1,17 (đúng 1,0 ở mặc định); motionDb 1,5; **lowpass 6,5 kHz, tilt −0,4** |
| `night_insects` | cùng hai bản dế | `night-insects-jungle` (SarahAGGross 737478: rừng đêm Colombia, loại tiếng khỉ) ↔ `night-insects-mulu` (absent1010 615011: rừng Mulu, Borneo, nhiều loài nối nhau) | density → bedPosition 0–1, gainDb ±4; pitchHz → rate 0,90–1,20; motionDb 1; **lowpass 6 kHz, tilt −0,5** |
| `cicadas` | thuật toán (`insects`/cicadas) | `night-cicadas-pulse` (dethrok 272169: ve Ý, nhịp xung) ↔ `night-cicadas-orchestra` (Jedo 396810: dàn ve Hy Lạp, 45–135 s đều) | density → bedPosition 0–1, gainDb −4…+3; pitchHz → rate 0,80–1,10; **lowpass 6,5 kHz, tilt −0,4** |
| `frogs` | thuật toán (`frogs`/paddy) | **nền** `night-frogs-paddy` (rakun_id123 770270: ruộng lúa ban đêm) ↔ `night-frogs-marsh` (spiritvegetable 391437: đầm ếch kêu dày), cả hai liên tục, không có tiếng nổi bật; **sự kiện** `night-frogs-calls` (28 tiếng ếch cắt từ RealSquink 826445) | density → eventsPerMinute 1,5–12 (mặc định 6,75), bedPosition 0–1, gainDb ±4; pitchHz → rate 0,84–1,29; pan ±0,7 |
| `birds_morning` | bed `birds-forest` ↔ `birds-dawn` (đều bị lọc tần thấp, mọi tiếng nổi bật nằm trong bed) | **nền dịu** `night-birds-bed-woods` ↔ `night-birds-bed-spring`; **sự kiện** 53 tiếng: `night-birds-calls-dawn` (19, Synge101 611453, bình minh Ireland), `night-birds-calls-morning` (20, myrinvp 472708, 4:30 sáng), `night-birds-calls-woods` (14, pborel 474342, rừng Trung Âu) | density → eventsPerMinute 2–14 (mặc định 9,2), bedPosition 0,2–0,9; pan ±0,7 |
| `birds_forest` | cùng hai bản chim | **nền dịu** `night-birds-bed-spring` (unfa 188838) ↔ `night-birds-bed-woods`; **sự kiện** 26 tiếng: `night-birds-calls-woods` (14), `night-birds-calls-spring` (12). **Xa và dịu:** lowpass 7,5 kHz, tilt −0,2, vang `wet` 0,15, width 1,2, sự kiện thưa | density → eventsPerMinute 1–7 (mặc định 3,1), bedPosition 0–0,5; pan ±0,8 |
| `owl` | thuật toán (`birds`/owl) | **sự kiện** 20 tiếng cú Tawny: `night-owl-calm` (10, BlueDelta 367964, vang tự nhiên, loại chuông nhà thờ), `night-owl-tawny` (4, Elanor1995 688869), `night-owl-castle` (6, Patrick_Corra 745208); nền `night-owl-air` rất nhỏ (−57 dBFS, từ dế đồng) | density → eventsPerMinute 0,4–5 (mặc định 1,3), pan ±0,6 |
| `cat_purr` | thuật toán (`purr`/cat) | `night-cat-purr` (gecop 522115: mèo đực hiền, mic sát, đoạn ổn định nhất 220–320 s trong bản 423 s) | rateHz → rate 0,79–1,21, gainDb ±1,2; motionDb 1,2 |

## 4. Tiếng kêu nổi bật lặp lại sau bao lâu (yêu cầu của lead)

Tính từ `recordings.json` ở tham số mặc định: engine chọn **nguồn** đồng đều, rồi **lát** đồng đều trong nguồn, nên một tiếng quay lại trung bình sau `số nguồn × số lát ÷ eventsPerMinute`.

| âm | kho | tốc độ mặc định | một tiếng nổi bật quay lại sau (trung bình) |
|---|---|---|---|
| `birds_morning` | 53 tiếng (dawn 19, morning 20, woods 14) | 9,2 tiếng/phút | **4,6–6,5 phút** (dawn 6,2; morning 6,5; woods 4,6) |
| `birds_forest` | 26 tiếng (woods 14, spring 12) | 3,1 tiếng/phút | **7,7–9,0 phút** (spring 7,7; woods 9,0) |
| `frogs` | 28 tiếng | 6,75 tiếng/phút | **4,1 phút** (nền liên tục, không có tiếng nổi bật) |
| `owl` | 20 tiếng (calm 10, tawny 4, castle 6) | 1,32 tiếng/phút | **9,1–22,7 phút** (tawny 9,1; castle 13,6; calm 22,7) |
| `crickets`, `night_insects`, `cicadas`, `cat_purr` | nền liên tục 72–102 s | không có sự kiện | không có tiếng nổi bật: bộ dò cụm ≥ 12 dB chỉ thấy 2 "cụm" là hai đầu file (mờ vào/ra); `night-cicadas-pulse` có nhịp xung đều (21 cụm giống nhau) nên là nhịp chứ không phải tiếng riêng. Nền lặp theo độ dài file (1–1,7 phút) nhưng đồng chất |

Trước đó (vòng 1), `birds_*` có mọi tiếng nổi bật trong bed 31–92 s: quay lại sau khoảng 1–1,5 phút, `frogs`/`owl` ở thuật toán (không lặp thật). Kho nhỏ nhất là 4 tiếng (`night-owl-tawny`), nhưng kho đó chỉ chiếm 1/3 số lần chọn nguồn.

## 5. Côn trùng tần cao dịu hơn (yêu cầu của lead)

Mặc định `crickets`, `night_insects`, `cicadas` thêm `lowpassHz` (6 500, 6 000, 6 500 Hz) và `tilt` (−0,4, −0,5, −0,4; cặp shelf ±6 dB: sáng giảm khoảng 2,4–3 dB, trầm tăng tương ứng), và `gainDb` đặt để RMS ở **−21,1…−21,2 dBFS** (mép dưới của −20 ± 1,5) thay vì −20. Độ to theo tai (K-weighted) xuống từ −13,4…−13,9 còn **−14,9…−15,2** (khoảng 1,3 dB nhỏ hơn, và bớt hẳn dải trên 6 kHz). `night-insects-jungle` có 85% năng lượng trên 6 kHz nên chịu cắt nhiều nhất. Thanh cắt chói của lớp vẫn chỉnh thêm được; các điều khiển này là hằng số trong `recordings.json`, không đổi tham số catalog. Mức −21,2 vẫn đạt test (đo cả bằng test của nhóm trước: −20 ± 1,5).

## 6. Số đo cuối (engine bản thu thật, `scripts/audit-recordings.sh`, 8 âm)

### 6.1 Mức, đỉnh (60 s, mặc định)

| âm | RMS | RMS có cổng | K-weighted | đỉnh | mẫu > 0,7 (%) | mất do trần (dB) | underrun |
|---|---|---|---|---|---|---|---|
| birds_forest | -20.6 | -20.6 | -16.2 | -1.4 | 0.00 | 0.0 | 0 |
| birds_morning | -20.6 | -20.7 | -15.6 | -1.2 | 0.00 | 0.0 | 0 |
| cat_purr | -19.7 | -19.8 | -19.7 | -2.1 | 0.01 | 0.0 | 0 |
| cicadas | -21.2 | -21.2 | -14.9 | -3.0 | 0.00 | 0.0 | 0 |
| crickets | -21.2 | -21.2 | -15.2 | -3.8 | 0.00 | -0.0 | 0 |
| frogs | -20.0 | -20.0 | -14.5 | -4.9 | 0.00 | -0.0 | 0 |
| night_insects | -21.1 | -21.1 | -15.0 | -3.6 | 0.00 | 0.0 | 0 |
| owl | -31.1 | -19.6 | -15.7 | -5.2 | 0.00 | -0.0 | 0 |

### 6.2 Chỉnh được (20 s min/max)

| âm | tham số | ΔRMS (dB) | Δ trọng tâm (%) | Δ sự kiện (%) | Δ chu kỳ (%) | Δ dao động mức (dB) | đạt |
|---|---|---|---|---|---|---|---|
| birds_forest | density (0.0→1.0) | 0.5 | 8 | 92 | 0 | 0.3 | có |
| birds_morning | density (0.0→1.0) | 1.2 | 18 | 81 | 0 | 0.0 | có |
| cat_purr | rateHz (18.0→32.0) | 3.4 | 3 | 0 | 0 | 0.3 | có |
| cicadas | density (0.0→1.0) | 8.7 | 22 | 0 | 0 | 1.5 | có |
| cicadas | pitchHz (2000.0→8000.0) | 1.9 | 32 | 0 | 0 | 0.4 | có |
| crickets | density (0.0→1.0) | 7.4 | 15 | 0 | 0 | 0.2 | có |
| crickets | pitchHz (2000.0→8000.0) | 0.9 | 31 | 0 | 0 | 0.4 | có |
| frogs | density (0.0→1.0) | 8.2 | 13 | 86 | 0 | 0.2 | có |
| frogs | pitchHz (150.0→900.0) | 0.0 | 54 | 0 | 0 | 0.4 | có |
| night_insects | density (0.0→1.0) | 10.0 | 32 | 0 | 0 | 1.8 | có |
| night_insects | pitchHz (2000.0→8000.0) | 2.1 | 15 | 0 | 0 | 0.1 | có |
| owl | density (0.0→1.0) | 1.0 | 10 | 88 | 0 | 2.1 | có |

### 6.3 Chỗ nối (120 s)

| âm | bed | số chỗ nối | dip chỗ nối (trung vị, dB) | dip nội dung (trung vị) | sâu nhất | p95 nội dung | so với ±150 ms | bước nhảy lớn nhất ở nối / toàn bộ | đạt |
|---|---|---|---|---|---|---|---|---|---|
| birds_forest | 0 | 16 | 0.30 | 0.23 | 1.47 | 1.57 | 0.91 | 0.234 / 0.533 | có |
| birds_forest | 1 | 15 | 0.23 | 0.23 | 2.54 | 1.55 | 0.36 | 0.163 / 0.533 | có |
| birds_morning | 0 | 17 | -0.04 | 0.34 | 1.49 | 2.22 | 0.92 | 0.585 / 0.585 | có |
| birds_morning | 1 | 17 | 0.16 | 0.30 | 2.96 | 2.16 | 0.80 | 0.357 / 0.585 | có |
| cat_purr | 0 | 18 | 0.10 | 0.68 | 6.62 | 6.12 | 1.74 | 0.028 / 0.057 | có |
| cicadas | 0 | 16 | -0.31 | 0.30 | 3.18 | 3.38 | 2.13 | 0.301 / 0.414 | có |
| cicadas | 1 | 13 | 0.35 | 0.29 | 3.20 | 3.38 | 1.50 | 0.247 / 0.414 | có |
| crickets | 0 | 12 | -0.10 | 0.12 | 1.63 | 3.48 | 2.34 | 0.298 / 0.298 | có |
| crickets | 1 | 12 | -0.33 | -0.00 | 3.45 | 3.29 | 1.54 | 0.202 / 0.298 | có |
| frogs | 0 | 13 | 0.12 | 0.11 | 0.86 | 1.57 | 1.24 | 0.147 / 0.188 | có |
| frogs | 1 | 13 | -0.34 | 0.11 | 0.54 | 1.56 | 0.58 | 0.147 / 0.188 | có |
| night_insects | 0 | 13 | -0.04 | 0.14 | 2.09 | 1.82 | 0.32 | 0.287 / 0.323 | có |
| night_insects | 1 | 13 | 0.21 | 0.16 | 2.19 | 1.70 | 0.46 | 0.244 / 0.323 | có |
| owl | 0 | 14 | 1.75 | 1.04 | 4.29 | 13.46 | 3.90 | 0.060 / 0.084 | có |

### 6.4 Không lặp 10 phút

| âm | tương quan lớn nhất giữa hai cửa sổ 20 s | underrun | đạt (< 0,9) |
|---|---|---|---|
| birds_forest | 0.595 | 0 | có |
| birds_morning | 0.433 | 0 | có |
| cat_purr | 0.637 | 0 | có |
| cicadas | 0.576 | 0 | có |
| crickets | 0.401 | 0 | có |
| frogs | 0.564 | 0 | có |
| night_insects | 0.652 | 0 | có |
| owl | 0.695 | 0 | có |

Trước vòng 1 (docs/progress/noize-sound-recorded.md mục 7): `crickets` −19,9 (đỉnh −5,1), `night_insects` −20,0, `birds_morning` −20,5, `birds_forest` −20,2; lặp 0,456 / 0,677 / 0,490 / 0,593.

## 7. Quyết định và bài học đáng nhớ (cho các nhóm sau)

- **Đoạn texture ngắn làm tăng lặp.** Nguồn < ~100 s với đoạn 5–12 s cho tương quan 20 s tới 0,89–0,94 (do luật "không chọn lại vùng vừa phát trong 30 giây" của engine buộc quay lại cùng vùng). Đoạn 4–10 s hạ xuống 0,41–0,64. Nguồn mèo ban đầu 50 s (0,94) được thay bằng đoạn 100 s ổn định nhất của bản gừ dài.
- **Âm thưa: nền phải dưới cổng −50 dBFS, hoặc chấp nhận bù mức.** "RMS có cổng" bỏ khối 100 ms ≤ −50 dBFS, nên nền nghe được pha loãng trung bình với tiếng cú thưa. Nền cú chỉ −57 dBFS (gần như không nghe được, nhưng đủ để cửa sổ giữa hai tiếng cú không im lặng số: im lặng số làm phép không lặp báo giả 1,000). Với chim/ếch (nền dịu + sự kiện), mức −20 đạt bằng cách để nền ~ −24 dBFS và sự kiện cao hơn nền khoảng 3–10 dB; không thể vừa "chim thưa" vừa nền rất nhỏ mà đạt −20 RMS.
- **Audit chỗ nối với bed không hoạt động là ngẫu nhiên.** `audit-recordings.sh` đo seam của mọi bed trên tín hiệu trộn, kể cả bed trọng số 0 ở bedPosition mặc định. Với nội dung có nhịp kêu rời (bản ếch "wetland" thử trước làm bed) trung vị 13 mẫu dao động 6,6–12,6 dB giữa các lần chạy và có khi KHÔNG. Chọn bed liên tục (paddy, marsh: dip nội dung 0,08 dB) thì ổn định; tiếng ếch rời đưa vào kho sự kiện (không có seam).
- **Mức theo tham số tương đối với mặc định** (như nhóm trước), hằng `gainDb` bù theo số đo engine thật.
- **Chuẩn hóa trước khi mã hóa.** Các bản preview rất nhỏ (RMS −50 dB); `gainDb` +30 dB trong manifest vi phạm test (|gainDb| ≤ 12) và để bộ mã hóa làm việc ở mức quá thấp. Mọi file được chuẩn hóa RMS −22 dBFS trước khi mã hóa, `gainDb` còn ≤ 4,5.

## 8. Cần chủ nhân nghe (chưa nghe bằng tai)

1. **Tổng thể 8 âm**: có đỡ "máy móc" chưa. Đặc biệt `crickets` (hai bed trộn cùng lúc ở density 0,5) và `night_insects`.
2. **Chim (vòng 2):** nền rừng chỉ còn 31 s và 56 s sau khi cắt tiếng kêu nổi bật, rất dịu; tiếng chim đến từ sự kiện ngẫu nhiên (pan ngẫu nhiên, ±3 dB, tốc độ ±3%). Có thể nghe thưa hơn bản cũ ở `birds_forest` (3,1 tiếng/phút) và dày hơn ở `birds_morning` (9,2 tiếng/phút); hai sợi `density` đổi chính số tiếng/phút. Chỗ cắt tiếng kêu (mờ vào 60 ms, ra 150 ms) có thể nghe như cắt cụt đuôi vang nếu tiếng kêu có đuôi dài.
3. **Loài là châu Âu hoặc châu Mỹ, không phải Việt Nam**: ve (Hy Lạp, Ý), chim (Ireland, Trung Âu), cú Tawny (châu Âu), ếch (Bắc Mỹ). Côn trùng rừng (Borneo, Colombia) thuộc vùng nhiệt đới nên gần tai hơn; ếch ruộng không ghi nơi thu. CC0 chỉ có thế; nếu chủ nhân có bản thu CC0 hoặc tự thu thì thay file cùng tên.
4. **`frogs`:** nền ếch ruộng/đầm liên tục cộng các tiếng ếch rời từ một bản thu khác (ếch đầm lầy Bắc Mỹ); hai loại ếch trộn có thể nghe lệch. `density` giờ đổi cả số tiếng ếch rời, mức và nền.
5. **`owl`:** 20 tiếng, tiếng ít nhất (tawny) quay lại sau chừng 9 phút. Nền không khí −57 dBFS gần như không nghe; muốn có tiếng côn trùng nhẹ phía sau thì ghép `owl` với `crickets` trong mix. Tiếng vang của `night-owl-calm` là vang tự nhiên; hai bản kia khô hơn.
6. **`cat_purr`:** `rateHz` 18–32 → `rate` 0,79–1,21 là đổi cao độ và nhịp ±20% (không phải đúng Hz), kèm đổi mức ±1,2 dB để thanh chỉnh nghe ra. Mic sát nên có tiếng lông và hơi thở xen vào.
7. **`night_insects` / `night-insects-mulu`:** có vài bước tăng 5–6 dB trong 0,25 s (một nhóm côn trùng bật lên) mỗi 20–25 s; có thể nghe như đợt sóng.
8. Mức nghe thực (K-weighted) khác nhau: mèo −19,7, chim −15,6…−16,2, ếch −14,5, côn trùng −14,9…−15,2; lead nên nghe cân với âm khác. Côn trùng cố ý ở −21,2 RMS (mục 5): nếu nghe vẫn to thì hạ thêm bằng thanh lớp, nếu nhỏ quá thì nâng 1 dB là về −20.

## 9. Thay đổi trong repo

- Dữ liệu: `Resources/Recordings/` (20 file mới, 4 file cũ xóa, `recordings.json`: 4 mục `recordings` cũ xóa, 20 mục mới; `sounds`: 4 mục thay, 4 mục mới `cicadas`, `frogs`, `owl`, `cat_purr`), `CREDITS.md`.
- Test (giữ nguyên hành vi, đổi dữ liệu): `Tests/NoizeToolsTests/RecordingAnalyzer.swift` (bảng `RecordingProfiles.table`: bỏ 4 mục cũ, thêm 20 mục `night-*`), `RecordingManifestTests.swift` (`recordings.count == 30` → `>= 30`; danh sách bản thu có `rootHz` dùng tên mới), `Tests/NoizeAudioTests/RecordingTestSupport.swift` (fixture `birds_morning` trỏ `night-birds-bed-spring`/`night-birds-bed-woods`, `gainDb` 2,0 và 2,5).
- **Không đổi** `catalog.json`, hợp đồng, engine NoizeAudio/NoizeDSP.
- Kiểm: `scripts/audit-recordings.sh` (mục 6), `tools/swift-test.sh w5-night-release -c release --filter Recording` (xanh), toàn gói Release một lần (mục 10).

### Khi lead gộp 5 nhóm

- `recordings.json`: tôi chỉ thêm/xóa mục `night-*` và 4 cũ, sửa 8 mục `sounds` của nhóm; gộp theo khóa. Bố cục file giữ nguyên định dạng của công cụ nhóm trước.
- `RecordingProfiles.table`, `recordings.count == 30` và `CREDITS.md` mọi nhóm đều chạm: xung đột văn bản nhỏ, gộp tay (mỗi nhóm một khối riêng).
- Đề xuất `docs/CONTRACT-CHANGES.md`: bỏ chữ "(mô phỏng)" trong `description` của `birds_morning` và `birds_forest` trong `catalog.json` (giờ là bản thu thật).

## 10. Toàn gói Release

`tools/swift-test.sh w5-night-release -c release` (một lần, sau khi dữ liệu vòng 2 chốt): 4 gói test Swift Testing xanh (24, 268, 120 và 87 test), gồm `RecordingEngineTests`, `RecordingManifestTests` (cả bản NoizeAudioTests và NoizeToolsTests), `RecordingBenchmarkTests` (8 lớp trộn bản thu và thuật toán dưới 0,8 s) và toàn bộ test NoizeDSP (không đổi engine nào nên golden không đổi). Test `Recording*` riêng chạy nhiều lần trong lúc chỉnh. Không chạy Debug, không xuất WAV, không bật máy ảo; `.build/` và `build/` của worktree đã xóa sau khi commit.
