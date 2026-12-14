# noize-w6-cave

Đợt 6, nhóm CAVE: `cave_drips` "Giọt nước trong hang" (docs/12 mục 1 dòng 5, mục 3 "CAVE"). Nhánh `wave6/cave` (từ main `a9e8736`). Góp ý gốc: âm chưa tự nhiên; chủ nhân muốn âm này tốt nhất có thể.

## Trạng thái

- **Dựng lại từ đầu bằng bản thu hang thật CC0:** một kho **381 giọt rời** cắt từ 9 bản thu ở 9 hang/đường hầm khác nhau, cộng **3 nền không khí hang** rất nhỏ (hang sa thạch, dòng nước xa, gian hang lớn) đổi theo `space`. Bỏ hai file cũ `cave-echo.mp3`, `cave-natural.mp3` (không âm nào khác dùng) cùng các hàng của chúng trong `CREDITS.md`.
- **4 file mới, 7,84 MB** (ngân sách 10 MB): `cave-drips.mp3` 4,68 MB, `cave-air-sandstone.mp3` 1,57 MB, `cave-air-stream.mp3` 1,07 MB, `cave-air-chamber.mp3` 0,53 MB. Bỏ 4,44 MB file cũ, kho tăng thực 3,40 MB.
- **Số đo mục 6 (engine thật, Release, `scripts/audit-recordings.sh`):** RMS có cổng **−20,9 dBFS** (trước −27,5), đỉnh −1,0, mất do trần 0,1 dB, `rate` và `space` đổi tiếng rõ, mọi chỗ nối mượt, 10 phút không lặp (tương quan 20 s lớn nhất 0,31, trước 0,67), không underrun.
- Không sửa engine NoizeAudio, không sửa `DripsEngine` (dự phòng thuật toán giữ nguyên, `after_rain` và mọi âm khác không đổi một bit). Không sửa catalog: `rate` mặc định 1,2 giọt/giây, `space` 0,85 như cũ.
- **Chưa nghe bằng tai.** Mọi lựa chọn dựa trên số đo, phổ và spectrogram; mục 7 ghi những chỗ cần chủ nhân nghe.

## 1. Vì sao bản cũ chưa tự nhiên

| điểm | bản cũ (main) |
|---|---|
| nguồn giọt | 2 bản: `cave-echo` = Sclolex 177958 "Water Dripping in Cave", người thu ghi là đã qua hiệu ứng nặng; `cave-natural` = Selector 402929, cắt cả đoạn kèm tiếng xì của mic giữa các giọt |
| kho | 255 lát (57 + 198). Engine chọn bản trước rồi mới chọn lát, nên nửa số giọt lấy từ 57 lát của `cave-echo`: mỗi giọt đó quay lại trung bình sau ~95 s ở mặc định |
| nền | không có: giữa các giọt chỉ có đuôi xì của lát cắt, hết lát là im hẳn |
| vang | `wet` (FDN 1,6 s nhân tạo) chồng lên vang hiệu ứng sẵn có; `lowpassHz` 10 → 4,5 kHz để giấu tiếng xì, làm giọt bị đục |
| mức | RMS −29,8, có cổng −27,5 (thấp hơn chuẩn ~8 dB, đợt 5 chủ nhân đã chấp nhận) |

## 2. Nguồn đã so sánh

Tìm trên freesound.org (`license:"Creative Commons 0"`, đọc lại dòng giấy phép trên trang từng âm), tải bản nghe thử HQ (`cdn.freesound.org/previews/.../*-hq.mp3`) của **khoảng 60 ứng viên**, giải mã bằng `afconvert`. Với mỗi bản: dò giọt (đường bao sau lọc thông cao, ngưỡng 12 dB trên nền cục bộ), đo SNR từng giọt, thời lượng năng lượng tương đương `Te` (giọt "tick" trên đá ~0,5–4 ms, "plink" vào vũng 6–20 ms), tần số đỉnh phổ, nền giữa các giọt (ù điện, tạp âm), và xem spectrogram.

**Chọn làm giọt** (số giọt SNR ≥ 33 dB trong bản gốc → số đưa vào kho; ngưỡng SNR riêng từng bản 24–38 dB, nên có bản dùng nhiều hơn cột đầu):

