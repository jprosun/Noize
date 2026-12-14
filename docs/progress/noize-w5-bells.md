# noize-w5-bells (đợt 5, nhóm BELLS)

Nhánh `wave5/bells`. Âm: singing_bowl, wind_chimes (bản thu), temple_bell, gong, bamboo_chimes (thuật toán), chuông phiên thiền/Pomodoro (BellVoice). Góp ý của chủ nhân: "Chuông xoay nghe rất khó chịu"; "Mọi chuông cần thêm không gian: càng rộng càng thoải mái" (docs/11 mục 10, 11).

## Tóm tắt

- **Chuông xoay khó chịu, nguyên nhân đo được:** bản thu cũ là **hai chuông khác nhau, lệch tông** (bowl-1 trầm, bowl-2 sáng với partial mạnh nhất ở 1645 Hz, ×5,2 so với gốc). Ở `rate` mặc định 1,386, partial đó lên 2,28 kHz và 3,56 kHz: 43% năng lượng của bowl-2 rơi vào dải chói 2–5 kHz (cả âm: 14,9%). Thêm biến thiên tốc độ ±3% của oneshot làm các nhát lệch nhau tới **91 cent**. Hai chuông lệch tông chồng lên nhau, mỗi nhát lại lệch thêm, nên nghe như chuông lạc giọng.
- **Sửa:** thay bằng ba nhát gõ của **một** chuông (s-light, gốc 182 Hz, dùi mềm, CC0), biến thiên tốc độ riêng cho bản thu này ±0,15% (trường mới `speedSpread`). Kết quả: lệch giữa các nhát còn 5 cent, dải 2–5 kHz 14,9% → 0,3%, trọng tâm phổ 875 → 416 Hz, roughness 0,100 → 0,071.
- **Không gian:** primitive mới `HallReverb` (sảnh dài 2,2–5,5 s, rộng, đuôi mượt, không che đòn đánh). Dùng cho cả năm âm chuông và BellVoice; engine bản thu có điều khiển mới `space`. Mix equal-power và chuẩn hóa mức wet, nên độ to giữ −20 dBFS.
- **Giữ nguyên âm khác:** đối chiếu fingerprint 112 dòng (mọi âm, thuật toán và bản thu, có đổi tham số giữa chừng). Chỉ 7 dòng chuông đổi, 105 dòng còn lại giống từng bit.

## 1. Chuông xoay (singing_bowl): đo

Công cụ: `BellDiagnostics` stage `bowl` (render 10 phút, tách từng nhát, đo tốc độ thật, roughness Sethares, phổ). Số "trước" là bản đã ship (bowl-1 + bowl-2, ±3%).

| Số đo | Trước | Sau |
|---|---|---|
| Lệch cao độ giữa các nhát (max − min) | 91 cent (max lệch 51) | 5 cent |
| Năng lượng 2–5 kHz | 14,9% (bowl-2 riêng: 43,2%) | 0,3% |
| Trọng tâm phổ | 875 Hz | 416 Hz |
| Roughness trung bình (Sethares) | 0,100 (p90 0,145) | 0,071 (p90 0,129) |
| Gated RMS / đỉnh (audit) | −18,1 / −1,0 dBFS | −19,8 / −1,3 dBFS |
| L/R correlation | 0,85 | 0,36 (width 0,8 + hall) |

Thử từng biến trên bản cũ: chỉ bỏ ±3% (spread 0,2%) còn 6 cent nhưng 2–5 kHz vẫn 14,9% (do bowl-2). Chỉ bowl-1: trầm, 0% chói nhưng chỉ một bản thu nên lặp rõ. Nên phải thay cả bản thu. Trên bản mới, nếu vẫn để ±3% thì lệch lại 91 cent và roughness 0,130 (gần gấp đôi 0,071): cần cả hai sửa.

Bản thu mới (thư mục data, tổng 2,87 MB / ngân sách 8 MB):

| File | Freesound | Độ dài | `trim` | `rootHz` | `gainDb` |
|---|---|---|---|---|---|
| bell-bowl-1.mp3 | s-light 415135 "single strike 1" | 50,0 s | 0–48,22 s | 182,3 | −5,6 |
| bell-bowl-2.mp3 | s-light 415139 "single strike 2" | 39,0 s | 0–34,08 s | 182,3 | −5,6 |
| bell-bowl-3.mp3 | s-light 415140 "single strike 7" | 37,0 s | 0–27,8 s | 180,7 | −5,6 |

