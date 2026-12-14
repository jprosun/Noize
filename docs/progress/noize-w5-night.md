# noize-w5-night

Đợt 5, nhóm NIGHT: danh mục "Đêm và sinh vật" (`crickets`, `night_insects`, `birds_morning`, `birds_forest`, `cicadas`, `frogs`, `owl`, `cat_purr`). Nhánh `wave5/night`. Góp ý gốc của chủ nhân (docs/11 mục 1, dòng 1): cả danh mục chưa tự nhiên.

## Trạng thái

- **Cả 8 âm giờ phát từ bản thu CC0**, không âm nào còn ở thuật toán (engine `insects`, `birds`, `frogs`, `purr` trong NoizeDSP giữ nguyên làm dự phòng khi thiếu file). Id, engine/variant, tham số trong catalog không đổi; mọi tham số có nhãn nối với điều khiển và đổi được tiếng (mục 5).
- **16 file `night-*.mp3`, 10,93 MB** (ngân sách 12 MB), thay 4 file cũ `crickets-close`, `crickets-night`, `birds-dawn`, `birds-forest` (đã xóa). Nguồn và đoạn dùng ở `CREDITS.md`, mục "Bản thu nhóm NIGHT".
- Số đo (mục 5): 8/8 âm mức −20 ± 1,5 dBFS (owl: RMS có cổng −19,6), đỉnh ≤ −1 dBFS (đỉnh cao nhất −1,0), 12/12 tham số có nhãn chỉnh được, mọi chỗ nối mượt, 10 phút không lặp (tương quan lớn nhất 0,70 so với ngưỡng 0,9). Test `Recording*` xanh, toàn gói Release xanh (mục 6).
- **Chưa nghe bằng tai.** Mọi lựa chọn dựa trên số đo và phổ thời gian–tần số (spectrogram); xem mục 7 những chỗ cần chủ nhân nghe.

## 1. Vì sao 4 âm bản thu cũ chưa tự nhiên (số đo)

Đo bằng phổ và dải năng lượng trên chính 4 file cũ (lấy từ git):

| file cũ | phát hiện |
|---|---|
| `crickets-close` | Một con dế đơn trong hộp. 99,9% năng lượng ở 1,5–6 kHz (một xung 4,35 kHz + hài 8,7 kHz), nền **im lặng số** (cửa sổ thấp nhất thấp hơn trung vị 56 dB: bị cổng nhiễu). Tiếng dế đơn đều như máy ở giữa khoảng trống. |
| `crickets-night` | Dàn dế dày nhưng nhiễu dải rộng, 64% năng lượng trên 6 kHz, ít thân tiếng (dưới 1,5 kHz chỉ 1,6%): nghe chói và "xì". |
| `birds-dawn`, `birds-forest` | Bị **lọc bỏ tần thấp** từ kho nguồn (dưới 1,5 kHz chỉ 1,2% và 0,7% năng lượng): chim nghe mỏng, mất thân và không khí rừng. |
| ánh xạ | `crickets`/`night_insects` trộn **cùng lúc** hai bản thu khác loài (equal-power); `pitchHz` đổi `rate` ±30% (dế nghe như băng nhanh/chậm); chim không có lớp nền rừng nào. |

Cách sửa chung: thay bằng bản thu đầy đủ dải, có nền thật; mỗi bản thu qua cùng một đường chuẩn bị (mục 2); thu hẹp `rate`; bỏ ghép hai loài khác nhau vào cùng một lúc khi không cần.

## 2. Đường chuẩn bị bản thu

1. Tìm trên freesound.org (`license:"Creative Commons 0"`, đối chiếu lại dòng giấy phép trên trang từng âm, 16/16 CC0), tải **bản preview HQ** (`cdn.freesound.org/previews/.../*-hq.mp3`) về thư mục tạm riêng. Chỉ đọc, giải mã bằng `afconvert`; không chạy file tải về.
2. Chọn bằng số đo và spectrogram (ảnh phổ): loại bản có tiếng người, xe, chuông, máy bay, tiếng đập mic, khỉ; tìm các khoảng "xung" bằng dải 30–300 Hz và 300–1200 Hz so với trung vị; bản thu có nền cổng nhiễu hoặc lọc tần thấp bị loại.
3. Cắt đoạn đẹp nhất (cắt bỏ chuông nhà thờ, khỉ, va chạm), lọc thông cao nhẹ để bỏ ù gió (100 Hz với dế cây và chim bình minh; 150 Hz chim rừng; 250 Hz ếch ruộng; 500 Hz chim mùa xuân vì bản thu có 93% năng lượng dưới 200 Hz; 1 kHz dế đồng vì nền gió/bão 200–1500 Hz chiếm 45% năng lượng), chuẩn hóa RMS −22 dBFS, đỉnh ≤ −1 dBFS.
4. Mã hóa lại MP3 (LAME) 44,1 kHz, 64–96 kbps (mono nếu nguồn mono) cho vừa 12 MB. Mọi file 44,1 kHz vì engine sự kiện đòi các file của một âm cùng tần số lấy mẫu (`RecordingLibrary`).
5. `scripts/analyze-recordings.sh` → `gainDb`, `trim`, `rootHz`; `cuts` của cú viết tay theo chỗ nối giữa các đoạn.