| bản gốc | vì sao chọn | sạch → dùng |
|---|---|---|
| TSP-Talk 843936, hang sa thạch Teufelsfelsen (Đức), mic omni Jecklin, 8 phút | tốt nhất: giọt vào vũng có thân, vang hang thật, nền rất yên. Bỏ 75–160 s (máy bay bay qua) và 250–300, 450–472 s (tiếng động trầm) | 149 → 200 (gồm cả giọt SNR 28–33) |
| Selector 402929, hang Ledyanaya (Nga) | nhiều giọt "tick" nhỏ, cao độ đa dạng | 97 → 50 |
| ecfike 476316, đường hầm mỏ đá | giọt có vang hầm đá dài, khác màu | 23 → 30 |
| raph_web3 682524, hang | nhiều giọt rõ; lọc 200 Hz bỏ ù 108 Hz | 51 → 25 |
| Sacha.Julien 725341, hang băng tan (Vercors), ORTF Schoeps | stereo thật, giọt xa | 27 → 20 |
| Sacha.Julien 725340, hang Font d'Urle, MS | giọt trong gian rộng | 31 → 20 |
| rucisko 343742, hang dung nham | thêm một màu hang khác | 21 → 15 |
| mentos987 818888, cửa hang nhỏ (người thu đã giảm ồn) | "plink" có thân và cao độ rõ nhất (`Te` ~13 ms) | 14 → 15 |
| nomadas 609161, gian lớn Ojo Guareña (Tây Ban Nha) | vài giọt ngân dài trong gian rất lớn | 1 → 6 |

**Chọn làm nền:** TSP-Talk 843936 (đã cắt bỏ mọi giọt SNR ≥ 33 dB, còn 130 s không khí hang sa thạch), aurelien.leveque 417631 (hang Sierra Mazateca, Mexico, Schoeps MS: dòng nước chảy xa, rất đều), nomadas 609161 (gian hang lớn, nhiều giọt xa hòa vào nhau).

**Loại:** đã qua xử lý hay tổng hợp: 162116 (cốc cà phê + vang DAW), 177031 (vòi nước + vang), 177958 (bản `cave-echo` cũ), 395258/395259, 443061, 565233 (trộn Audacity), 659964 (synth VCV), 663021, 870748, 735353, 844133 (pedal guitar), 532739. Có tạp âm: 876690 (ù điện, thanh kim loại), 593650 (ù), 553080 (dơi), 392668 và 398830 (khách tham quan), 804853 (nhạc), 165749 (điều hòa), 750545 (điện thoại, tiếng người).

## 3. Cách dựng

**Kho giọt `cave-drips.mp3`** (oneshot, 381 lát, 292 s):
1. Lọc thông cao 150 Hz (200 Hz với 682524, 725340), giảm ồn phổ STFT nhẹ (hồ sơ nhiễu = phân vị 20% từng bin, sàn gain −16 dB): nền giữa và dưới giọt thấp đi 5–8 dB, đỉnh giọt không đổi.
2. Mỗi giọt cắt từ ngay trước điểm khởi đến hết đuôi vang tự nhiên (trung vị 0,54 s, tới 1,6 s), fade vào 4 ms, fade ra 60–300 ms theo đuôi; nén đỉnh 3–5 dB bằng limiter nhìn trước (release 40 ms) cho giọt đủ to mà không bị trần mềm của engine bóp.
3. Mức: giữ 30% độ chênh to/nhỏ tự nhiên trong mỗi bản; bản thu xa hạ thêm 1–3 dB. Cao độ đỉnh phổ trải từ 355 Hz đến 7,2 kHz (trung vị 4 kHz).
4. Ghép các lát cách nhau 30 ms im lặng, đỉnh cả file −1 dBFS, MP3 128 kbps. `cuts` đặt 10 ms trước mỗi lát, đã cộng độ trễ 576 mẫu của bộ giải mã MP3 của Apple, nên không lát nào bị cắt đầu (không click).

**Nền** (texture, 96 kbps, crossfade 1 s equal-power): `cave-air-sandstone` 64 đoạn không khí nối lại (segment 4–10 s), `cave-air-stream` 0,5–89,5 s (segment 6–14 s), `cave-air-chamber` 2–46 s (segment 4–9 s).

**Ánh xạ trong `recordings.json`:**

