# noize-w6-bells (đợt 6, nhóm BELLS)

Nhánh `wave6/bells`. Góp ý N2 của chủ nhân (docs/12): "Các chuông lặp thường xuyên hơn chút; hết độ vang thì lặp tiếp". Âm: `singing_bowl` (bản thu, lịch gõ theo `eventsPerMinute`), `temple_bell`, `gong` (thuật toán `BellEngine`), và bản dự phòng thuật toán của `singing_bowl` (dùng chung `interval` với bản thu).

## Tóm tắt

| Âm | Khoảng gõ mặc định | Thời gian ngân đo được (đỉnh xuống −40 dB) | Nhát/phút | Im lặng (dưới −40 dB của nhát điển hình) | Mức có cổng |
|---|---|---|---|---|---|
| singing_bowl (bản thu) | 18 → **16 s** (+ `regularity` 0,4 → 0,85) | 31–37 s (−20 dB: 13–17 s, −30 dB: 27–30 s) | 3,43 → 3,80 | 1,9% → 0,2% | −21,1 → −20,2 dBFS |
| singing_bowl (thuật toán, dự phòng) | 18 → **16 s** | 18,2 s | 3,43 → 3,87 | 1,0% → 0,1% | −17,6 → −19,5 dBFS |
| temple_bell | 40 → **21 s** | 20,5 s | 1,53 → 2,93 | **44,8% → 4,2%** | −19,9 → −19,4 dBFS |
| gong | 45 → **16 s** | 14,4 s | 1,43 → 3,80 | **61,7% → 4,5%** | −19,5 → −19,3 dBFS |

- Temple và gong là hai âm có "quãng im dài" thật: 45% và 62% thời gian dưới −40 dB so với nhát điển hình. Khoảng gõ mới bằng thời gian ngân, còn ~4% im.
- Bát bản thu **cố ý không theo quy tắc −40 dB** (xem mục 1): quy tắc đó cho khoảng 35 s, thưa hơn cả 18 s hiện tại, trái với lời chủ nhân. Chọn mốc −20 dB, và sửa phân bố khoảng gõ (nhát chồng lên đuôi còn to, và quãng cách tới 53 s).
- Mọi chuông vẫn −20 ± 1,5 dBFS có cổng, đỉnh −1,0 dBFS (trần mềm). `BellVoice` (chuông phiên thiền, Pomodoro) **không đổi**.
- Fingerprint 131 dòng so với main a9e8736: **127 giống từng bit, 4 dòng đổi** (gong, temple_bell, singing_bowl thuật toán, singing_bowl bản thu). Toàn gói Release: 538 test đạt, không warning.

## 1. Đo thời gian ngân

Công cụ: `BellDiagnostics` stage `ring` (một nhát gõ, `interval` 120 s nên không có nhát thứ hai, 90 s, tham số mặc định của catalog, đã tính vang sảnh `space`) và stage `density` (10 phút x 3 seed). Đường bao = công suất trung bình trượt 1 s của các khối 100 ms (phách của bát làm đường bao 100 ms nhảy vài dB); "đỉnh" = 0,5 s to nhất; thời gian = lần đầu đường bao thấp hơn đỉnh X dB.

```bash
NOIZE_BELL_DIAG=1 NOIZE_BELL_DIAG_STAGES=ring tools/swift-test.sh w6-bells-release -c release --filter NoizeToolsTests.BellDiagnostics
NOIZE_BELL_DIAG=1 NOIZE_BELL_DIAG_STAGES=density NOIZE_BELL_CASES="singing_bowl:16,a:singing_bowl:16,temple_bell:21,gong:16" tools/swift-test.sh w6-bells-release -c release --filter NoizeToolsTests.BellDiagnostics
```

| Âm (mặc định) | −20 dB | −30 dB | −40 dB | −50 dB |
|---|---|---|---|---|
| bell-bowl-1 (rootHz 165, rate 0,905) | 13,3 s | 27,9 s | 36,9 s | 52,8 s (hết file) |
| bell-bowl-2 | 13,5 s | 29,5 s | 37,3 s | 38,0 s (hết file) |
| bell-bowl-3 | 17,4 s | 27,2 s | 30,6 s | 31,2 s (hết file) |
| singing_bowl thuật toán | 8,5 s | 13,9 s | 18,2 s | 23,4 s |
| temple_bell (82 Hz) | 9,3 s | 16,3 s | 20,5 s | 24,8 s |
| gong (70 Hz) | 7,5 s | 9,9 s | 14,4 s | 20,7 s |