Ba nhát cùng một chuông: chung cặp partial đôi 513,5/518,4 Hz, 960/966 Hz, 1489/1508 Hz (tiếng "wah" chậm tự nhiên). 48 kHz stereo, khoảng 184 kbps; giấy phép CC0 kiểm trên từng trang. Đã xóa bowl-1.mp3, bowl-2.mp3 và dòng CREDITS của chúng (chỉ singing_bowl dùng).

`recordings.json` của singing_bowl: `rate` map `rootHz` [91,15, 364,6] → [0,5, 2], tức rate = rootHz / 182,3, nên chuông kêu đúng cao độ `rootHz` của catalog (mặc định 220 Hz → rate 1,207; bản cũ 1,386); `highpassHz` theo `rootHz` [45,6, 182,3]; `regularity` 0,4; pan ±0,4; `width` 0,8; `space` 0,45; `eventGainDb` 3,0 (cũ 6,2). Mỗi bản thu có `speedSpread` 0,0015.

## 2. Không gian: `HallReverb` (NoizeDSP/Primitives, mới)

Cấu trúc: send qua high-pass (150 Hz) → 6 phản xạ sớm (7,3–41,9 ms, xen kẽ trái phải) → pre-delay → 2 allpass Schroeder mỗi kênh (nghe trực tiếp, nên không có "lỗ" trước đuôi) → FDN 8 đường (46–113 ms ở 48 kHz, ma trận Householder, damping one-pole trong vòng lặp). Đường ra trái và phải lấy từ các đường khác nhau nên đuôi rộng. Dry giữ nguyên, đuôi bắt đầu sau pre-delay nên đòn đánh không bị đục.

| Tham số | Giá trị | Lý do (đo) |
|---|---|---|
| Phân phối công suất wet | phản xạ sớm 0,30, allpass 0,15, đuôi 0,55 | đầy ngay sau nhát đánh, đuôi chiếm phần lớn |
| Bass crossover | 120 Hz (bậc 2: phần bên dưới của wet phải đi theo wet trái) | Bản đầu cho gốc chuông ngược pha (L/R wet −0,32, mono bị khoét). 350 Hz làm chuông trầm quá hẹp (temple 0,98). 120 Hz: dưới 150 Hz corr > 0,5, 2–3 kHz \|r\| < 0,3 |
| Điều biến đường 1, 2, 5, 6 | ±0,4 ms, sine 0,127/0,151/0,173/0,211 Hz, nội suy tuyến tính | Tone giữ lâu rơi vào đỉnh/đáy mode cố định: mức wet dao động mạnh theo cao độ. Có điều biến: độ lệch chuẩn 5,5 → 4,3 dB |
| Ổn định mức wet | theo dõi send/wet 1,5 s, gain đổi trong 2 s, kẹp ±6 dB, chỉ chỉnh khi send còn ≥ 25% trung bình | Sau điều biến vẫn còn ±4 dB. Có ổn định: độ lệch chuẩn còn 2,5 dB, min −6,2 dB (cũ −16,1). Đuôi sau khi ngừng đánh không bị chỉnh |
| Chuẩn hóa | đuôi chuẩn hóa trên dải 150 Hz–3 kHz, `tailTrimDb` 1,5 | wet trung bình bằng input (ồn trắng −0,15 dB; tone 200–3000 Hz trung bình −0,5 dB) nên `mix` đổi không gian, không đổi độ to |
| Chi phí | 0,05 s CPU / 60 s stereo | buffer lũy thừa 2 + đệm 80 float chống trùng cache set; chỉ số không rẽ nhánh |

Thiết lập từng âm (decay T60, damping, pre-delay, mix equal-power):