| điều khiển | giá trị |
|---|---|
| sự kiện | `cave-drips`, nhịp Poisson (`regularity` 0): ở 1,2 giọt/giây, 30% khoảng cách < 0,3 s (hai ba giọt liền), 9% > 2 s (khoảng lặng thật); pan ±0,85; tốc độ ±8% (`speedSpread` 0,08, khoảng ±1,3 nửa cung), ±3 dB mỗi giọt |
| `rate` | `eventsPerMinute` = 60·rate (12–600), đúng "giọt/giây" |
| `space` 0 → 0,6 → 1 | nền sa thạch (hang nhỏ, khô) → dòng nước xa → gian lớn (`bedPosition`); HallReverb `space` 0 → 0,55; `eventGainDb` +0 → +3,5 dB bù phần dry mà HallReverb lấy đi |
| mức | layer `gainDb` −11,5 (nền ở khoảng −31,5 dBFS); `eventGainDb` 20,5 + 3,5·space (mặc định 23,5, tối đa 24 = giới hạn của engine); net giọt ở mặc định +11,975 dB (test cho phép ≤ 12) |

Ở mặc định (`space` 0,85) nền là 37% dòng nước xa + 63% gian lớn, HallReverb 0,47.

## 4. Trước → sau

Cùng công cụ, cùng seed: `NOIZE_AUDIT_ONLY=cave_drips scripts/audit-recordings.sh`, Release. Cột "trước" đo lại trên `a9e8736` hôm nay.

| số đo | trước | sau |
|---|---|---|
| RMS / RMS có cổng (dBFS) | −29,8 / −27,5 | **−20,9 / −20,9** |
| K-weighted | −22,3 | −15,7 |
| đỉnh (dBFS) | −1,0 | −1,0 |
| mẫu > 0,7 / mất do trần | 0,01% / 0,0 dB | 0,15% / 0,1 dB |
| underrun | 0 | 0 |
| `rate` 0,2 → 10: ΔRMS / Δ trọng tâm / Δ sự kiện | 43,9 dB / 40% / 95% | 14,1 dB / 94% / 97% (đạt) |
| `space` 0 → 1: ΔRMS / Δ trọng tâm | 5,0 dB / 30% | 3,8 dB / 30% (đạt) |
| chỗ nối nền | không có nền | stream 12 chỗ nối: dip 0,96 dB (nội dung 2,99); chamber 16 chỗ nối: dip 3,21 (nội dung 2,90); bước nhảy ở nối ≤ toàn bộ (đạt) |
| 10 phút, tương quan 20 s lớn nhất | 0,669 | **0,309** (ngưỡng < 0,9) |
| kho giọt | 255 lát từ 2 bản | 381 giọt từ 9 hang; một giọt quay lại trung bình sau ~5,3 phút, mỗi lần khác cao độ, pan, mức |
| dung lượng | 4,44 MB | 7,84 MB |

Kiểm thêm: nền một mình ở mặc định (tắt giọt) RMS −31,6, thấp hơn tổng 10,7 dB; `rate` = 10 giọt/giây: RMS −13,4, mẫu > 0,7 1,52%, mất do trần 0,3 dB (ít hơn `rain_tent` ở mặc định: 1,4 dB).

**Về mức −20:** giọt hang có hệ số đỉnh rất cao (năng lượng dồn vào 1–4 ms), nên vòng đầu tôi dừng ở khoảng −26 vì sợ trần bóp đỉnh. Đo theo từng nấc layer gain (−17 / −15,5 / −14 / −12,5 / −11,5 → có cổng −26,3 / −24,8 / −23,3 / −21,9 / −20,9) thì phần mẫu chạm trần chỉ tăng từ 0,01% lên 0,15% và mất do trần 0,1 dB: limiter nhìn trước trong kho giọt đã gánh phần lớn. Tỷ lệ giọt / nền giữ nguyên ở mọi nấc nên không lộ nhiễu thêm: nền vẫn thấp hơn mọi âm bản thu khác khoảng 11 dB. K-weighted −15,7 gần trung vị các âm bản thu khác (khoảng −15,8). Engine kẹp `eventGainDb` ở 24 dB, nên phần tăng phải chia cho layer `gainDb` (xem mục 8).

**Chỗ nối:** phép đo chỗ nối của audit đo trên cả bản trộn, nên giọt rơi ngẫu nhiên gần chỗ nối làm số dao động. Đo nền riêng (tắt giọt) thì chỗ nối sạch: dip trung vị −0,65 dB so với nội dung 0,39 (stream) và 0,31 so với 0,37 (chamber). Trên bản trộn, `cave-air-stream` với segment 5–12 s cho dip trung vị 5,11 (không đạt); 6–14, 7–15, 8–16 s cho 1,05 / 5,08 / 2,47. Tôi chọn 6–14 s (đoạn dài hơn cũng hợp với tiếng nước chảy đều).