Đuôi vang của sảnh (T60 4–5,5 s; `space` 0,45 cho bản thu) đã nằm trong các số trên.

### Bát bản thu: vì sao không theo −40 dB

Ba bản thu bát là chuông thật, đuôi file 30–50 s, mờ dần (bell-bowl-1: −29 dB ở 25 s, −44 dB ở 50 s). Theo quy tắc −40 dB khoảng gõ sẽ khoảng 35 s: **thưa hơn hiện tại** (18 s), trái với "lặp thường xuyên hơn". Số liệu 10 phút x 3 seed (mức của nhát trước ngay lúc nhát mới đến, tính so với nhát mới):

| Cấu hình (interval : regularity) | nhát/phút | khoảng min / median / p90 / max (s) | đuôi trước, trung bình | 10% nặng nhất | im | mức có cổng |
|---|---|---|---|---|---|---|
| 18 : 0,4 (trước) | 3,43 | 7,3 / 16,3 / 29,8 / 53,4 | −24,3 dB | **−8,6 dB** | 1,9% | −21,1 |
| 20 : 0,8 | 3,07 | 16,0 / 18,9 / 24,4 / 33,1 | −23,1 | −16,5 | 0,2% | −21,5 |
| 24 : 0,7 | 2,53 | 16,9 / 22,8 / 31,3 / 47,6 | −29,1 | −17,5 | 1,1% | −22,3 |
| 30 : 0,7 | 2,00 | 21,2 / 28,5 / 41,4 / 59,5 | −50,6 | −20,3 | 6,6% | −22,8 |
| **16 : 0,85 (sau)** | **3,80** | **13,6 / 15,5 / 18,6 / 23,9** | **−19,1** | **−13,6** | **0,2%** | **−20,2** (−20,5 / −18,8 / −21,3) |

Lý do chọn 16 s / 0,85:
- Bát bản thu gần như không bao giờ im (1,9% trước đây); vấn đề thật của nó là **phân bố khoảng gõ** (`regularity` 0,4 → khoảng = mean × (0,4 + 0,6 x Exp(1)): 23% nhát đến sau chưa đầy 10 s lúc nhát trước còn −8,6 dB, và có quãng 53 s).
- `regularity` 0,85 làm khoảng nhỏ nhất = 0,85 x 16 = 13,6 s, đúng mốc −20 dB ngắn nhất của ba bản thu (13,3 s): không nhát nào chồng lên đuôi còn to. Dài nhất đo được 24 s.
- 16 s (không phải 18 hay 20) để tăng mật độ 3,43 → 3,80 nhát/phút theo ý "thường xuyên hơn chút".
- Nếu lead muốn bát theo đúng −40 dB: đặt `interval` 30–35 s và nhớ chủ nhân đang đòi lặp **nhiều** hơn. Chỉ cần đổi một dòng catalog.

### Theo độ ngân khi đổi `rootHz`

- **Thuật toán** (temple, gong, bát dự phòng): độ ngân gần như không đổi theo `rootHz` (temple −40 dB: 20,2 / 20,0 / 21,4 s ở 110 / 165 / 330 Hz; gong 16,1 / 14,8 / 14,5 s). Bảng partial dùng T60 cố định theo giây, nên không cần làm khoảng gõ bám `rootHz`.
- **Bản thu**: độ ngân tỉ lệ 1/rate (rate = rootHz / 182,3). −30 dB ở rootHz 110 / 165 / 330 Hz: 40–42 / 27–30 / 14,5–17,6 s. Khoảng gõ cố định 16 s (10 phút, 3 seed):

  | rootHz | đuôi trước, trung bình | 10% nặng nhất | im | mức có cổng |
  |---|---|---|---|---|
  | 330 | −34,8 dB | −21,9 dB | 2,5% | −22,1 |
  | 220 | −21,7 | −16,1 | 0,2% | −20,8 |
  | 165 (mặc định) | −19,1 | −13,6 | 0,2% | −20,2 |
  | 110 | −13,2 | −9,4 | 0,2% | −19,2 |
  | 80 | −9,3 | −5,8 | 0,2% | −17,2 |

  Từ khoảng 110 Hz trở xuống nhát chồng lên đuôi còn khá to. Làm khoảng gõ bám độ ngân cần một trường mới ở `EventSpec` (`followRate`) mà luật đợt 6 cấm sửa (Contracts/), nên **chưa làm**, ghi đề xuất vào `docs/CONTRACT-CHANGES.md` kèm số đo. Nhược điểm cần cân nhắc: số "Khoảng gõ" trên thanh chỉ còn đúng ở cao độ gốc của bản thu. Thanh "Khoảng gõ" vẫn chạy bình thường (test mới: 10 s → 60 nhát, 40 s → 15 nhát trong 10 phút, cả bản thu và thuật toán).