| Âm | Trước | Sau |
|---|---|---|
| singing_bowl (thuật toán) | không vang | 4,0 s, 4500 Hz, 22 ms, 0,42 |
| temple_bell | không vang | 5,5 s, 3500 Hz, 30 ms, 0,45 |
| gong | không vang | 5,0 s, 3800 Hz, 28 ms, 0,42 |
| wind_chimes (thuật toán) | FDNReverb 1,2 s, mix 0,15 | 4,5 s, 5000 Hz, 20 ms, 0,42 |
| bamboo_chimes | FDNReverb 1,2 s, mix 0,08 | 2,2 s, 3500 Hz, 16 ms, 0,32 (tre tắt nhanh) |
| BellVoice (4 loại chuông) | không vang | 4,5 s, 4000 Hz, 24 ms, 0,42; nhắc thở và nhắc giữ vẫn khô; hall tự dừng và xóa sau đuôi |
| Bản thu (`space`) | không có | 4,5 s, 4500 Hz, 24 ms; singing_bowl 0,45, wind_chimes 0,4 |

Bù mức hall (để đúng −20 dBFS sau khi wet thay một phần dry): BellEngine [1,464, 1,572, 1,160], ChimesEngine [1,205, 1,373], BellVoice `kindGains` [0,370, 0,415, 0,246, 0,245] (bát ở 165 Hz, mục 9).

## 3. Từng âm: trước → sau

Gated RMS / đỉnh ở tham số mặc định; L/R correlation và side/mid (càng gần 0 dB càng rộng) đo trên 2 phút (`BellDiagnostics` stage `space`).

| Âm | Mức trước | Mức sau | L/R trước → sau | side/mid trước → sau |
|---|---|---|---|---|
| singing_bowl (bản thu) | −18,1 / −1,0 | −19,8 / −1,3 (audit) | 0,90 → 0,30 | −11,6 → −2,6 dB |
| temple_bell | −20,3 / −1,1 | active −20,1 / −1,0 | 1,00 → 0,95 | −25,5 → −16,1 dB |
| gong | −20,1 / −1,0 | active −20,1 / −1,0 | 0,93 → 0,87 | −14,5 → −11,4 dB |
| wind_chimes (bản thu) | −20,5 / −1,0 | −20,0 / −1,0 (audit) | 0,89 → 0,52 | −12,2 → −4,9 dB |
| bamboo_chimes | −18,7 / −1,0 | active −20,0 / −1,0 | 0,80 → 0,63 | −9,6 → −6,4 dB |
| singing_bowl (thuật toán, khi không có bản thu) | | active −20,1 / −1,0 | | |
| wind_chimes (thuật toán) | | active −20,0 / −1,2 | | |

BellVoice (đỉnh / RMS 2 s): chuông 0 (bát, 165 Hz) −6,0 / −17,0, chuông 1 −6,0 / −19,8, chuông 2 −6,0 / −18,3, chime −9,6 / −25,5. Mọi test mức, click, cao độ của BellVoice đạt.

temple_bell và gong rộng ít hơn: năng lượng của chúng nằm phần lớn dưới 120 Hz (hum của temple ở nửa tần số gốc), mà dưới crossover thì wet cố ý đi cùng pha hai tai (tránh ngược pha và mất bass khi nghe mono). Side vẫn tăng 3–9 dB.

## 4. Engine bản thu (Recording*.swift)

- `RecordingSpec.speedSpread` (tùy chọn): oneshot phát ở tốc độ 1 ± spread, 0…0,1, bỏ trống = 0,03 như cũ. `RecordingEventStream` dùng spread của từng nguồn.
- `ControlKind.space` (0…1, mặc định 0): `RecordingGenerator` chỉ tạo `HallReverb` khi âm khai báo `space`; chạy sau room (`wet`), dry/wet equal-power đổi mượt theo từng mẫu; về 0 thì xóa hall. `space` = 0 cho đầu ra giống từng bit như khi không khai báo (có test).
- Hai thay đổi hợp đồng đã ghi `docs/CONTRACT-CHANGES.md` (đều tùy chọn, tương thích ngược) và bảng điều khiển docs/10 §2.
- wind_chimes: `width` 1,3, `space` 0,4, `gainDb` 0,9 (cũ 1,2).

## 5. Kiểm tra