## 5. Test

- `tools/swift-test.sh w6-cave-release -c release --filter "RecordingManifestTests|RecordingEngineTests|RecordingAnalyzer|SoundFingerprint|Credits"`: xanh (9 + 29 test).
- Sau khi đổi mức: `--filter "RecordingManifestTests|RecordingAcceptanceTests"` xanh (8 + 13 test).
- Toàn gói Release: xem mục 9.

## 6. File đã đổi

- `Packages/NoizeKit/Sources/NoizeAudio/Resources/Recordings/`: thêm 4 file `cave-*.mp3`, xóa `cave-echo.mp3`, `cave-natural.mp3`; `recordings.json`: 4 mục `cave-*` (đặt đúng chỗ của hai mục cũ) và `sounds.cave_drips`; `CREDITS.md`: bỏ 4 hàng cũ, thêm khối "Đợt 6 · nhóm CAVE".
- `Packages/NoizeKit/Tests/NoizeToolsTests/RecordingAnalyzer.swift`: khối CAVE (4 hồ sơ thay 2 hồ sơ cũ). `cuts` của kho giọt do script dựng kho ghi ra, nên hồ sơ `cave-drips` không bật dò giọt.

## 7. Chủ nhân nghe gì

Nghe bằng tai nghe, âm lượng ngủ bình thường, ở mặc định trước rồi kéo hai thanh:
1. **Mặc định:** giọt rơi rải rác khắp trái phải, có lúc hai ba giọt liền nhau, có lúc lặng vài giây; giọt khác cao độ (tick nhỏ trên đá, plink vào vũng), khác độ xa. Dưới là tiếng hang rất nhỏ: dòng nước xa và không khí gian lớn. Câu hỏi: nghe có như đang ngồi trong hang không, có giọt nào "giả", chói hay quá gần không.
2. **10 phút liền:** có nhận ra giọt nào lặp lại không (số đo nói không, nhưng tai là phép thử thật).
3. **`space` 0 → 1:** từ hang nhỏ khô (nền sa thạch, không vang thêm) sang gian lớn vang dài. Ở `space` 0 nền gần như chỉ là không khí: kiểm có nghe thành tiếng xì không. Ở `space` 1 kiểm vang có quá nhân tạo không.
4. **`rate` 0,2 → 10:** từ vài giọt mỗi phút đến mưa giọt dày. Ở 10 giọt/giây trần mềm bắt đầu làm việc (1,5% mẫu): kiểm giọt to có bị vỡ tiếng không.
5. **Click:** đầu và cuối mỗi giọt phải sạch; nếu nghe "tách" khô lạ, ghi giờ phút để tìm lát cắt.
6. **Mức:** so với `rain_light` hay `stream` ở cùng âm lượng, giờ âm này nên to ngang (trước nhỏ hơn rõ).

## 8. Ghi chú cho lead

- Engine kẹp `eventGainDb` và `gainDb` trong [−60, 24] (`RecordingControlValues`). Manifest test không báo khi tổng hằng số + map vượt 24 ở một giá trị tham số, nên một hằng số lớn hơn sẽ âm thầm không có tác dụng (tôi gặp ở vòng đầu). `cave_drips` hiện chạm đúng 24 ở `space` 1. Có thể thêm kiểm này vào `RecordingManifestTests` (không thuộc phạm vi CAVE).
- Phép đo chỗ nối của audit đo trên bản trộn cả giọt: với âm sự kiện thưa trên nền nhỏ, kết quả phụ thuộc giọt rơi đâu (cùng một nền cho dip trung vị 1,0–5,1 dB khi chỉ đổi độ dài segment). Đo nền riêng (tắt sự kiện) sẽ ổn định hơn. Đề xuất cho QA, không cần sửa engine.
- Không cần tính năng engine mới, nên không ghi vào `docs/CONTRACT-CHANGES.md`.

## 9. Toàn gói Release

`tools/swift-test.sh w6-cave-release -c release` (cả gói, một lần, sau khi chốt mức): **xanh, 532 test** (43 + 279 + 120 + 90), không lỗi; các test công cụ cần biến môi trường bị bỏ qua như thường. Gồm cả benchmark bản thu (`testEightHeavyLayersRecordedAndAlgorithmicBenchmark`, `testPerSoundGeneratorCostBenchmark`, `testEightRecordedLayersMemoryBenchmark`).