## 2. Từng âm: trước → sau

Số đo 10 phút, 3 seed (slot 0–2), tham số mặc định của catalog. "Đuôi trước" = mức của 1 s ngay trước nhát mới, so với nhát mới.

| | singing_bowl (bản thu) | singing_bowl (thuật toán) | temple_bell | gong |
|---|---|---|---|---|
| `interval` | 18 → 16 | 18 → 16 | 40 → 21 | 45 → 16 |
| nhát/phút | 3,43 → 3,80 | 3,43 → 3,87 | 1,53 → 2,93 | 1,43 → 3,80 |
| khoảng min / max (s) | 7,3 / 53,4 → 13,6 / 23,9 | 14,4 / 21,4 → 12,8 / 19,2 | 32,2 / 47,8 → 16,9 / 25,1 | 36,1 / 53,2 → 12,8 / 19,1 |
| đuôi trước (trung bình; 10% nặng nhất) | −24,3; −8,6 → −19,1; −13,6 | −35,7; −30,9 → −32,1; −26,9 | −67,3; −56,9 → −38,1; −31,3 | −139; −84,4 → −39,3; −32,6 |
| im (< −40 dB nhát điển hình) | 1,9% → 0,2% | 1,0% → 0,1% | 44,8% → 4,2% | 61,7% → 4,5% |
| mức có cổng (dBFS) | −21,1 → −20,2 | −17,6 → −19,5 | −19,9 → −19,4 | −19,5 → −19,3 |
| mức hoạt động 400 ms | −21,1 → −20,2 | −17,7 → −19,5 | −20,0 → −19,5 | −19,5 → −19,3 |
| đỉnh (max 3 seed) | −1,1 → −1,0 | −1,0 → −1,1 | −1,0 → −1,0 | −1,0 → −1,0 |

Cân mức:
- Gõ dày hơn **hầu như không đổi** mức có cổng của temple và gong (cổng −50 dBFS đã loại phần đuôi nhỏ), nên không đổi `kGain` của hai âm này.
- Bát bản thu: 16 s / `regularity` 0,85 ở `eventGainDb` 3,0 cho −20,6 dBFS (3 seed); nâng `eventGainDb` 3,0 → 3,4 (+0,4 dB) để về giữa dải: −20,2, từng seed −20,5 / −18,8 / −21,3 (độ lệch giữa các seed ±1,3 dB). Không nâng thêm vì đỉnh đã chạm trần mềm −1,0 dBFS.
- Bát thuật toán: đã −17,6 từ khi catalog đặt 165 Hz (đợt 5 cân ở 220 Hz). `hallGainCompensation[0]` 1,464 → 1,111 đưa về −19,5.
- `TonalEngineTests.Bell.testActiveRmsIsMinus20dBFS` siết từ ±2 xuống ±1,5 (seed 42, 180 s): đạt cả ba variant.

## 3. Thay đổi

- `catalog.json`: chỉ `params.interval` của `singing_bowl` (18 → 16), `temple_bell` (40 → 21), `gong` (45 → 16). `engines.bell.params.interval` giữ (min 4, max 120, default 20). Cả ba ghi vào `docs/CONTRACT-CHANGES.md`.
- `recordings.json`, mục `singing_bowl`: `events.regularity` 0,4 → 0,85; `eventGainDb` 3,0 → 3,4.
- `BellEngine.swift`: chỉ `hallGainCompensation[0]` (bát thuật toán). Lịch gõ vẫn `interval x U(0,8; 1,2)` (hệ số biến thiên 0,115, đúng yêu cầu "có biến thiên tự nhiên" và test 0,08–0,15 của docs/04c). Không sửa `RecordingEventStream`: `regularity` đã có sẵn trong manifest là đủ.
- **`BellVoice` không đổi** (không sửa `BellVoice.swift`, `BellRecipe`, `BellMallet`, `GongBloom`), nên chuông phiên thiền/Pomodoro, nhắc thở giống từng bit; test BellVoice trong `TonalEngineTests` đạt.
- Test: `BellScheduleTests` (mới, `NoizeToolsTests`, Release): (1) khoảng gõ mặc định ≈ thời gian ngân của bell thuật toán (0,8–1,3 x ring −40 dB); (2) bát bản thu: khoảng nhỏ nhất ≥ mốc −20 dB ngắn nhất, khoảng gõ ≤ mốc −30 dB, `regularity` ≥ 0,8; (3) 10 phút x 2 seed: không nhát nào rơi lên đuôi to (bản thu −12,8 dB, thuật toán −23,9 / −29,4 / −29,8 dB dưới nhát điển hình), im ≤ 2–12%, im liên tục ≤ 3–8 s; (4) thanh "Khoảng gõ" vẫn chỉnh được mật độ. `TonalEngineTests.testStrikeCountsFollowTheInterval` tính từ `interval` của catalog (600 / 16, 600 / 21, 600 / 16, ±15%). `BellDiagnostics` thêm stage `ring` và `density`.
- Docs: `docs/04c` (bảng mặc định, ngưỡng test, ghi chú đợt 6), `docs/10` (ánh xạ singing_bowl).