| Kiểm tra | Kết quả |
|---|---|
| `scripts/audit-recordings.sh` (singing_bowl, wind_chimes) | level: −19,8 / −1,3 (sau khi cân lại ở mục 9) và −20,0 / −1,0 dBFS, underrun 0. adjust: mọi thanh chỉnh đạt (bowl rootHz ΔRMS 4,1 dB, Δ trọng tâm 263%; interval Δ sự kiện 94%; chimes wind 6,9 dB; rootHz Δ trọng tâm 237%). seams wind_chimes đạt. repeat: 0,882 và 0,687 (< 0,9) |
| Recording tests (`NoizeAudioTests.Recording`, `RecordingManifestTests`, Release) | đạt; độ lệch tốc độ lớn nhất của singing_bowl 0,00145 (thunder vẫn 0,027) |
| TonalEngineTests + HallReverbTests (Release) | 73 test đạt |
| Fingerprint so với nền đợt 4 | 105/112 dòng giống từng bit; 7 dòng đổi đều là chuông |
| Benchmark 8 lớp (`testEightHeavyLayersRecordedAndAlgorithmicBenchmark`) | 0,69–0,73 s CPU luồng render (< 0,8); trên cây nền cùng lúc 0,69–0,72 s, test này không có chuông |
| 8 lớp gồm 5 chuông có hall (bowl + chimes bản thu có `space`, temple, gong, bamboo, cafe, train, space_pad) | 0,689 s |
| Benchmark từng engine (60 s) | HallReverb 0,053; singing_bowl 0,088; temple 0,078; gong 0,100; wind 0,095; bamboo 0,073 (ngân sách 0,15); BellVoice 0,128–0,132 |
| Toàn gói Release (`tools/swift-test.sh w5-bells-release -c release`) | 524 test đạt (35 + 280 + 120 + 89), không warning mới (chạy lại sau mục 9) |

## 6. Sửa ngoài file của nhóm (có lý do)

- `TonalEngineTests.swift`: đo cao độ/độ sáng/beat trên bản khô (`debugSetHallMix(0)`), vì đuôi hall làm lệch phép đo phổ. Bamboo tắt nhanh tách hai trường hợp: hall tắt → 40 dB như cũ, hall bật → 24 dB. Ngưỡng benchmark BellVoice 0,1 → 0,16 s (ghi CONTRACT-CHANGES): hall tốn khoảng 0,05 s, chỉ một BellVoice mỗi phiên.
- `RecordingAnalyzer.swift`, `RecordingManifestTests.swift`, `RecordingTestSupport.swift`: đổi id bowl-1/2 sang bell-bowl-1/2/3; thêm `space` vào miền điều khiển; manifest test bắt oneshot có cao độ đặt `speedSpread` ≤ 0,003; số bản thu `>= 30` (đợt 5 các nhóm thêm file).
- `RecordingEngineTests.swift`: thêm test `space` (tắt = giống từng bit, bật = rộng hơn, giữ mức, không click) và test tốc độ sự kiện nằm trong spread.
- Mới, của nhóm: `HallReverbTests.swift`, `BellDiagnostics.swift` (`NOIZE_BELL_DIAG=1`, các stage recordings, candidates, bowl, space, stereo, repeat, roots, bench), `SoundFingerprint.swift` (`NOIZE_FINGERPRINT=1`, chạy được trên cây cũ để so).

## 7. Đo lặp của chuông (để lead đọc audit đúng)

Trước khi tăng `width`, repeat của singing_bowl từng là 0,986. Đó là hai cửa sổ 20 s **kề nhau** cùng nằm trong một đuôi ngân của tone in-tune, không phải lặp đoạn. Các cặp không kề nhau tối đa 0,841, 0/378 cặp ≥ 0,9. Âm thuật toán cũng vậy: temple 0,987, gong 0,967. Số hiện tại 0,882 đạt.

## 8. Cần chủ nhân nghe