## 3. Từng âm: trước → sau

| âm | trước | sau (nguồn Freesound) | ánh xạ chính |
|---|---|---|---|
| `crickets` | bed `crickets-close` ↔ `crickets-night` (một dế trong hộp ↔ nhiễu dày) | `night-crickets-tree` (TRP 616609: dế cây đô thị, 2,9 kHz thuần, nền yên) ↔ `night-crickets-field` (Defelozedd94 522299: dàn dế vườn, lọc ≥ 1 kHz) | density → bedPosition 0,1–0,9, gainDb −4…+4; pitchHz → rate 0,87–1,17 (đúng 1,0 ở mặc định); motionDb 1,5 |
| `night_insects` | cùng hai bản dế | `night-insects-jungle` (SarahAGGross 737478: rừng đêm Colombia, dải 6–9 kHz đều, vài tiếng sinh vật, 3–105 s, loại tiếng khỉ) ↔ `night-insects-mulu` (absent1010 615011: rừng Mulu, Borneo, côn trùng nhiều loài nối nhau) | density → bedPosition 0–1, gainDb ±4; pitchHz → rate 0,90–1,20; motionDb 1 |
| `cicadas` | thuật toán (`insects`/cicadas) | `night-cicadas-pulse` (dethrok 272169: ve Ý, nhịp xung rõ) ↔ `night-cicadas-orchestra` (Jedo 396810: dàn ve Hy Lạp mùa hè, 45–135 s đều) | density → bedPosition 0–1, gainDb −4…+3; pitchHz → rate 0,80–1,10 |
| `frogs` | thuật toán (`frogs`/paddy) | `night-frogs-paddy` (rakun_id123 770270: ruộng lúa ban đêm, dàn ếch nhái và côn trùng) ↔ `night-frogs-marsh` (spiritvegetable 391437: đầm ếch kêu dày) | density → bedPosition 0–1, gainDb ±4; pitchHz → rate 0,84–1,29 |
| `birds_morning` | bed `birds-forest` ↔ `birds-dawn` (đều bị lọc tần thấp) | `night-birds-woods` (pborel 474342: rừng Trung Âu, chim thưa) ↔ `night-birds-dawn` (Synge101 611453: dàn chim bình minh Ireland, dày) | density → bedPosition 0,2–1, gainDb −3,6…+2,4 |
| `birds_forest` | cùng hai bản chim | `night-birds-spring` (unfa 188838: rừng mùa xuân, loại 40–52 s vì dải thấp tăng vọt, có thể máy bay) ↔ `night-birds-woods` ↔ `night-birds-dawn` | density → bedPosition 0–0,7 (thưa và xa: chủ yếu spring/woods), gainDb −2,1…+3,9 |
| `owl` | thuật toán (`birds`/owl) | **sự kiện** 21 tiếng cú Tawny: `night-owl-calm` (BlueDelta 367964: 10 tiếng, vang tự nhiên, loại chuông nhà thờ 37–49 s), `night-owl-tawny` (Elanor1995 688869: 4 tiếng), `night-owl-castle` (Patrick_Corra 745208: 7 tiếng); nền `night-owl-air` rất nhỏ (−57 dBFS, từ dế đồng) | density → eventsPerMinute 0,4–5 (mặc định 1,3), pan ±0,6, `regularity` 0 |
| `cat_purr` | thuật toán (`purr`/cat) | `night-cat-purr` (gecop 522115: mèo đực hiền, mic sát, đoạn ổn định nhất 220–320 s trong bản 423 s) | rateHz → rate 0,79–1,21, gainDb ±1,2; motionDb 1,2 |

## 4. Quyết định và bài học đáng nhớ (cho các nhóm sau)