## 4. Kiểm tra

| Kiểm tra | Kết quả |
|---|---|
| Fingerprint (`NOIZE_FINGERPRINT=1 ... SoundFingerprint`, 131 dòng: mọi âm thuật toán và bản thu, có đổi tham số lúc 10 s) | 127 dòng giống từng bit với cây gốc a9e8736; 4 dòng đổi: `gong algorithmic`, `temple_bell algorithmic`, `singing_bowl algorithmic`, `singing_bowl recorded`. `wind_chimes`, `bamboo_chimes` (cùng họ chuông) và mọi âm khác không đổi |
| Toàn gói Release (`tools/swift-test.sh w6-bells-release -c release`) | 538 test đạt (49 + 279 + 120 + 90), 0 lỗi, 0 warning |
| Scene `meditate_temple`, `meditate_bowl` | dùng tham số mặc định (không ghi đè `interval`) nên theo khoảng gõ mới |

## 5. Cần chủ nhân nghe

1. **Chuông chùa mỗi 17–25 s**: ngân hết rồi gõ lại. So với 40 s trước đây có thể thấy dày hơn nhiều. Nếu nặng nề, kéo thanh "Khoảng gõ" lên 28–30 s (còn ~4 s im giữa các nhát).
2. **Cồng mỗi 13–19 s** (trước 45 s) là thay đổi lớn nhất. Phần ngân sâu của cồng nằm ở 70–140 Hz, loa điện thoại không phát được: trên loa ngoài tai chủ nhân nghe như ngân ngắn hơn đo (−30 dB sau 9,9 s), nên có thể thấy quãng im ngắn giữa các nhát; tai nghe thì khớp số đo. Nếu thấy dồn thì đặt 20–24 s.
3. **Chuông xoay mỗi 14–24 s**, đều hơn (không còn hai nhát liền nhau cách 7 s, không còn quãng 50 s im). Quy tắc "nhát sau đến khi nhát trước hết vang" **chưa áp** cho bát (sẽ 35 s). Nghe thử xem 16 s đã đủ "hết vang rồi gõ" chưa; nếu muốn thưa lại thì 20–24 s (bảng mục 1).
4. **Bát ở cao độ thấp** (kéo `rootHz` xuống dưới ~110 Hz): bản thu ngân lâu hơn nên nhát mới chồng lên đuôi còn to (bảng mục 1). Kéo "Khoảng gõ" lên bù được. Làm tự động cần đề xuất `followRate` ở `docs/CONTRACT-CHANGES.md`.
5. Thanh "Khoảng gõ" hạ dưới thời gian ngân (4–10 s) thì chuông chồng lên nhau: đó là lựa chọn của người nghe, không chặn.

## Sau khi chủ nhân nghe (15/12, lead)

- **Chuông chùa nhanh hơn 1,5 s:** `temple_bell.params.interval` 21 → **19,5 s** (ngân −40 dB 20,5 s, tỉ lệ 0,95, im 2%). Bước thanh "Khoảng gõ" của engine bell 1 → 0,5 s để mặc định nằm đúng nấc.
- **Cồng vang xa hơn:** hall của gong trong `BellEngine.hallSettings` (5,0 s, 3 800 Hz, 28 ms, mix 0,42) → (**8,0 s, 3 200 Hz, 45 ms, mix 0,55**): đuôi vang dài hơn, phản xạ đầu đến muộn hơn (gian rộng hơn), tối hơn và nhiều vang hơn so với tiếng gốc nên nghe xa hơn. `hallGainCompensation[2]` 1,160 → 1,040 để giữ mức: active RMS −19,9 dBFS, đỉnh −1,0. Khoảng gõ vẫn 16 s.