1. **Lượng hall:** singing_bowl `space` 0,45, wind_chimes 0,4, mix 0,42–0,45 cho chuông thuật toán và BellVoice. Muốn rộng hơn nữa có thể tăng tới khoảng 0,6 mà mức vẫn giữ.
2. **Temple, gong vẫn khá "giữa đầu"** (L/R 0,95 và 0,87) vì phần trầm cố ý cùng pha. Nếu muốn rộng hơn: hạ crossover 120 → 80 Hz (đánh đổi: nghe mono yếu bass hơn).
3. **Chuông xoay mới:** một chuông 182 Hz, ba nhát; nghe có quá đều không (thanh `rootHz` vẫn đổi tông, `interval` đổi mật độ). `width` 0,8 vì bản thu gốc có chỗ ngược pha nhẹ ở tần thấp.
4. **Mức theo cao độ:** khi kéo `rootHz`, mức của chuông giữ lâu dao động 3–6 dB (bản khô gần như phẳng). Bowl bản thu 3,2 dB, temple 4,2, gong 3,8, bowl thuật toán 6,2. Nguyên nhân: tone giữ lâu trong phòng vang luôn rơi vào mode ngẫu nhiên. Đã giảm bằng điều biến và ổn định mức (độ lệch chuẩn tone 5,5 → 2,5 dB); phần còn lại là đặc tính của vang thật. Nghe thử ở rootHz thấp và cao.
5. BellVoice: chuông phiên có đuôi dài 4,5 s; nhắc thở vẫn khô. Có nên cho đuôi ngắn hơn khi Pomodoro không?
6. **Cao độ bát:** nghe singing_bowl ở `rootHz` 165 (đề xuất) và 220 (hiện tại), cả trong cảnh meditate_bowl cùng om_drone; chuông bát của phiên giờ ở 165 Hz (mục 9).

## 9. Bổ sung của lead: bát trầm, ấm

Lead chuyển nghiên cứu SoundAsleep (KTH 2025): người thử chê tiếng chuông bát quá cao. Dặn: chọn bát trầm, ấm (cơ bản khoảng 100–300 Hz, ít hài cao chói), kiểm cao độ cơ bản và 2–5 kHz trước và sau, mặc định thanh cao độ ở phía trầm. Đo bằng `BellDiagnostics` stage `pitch` (phổ công suất trung bình 3 phút) và `pitchlevel` (mức, 10 phút).

| singing_bowl | Cơ bản | Partial mạnh nhất | 2–5 kHz | Trọng tâm phổ |
|---|---|---|---|---|
| Trước (bản ship, rootHz 220) | 220 Hz (bowl-1) và 438 Hz (bowl-2) | 2280 Hz (bowl-2) | 14,9% | 875 Hz |
| Sau, rootHz 220 (mặc định hiện tại) | 220 Hz | 220 Hz (kế: 619 Hz −8 dB) | 0,3% | 416 Hz |
| Sau, rootHz 165 (đề xuất) | 165 Hz | 165 Hz (kế: 465 Hz −7 dB) | 0,1% | 330 Hz |
| Bản thuật toán, rootHz 165 | 165 Hz | 165 Hz (kế: 458 Hz −8 dB) | 0,0% | 235 Hz |

Bát s-light đã là bát trầm (gốc 182 Hz, dùi mềm); phần trên 1 kHz chủ yếu là các partial 0,6–1,2 kHz của chính chuông, không có hài chói. Nhát gõ bell-bowl-3 sáng nhất (trọng tâm phổ riêng 799 Hz, 2–5 kHz 1,2%) nhưng nhỏ hơn hai nhát kia khoảng 2 dB.

Làm:
- **Đề xuất catalog** `singing_bowl.rootHz` 220 → **165 Hz** (CONTRACT-CHANGES; catalog là hợp đồng, lead đổi). Chọn 165 vì mức không phải cân lại, khác với 136 hoặc 181,5 Hz:

  | rootHz | bản thu (gated, 10 phút) | thuật toán (gated, 10 phút) |
  |---|---|---|
  | 136,1 | +0,7 dB | +2,3 dB |
  | 165 | −1,1 dB | +0,5 dB |
  | 181,5 | −0,9 dB | +2,6 dB |

  Số là chênh so với 220 Hz. Ở 165 Hz, rate 0,905 nên bản thu phát gần tốc độ gốc; quãng ba thứ trên om_drone 136,1 Hz của cảnh meditate_bowl.
- `eventGainDb` của bản thu 2,6 → 3,0, để cả 220 lẫn 165 Hz đều nằm giữa khoảng: audit ở 220 Hz −19,8 / −1,3 dBFS, ở 165 Hz ước −20,9.
- **BellVoice**: chuông bát 220 → 165 Hz, `kindGains[0]` 0,370 (đỉnh −6,0, RMS 2 s −17,0). 04c ghi "giống BellEngine variant tương ứng", nên khớp mặc định đề xuất; nằm dưới nhắc thở 220 Hz đúng một quãng bốn.
- temple_bell (82 Hz) và gong (70 Hz) vốn đã trầm, không đổi.