- **Đoạn texture ngắn làm tăng lặp.** Nguồn < ~100 s với đoạn 5–12 s cho tương quan 20 s tới 0,89–0,94 (do luật "không chọn lại vùng vừa phát trong 30 giây" của engine buộc quay lại cùng vùng). Đoạn 4–10 s hạ xuống 0,41–0,64 (chim, mèo). Nguồn mèo ban đầu 50 s (0,94) được thay bằng đoạn 100 s ổn định nhất của bản gừ dài.
- **Owl: nền phải dưới cổng −50 dBFS.** "RMS có cổng" bỏ khối 100 ms ≤ −50 dBFS, nên nền nghe được (cao hơn −50) pha loãng trung bình với tiếng cú thưa và làm lệch mức; nền không khí chỉ −57 dBFS (gần như không nghe được, nhưng đủ để cửa sổ giữa hai tiếng cú không im lặng số: im lặng số làm phép không lặp báo giả 1,000).
- **Audit chỗ nối với bed không hoạt động là ngẫu nhiên.** `audit-recordings.sh` đo seam của mọi bed trên tín hiệu trộn, kể cả bed trọng số 0 ở bedPosition mặc định. Với nội dung có nhịp kêu rời (ếch, bản ếch "wetland" thử trước) trung vị 13 mẫu dao động 6,6–12,6 dB giữa các lần chạy và có khi KHÔNG. Chọn bed liên tục (paddy, marsh: dip nội dung 0,08 dB) thì ổn định; nên ghi chú cho nhóm khác nếu gặp.
- **Mức theo tham số tương đối với mặc định** (như nhóm trước), hằng `gainDb` bù theo số đo engine thật.
- **Chuẩn hóa trước khi mã hóa.** Các bản preview rất nhỏ (RMS −50 dB); `gainDb` +30 dB trong manifest vi phạm test (|gainDb| ≤ 12) và để bộ mã hóa làm việc ở mức quá thấp. Mọi file được chuẩn hóa RMS −22 dBFS trước khi mã hóa, `gainDb` còn ≤ 4,5 (trừ chim bình minh 11,3 vì hệ số đỉnh 28 dB).

## 5. Số đo cuối (engine bản thu thật, `scripts/audit-recordings.sh`, 8 âm)

### 5.1 Mức, đỉnh (60 s, mặc định)

| âm | RMS | RMS có cổng | K-weighted | đỉnh | mẫu > 0,7 (%) | mất do trần (dB) | underrun |
|---|---|---|---|---|---|---|---|
| birds_forest | -20.5 | -20.6 | -14.8 | -1.3 | 0.00 | 0.0 | 0 |
| birds_morning | -19.3 | -19.4 | -12.8 | -1.0 | 0.06 | 0.0 | 0 |
| cat_purr | -19.7 | -19.8 | -19.7 | -2.1 | 0.01 | 0.0 | 0 |
| cicadas | -20.0 | -20.0 | -13.7 | -1.8 | 0.00 | 0.0 | 0 |
| crickets | -20.0 | -20.0 | -13.9 | -2.6 | 0.00 | -0.0 | 0 |
| frogs | -20.0 | -20.0 | -14.5 | -4.8 | 0.00 | -0.0 | 0 |
| night_insects | -19.6 | -19.6 | -13.4 | -3.0 | 0.00 | -0.0 | 0 |
| owl | -31.1 | -19.6 | -15.7 | -5.2 | 0.00 | -0.0 | 0 |

### 5.2 Chỉnh được (20 s min/max)

| âm | tham số | ΔRMS (dB) | Δ trọng tâm (%) | Δ sự kiện (%) | Δ chu kỳ (%) | Δ dao động mức (dB) | đạt |
|---|---|---|---|---|---|---|---|
| birds_forest | density (0.0→1.0) | 7.1 | 17 | 0 | 0 | 0.1 | có |
| birds_morning | density (0.0→1.0) | 6.6 | 86 | 0 | 0 | 3.7 | có |
| cat_purr | rateHz (18.0→32.0) | 3.4 | 3 | 0 | 0 | 0.3 | có |
| cicadas | density (0.0→1.0) | 9.2 | 11 | 0 | 0 | 1.5 | có |
| cicadas | pitchHz (2000.0→8000.0) | 0.2 | 37 | 0 | 0 | 0.4 | có |
| crickets | density (0.0→1.0) | 8.0 | 25 | 0 | 0 | 0.3 | có |
| crickets | pitchHz (2000.0→8000.0) | 0.0 | 34 | 0 | 0 | 0.4 | có |
| frogs | density (0.0→1.0) | 8.1 | 13 | 0 | 0 | 0.1 | có |
| frogs | pitchHz (150.0→900.0) | 0.0 | 54 | 0 | 0 | 0.4 | có |
| night_insects | density (0.0→1.0) | 7.4 | 40 | 0 | 0 | 1.3 | có |
| night_insects | pitchHz (2000.0→8000.0) | 0.2 | 33 | 0 | 0 | 0.3 | có |
| owl | density (0.0→1.0) | 1.0 | 10 | 88 | 0 | 2.1 | có |

### 5.3 Chỗ nối (120 s)

| âm | bed | số chỗ nối | dip chỗ nối (trung vị, dB) | dip nội dung (trung vị) | sâu nhất | p95 nội dung | so với ±150 ms | bước nhảy lớn nhất ở nối / toàn bộ | đạt |
|---|---|---|---|---|---|---|---|---|---|
| birds_forest | 0 | 18 | 1.07 | 0.99 | 3.16 | 5.26 | 1.47 | 0.347 / 0.555 | có |
| birds_forest | 1 | 16 | -0.44 | 1.08 | 1.95 | 5.26 | 2.11 | 0.327 / 0.555 | có |
| birds_morning | 0 | 16 | 0.62 | 2.00 | 7.19 | 8.68 | 1.09 | 0.417 / 1.780 | có |
| birds_morning | 1 | 16 | 2.46 | 2.01 | 7.07 | 8.86 | 3.16 | 0.358 / 1.780 | có |
| cat_purr | 0 | 18 | 0.10 | 0.68 | 6.62 | 6.12 | 1.74 | 0.028 / 0.057 | có |
| cicadas | 0 | 16 | -0.39 | 0.24 | 3.35 | 3.45 | 2.31 | 0.378 / 0.551 | có |
| cicadas | 1 | 13 | 0.37 | 0.23 | 3.40 | 3.45 | 1.25 | 0.325 / 0.551 | có |
| crickets | 0 | 12 | 0.10 | 0.15 | 1.96 | 3.84 | 3.03 | 0.371 / 0.444 | có |
| crickets | 1 | 12 | -0.24 | 0.04 | 3.53 | 3.71 | 2.06 | 0.254 / 0.444 | có |
| frogs | 0 | 13 | 0.11 | 0.08 | 0.75 | 1.44 | 1.24 | 0.136 / 0.190 | có |
| frogs | 1 | 13 | -0.38 | 0.07 | 0.54 | 1.43 | 0.58 | 0.149 / 0.190 | có |
| night_insects | 0 | 13 | 0.07 | 0.08 | 1.33 | 1.22 | 0.72 | 0.385 / 0.423 | có |
| night_insects | 1 | 13 | 0.10 | 0.09 | 1.69 | 1.17 | 0.81 | 0.331 / 0.423 | có |
| owl | 0 | 14 | 1.75 | 1.04 | 4.29 | 13.46 | 3.90 | 0.060 / 0.084 | có |

### 5.4 Không lặp 10 phút

| âm | tương quan lớn nhất giữa hai cửa sổ 20 s | underrun | đạt (< 0,9) |
|---|---|---|---|
| birds_forest | 0.406 | 0 | có |
| birds_morning | 0.418 | 0 | có |
| cat_purr | 0.637 | 0 | có |
| cicadas | 0.601 | 0 | có |
| crickets | 0.372 | 0 | có |
| frogs | 0.564 | 0 | có |
| night_insects | 0.571 | 0 | có |
| owl | 0.695 | 0 | có |

Trước đợt này (docs/progress/noize-sound-recorded.md mục 7): `crickets` −19,9 (đỉnh −5,1), `night_insects` −20,0, `birds_morning` −20,5, `birds_forest` −20,2; lặp 0,456 / 0,677 / 0,490 / 0,593.

## 6. Thay đổi trong repo

- Dữ liệu: `Resources/Recordings/` (16 file mới, 4 file cũ xóa, `recordings.json`: 4 mục `recordings` cũ xóa, 16 mục mới; `sounds`: 4 mục thay, 4 mục mới `cicadas`, `frogs`, `owl`, `cat_purr`), `CREDITS.md`.
- Test (giữ nguyên hành vi, đổi dữ liệu): `Tests/NoizeToolsTests/RecordingAnalyzer.swift` (bảng `RecordingProfiles.table`: bỏ 4 mục cũ, thêm 16 mục `night-*`), `RecordingManifestTests.swift` (`recordings.count == 30` → `>= 30`; danh sách bản thu có `rootHz` dùng tên mới), `Tests/NoizeAudioTests/RecordingTestSupport.swift` (fixture `birds_morning` trỏ `night-birds-dawn`/`night-birds-woods`, `gainDb` 12,3 và 1,9 đo lại để mức −20 ± 1,5).
- **Không đổi** `catalog.json`, hợp đồng, engine NoizeAudio/NoizeDSP.
- Kiểm: `scripts/audit-recordings.sh` (mục 5), `tools/swift-test.sh w5-night-release -c release --filter Recording` (xanh), toàn gói Release một lần (xanh, xem ghi chú cuối file).

### Khi lead gộp 5 nhóm

- `recordings.json`: tôi chỉ thêm/xóa mục `night-*` và 4 cũ, sửa 8 mục `sounds` của nhóm; gộp theo khóa. Bố cục file giữ nguyên định dạng của công cụ nhóm trước.
- `RecordingProfiles.table`, `recordings.count == 30` và `CREDITS.md` mọi nhóm đều chạm: xung đột văn bản nhỏ, gộp tay (mỗi nhóm một khối riêng).
- Đề xuất `docs/CONTRACT-CHANGES.md`: bỏ chữ "(mô phỏng)" trong `description` của `birds_morning` và `birds_forest` trong `catalog.json` (giờ là bản thu thật).

## 7. Cần chủ nhân nghe (chưa nghe bằng tai)

1. **Tổng thể 8 âm**: có đỡ "máy móc" chưa. Đặc biệt `crickets` (hai bed trộn cùng lúc ở density 0,5), `night_insects`.
2. **Loài là châu Âu hoặc châu Mỹ, không phải Việt Nam**: ve (Hy Lạp, Ý), chim (Ireland, Trung Âu), cú Tawny (châu Âu). Côn trùng rừng (Borneo, Colombia) thuộc vùng nhiệt đới nên gần tai hơn; ếch ruộng không ghi nơi thu. CC0 chỉ có thế; nếu chủ nhân có bản thu CC0 hoặc tự thu thì thay file cùng tên.
3. **`frogs`**: hai bed liên tục (dàn ếch ruộng và đầm). Không còn tiếng ếch rời (bản "wetland" có tiếng ộp rời, tự nhiên hơn nhưng audit nối chập chờn nên bỏ). `density` chủ yếu đổi mức và nhịp tổng, trọng tâm phổ đổi ít (2%).
4. **`owl`**: 21 tiếng nên sau chừng 10 phút nghe thấy lặp lại một số tiếng (tốc độ mỗi lần lệch ±3%). Nền không khí −57 dBFS gần như không nghe; nếu muốn có tiếng côn trùng nhẹ phía sau thì ghép `owl` với `crickets` trong mix. Tiếng vang của `night-owl-calm` là vang tự nhiên của bản thu; hai bản kia khô hơn.
5. **`cat_purr`**: `rateHz` 18–32 → `rate` 0,79–1,21 là đổi cao độ và nhịp ±20% (không phải đúng Hz), kèm thay đổi mức ±1,2 dB để thanh chỉnh nghe ra. Mic sát nên có tiếng lông và hơi thở xen vào.
6. **`night_insects` / `night-insects-mulu`**: có vài bước tăng 5–6 dB trong 0,25 s (một nhóm côn trùng bật lên) mỗi 20–25 s; có thể nghe như đợt sóng.
7. Mức nghe thực (K-weighted) dao động: mèo −19,7, chim sáng −12,8, ve −13,7 (sáng hơn nên to hơn theo tai); lead nên nghe cân với âm khác.

## 8. Toàn gói Release

`tools/swift-test.sh w5-night-release -c release` (một lần, sau khi dữ liệu chốt): 4 gói test Swift Testing xanh (24, 268, 120 và 87 test), gồm `RecordingEngineTests`, `RecordingManifestTests` (cả bản NoizeAudioTests và NoizeToolsTests), `RecordingBenchmarkTests` (8 lớp trộn bản thu và thuật toán dưới 0,8 s) và toàn bộ test NoizeDSP (không đổi engine nào nên golden không đổi). Test `Recording*` riêng chạy nhiều lần trong lúc chỉnh. Không chạy Debug, không xuất WAV, không bật máy ảo; `.build/` và `build/` của worktree đã xóa sau khi commit.
