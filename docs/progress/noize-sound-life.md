# noize-sound-life · tiến độ W2-LIFE

Nhánh `wave2/noize-sound-life`, làm trên bản chụp tạm của DSP nền (noize-dsp vẫn đang hoàn thiện). Không sửa `Primitives/`, `Analysis/`, `Chain/`, `Contracts/`, `GeneratorFactory`.

## Xác nhận lại trên DSP nền bản CUỐI (commit `cff5d76`)

Chạy lại sau khi lead thay `Primitives/Analysis/Chain` bằng bản cuối của noize-dsp: Release 65 test xanh (13,8 giây, benchmark tối đa `frogs` 0,107 giây, `highway` 0,099 giây, dưới 0,15), Debug 65 test xanh (5 phút 44 giây, 1468 giây CPU), không cảnh báo biên dịch. Số đo độ to và đỉnh không đổi. Không tạo hay boot máy ảo iOS, các lệnh build chạy lần lượt.

## Đã làm

- Thay ruột 12 engine: `InsectsEngine`, `FrogsEngine`, `BirdsEngine`, `PurrEngine`, `HeartbeatEngine`, `MotorEngine`, `TrainEngine`, `TicksEngine`, `TypingEngine`, `BabbleEngine`, `CityEngine`, `ShushEngine` (29 âm). Giữ tên lớp, `public final class`, `init(config:)`, cách `GeneratorFactory` gọi.
- Mọi engine: bộ đếm khối điều khiển 32 mẫu theo chỉ số mẫu tuyệt đối (đầu ra không phụ thuộc cỡ khối, đã kiểm 64/512/4096), `setParameter` chỉ ghi ô `targets` cấp phát sẵn, bỏ qua khóa lạ và giá trị NaN, `reset()` đưa về trạng thái đầu cùng seed, `debugEventCount` + `debugSmoothed(_:)`, móc đếm riêng (`debugChirpCount`, `debugBoutCount`/`debugBoutLog`, `debugPhraseCount`/`debugPhraseRegenCount`/`debugPhraseLog`, `debugKeyCount`, `debugClinkCount`, `debugVehicleCount`/`debugVehicleLog`…).
- Tiện ích dùng chung (internal, đầu `Engines/MotorEngine.swift`): `LifeConst`, `LifePeak`, `LifeMath`, `LifeTable`, `LifeRamp` (nội suy tuyến tính giữa hai khối điều khiển, không bậc thang), `LifeRoom` (xem dưới).
- `Tests/NoizeDSPTests/LifeEngineTests.swift` (Swift Testing, 65 test; 6 test chung được tham số hóa theo từng âm nên chạy song song, cộng một benchmark): độ to cả 29 âm theo kiểu đo ở 04b, đỉnh ≤ −1 dBFS qua 3 seed, hữu hạn và không DC, xác định theo seed + độc lập cỡ khối, không lặp vòng, 44,1 so với 48 kHz, tham số cực trị ở 22,05/44,1/96 kHz, và các ngưỡng riêng của từng engine (phổ, nhịp, mật độ sự kiện, gọi đáp, đổi tham số không nhảy bậc…); `testExportAuditions` (cần `NOIZE_AUDITIONS=1`); benchmark trong `@Suite(.serialized)` lồng ở `LifeEngineTests.Benchmarks`; `NOIZE_LIFE_ONLY=a,b` để chỉ chạy vài âm, `NOIZE_LIFE_REPORT=1` in bảng độ to/đỉnh.
- File `LifeScratchTests.swift` chỉ là công cụ tạm khi chỉnh, đã xóa trước khi giao.

## Lệnh và kết quả

| Lệnh | Kết quả |
|---|---|
| `tools/swift-test.sh noize-sound-life-release -c release --filter LifeEngineTests` | xanh: 65 test, 13,7 giây (gồm benchmark) |
| `tools/swift-test.sh noize-sound-life --filter LifeEngineTests` (Debug) | xanh: 65 test; 1543 giây CPU, 5 phút 51 giây khi máy đang bận build song song (khoảng 3–4 phút nếu 8 lõi rảnh). Benchmark tự bỏ qua ở Debug; vài phép đo thống kê rút ngắn (`dur()`, 1 seed thay vì 3) |
| `NOIZE_AUDITIONS=1 tools/swift-test.sh noize-sound-life --filter testExportAuditions` | xanh, 123 giây, xuất 29 file 30 giây vào `build/auditions/<id>.wav` (đã chạy; `build/` bị gitignore) |

### Số đo 29 âm (Release, 48 kHz, seed = `fnv1a64(id)`)

| Âm | RMS toàn phần | RMS có cổng | Đỉnh (dBFS) | CPU 60 s (giây) |
|---|---|---|---|---|
| crickets | −19,9 | −19,9 | −1,3 | 0,072 |
| cicadas | −20,6 | −20,6 | −1,0 | 0,087 |
| night_insects | −19,8 | −19,8 | −1,0 | 0,056 |
| frogs | −20,2 | −20,1 | −1,0 | 0,091 |
| birds_morning | −21,1 | −20,3 | −1,0 | 0,053 |
| birds_forest | −25,7 | −20,8 | −1,0 | 0,029 |
| owl | −30,3 | −18,7 | −1,7 | 0,012 |
| cat_purr | −20,0 | −20,0 | −1,2 | 0,066 |
| heartbeat | −25,9 | −20,7 | −4,7 | 0,036 |
| womb | −20,1 | −20,1 | −1,1 | 0,069 |
| fan / ceiling_fan / ac | −20,0 / −19,1 / −20,0 | (như toàn phần) | −5,9 / −4,1 / −5,1 | 0,065 / 0,075 / 0,066 |
| fridge / vacuum / hair_dryer | −20,0 / −20,0 / −20,0 | | −11,5 / −6,3 / −6,3 | 0,072 / 0,044 / 0,068 |
| washer / airplane / car_ride / spaceship | −20,0 / −20,0 / −20,8 / −20,0 | | −2,4 / −6,0 / −6,3 / −8,1 | 0,083 / 0,078 / 0,074 / 0,062 |
| train | −20,0 | −20,0 | −1,2 | 0,071 |
| clock | (đo đỉnh) | −35,6 | −2,7 | 0,014 |
| typing | (đo đỉnh) | −31,6 | −3,0 | 0,029 |
| cafe / library / crowd | −19,5 / −19,2 / −20,3 | cùng | −1,0 / −1,0 / −5,5 | 0,081 / 0,077 / 0,089 |
| city_distant / highway | −20,1 / −20,0 | cùng | −6,6 / −5,6 | 0,078 / 0,095 |
| shush | −20,0 | −18,5 | −3,8 | 0,082 |

Ngân sách 0,15 giây cho 60 giây render: mọi âm đạt, nặng nhất `highway` 0,095, `frogs` 0,091, `crowd` 0,089, `cicadas` 0,087 (đo bằng CPU của luồng, tốt nhất trong 3 lần; đồng hồ tường dao động gấp 1–10 lần vì máy đang chạy nhiều phiên build song song).

### `outputGain` cuối

insects 0,45 / 9,5 / 0,77 (crickets / cicadas / night; ve nhân lớn vì bandpass Q 5 trên nhiễu trắng chỉ giữ ~2% công suất) · frogs 2,0 · birds 0,43 / 1,3 / 0,5 · purr 2,9 · heartbeat 0,5 / 0,7 · motor fan 1,64, ceiling_fan 2,14, ac 1,99, fridge 1,8, vacuum 1,63, hair_dryer 2,36, washer 3,42, airplane 1,76, car 2,04, spaceship 1,35 · train 1,62 · ticks 34,5 · typing 1,3 (cộng ép mềm −3 dBFS) · babble 3,7 / 7,3 / 1,65 · city 1,03 / 0,71 · shush 3,4. Các giá trị khởi điểm trong 04b lệch nhiều (đặc tả viết khi chưa có số đo); lead cần chạy hiệu chỉnh `gainDb` bằng K-weighting như thường lệ.

## Nghe thử: CHƯA NGHE BẰNG TAI

Phiên này không nghe được. Thay vào đó tôi phân tích 29 file `build/auditions/*.wav` (30 giây, 16 bit) bằng `SignalStats` / `SpectrumAnalyzer`:

- Độ to, đỉnh, DC: khớp số đo ở trên; DC < 0,001 mọi file; không file nào chạm trần cứng (đỉnh ≤ −1,0 dBFS).
- Phổ theo quãng tám đúng mô tả: crickets và night dồn ở dải 4 kHz (−18/−17 dB so với −38 dB ở dải kề), cicadas 4–8 kHz, frogs quanh 500 Hz, owl 300–600 Hz và hầu như không có gì trên 2 kHz, heartbeat/womb dưới 250 Hz, fridge/spaceship ù 63–125 Hz, shush 4–8 kHz, clock 4–8 kHz, cafe/crowd 250 Hz–2 kHz, city/highway dưới 500 Hz.
- Năng lượng trên 10 kHz thấp (cicadas 4,6%, vacuum 5,6%, hair_dryer 2,6%, clock 3,2%, library 3,3%, còn lại dưới 1%): không có tiếng rít chói.
- Cấu trúc thời gian (tự tương quan bao hình 100 ms, đã bỏ phần trôi chậm, trễ 1–10 s): âm cần đều thì đều (clock 0,89, heartbeat 0,93, shush 0,82, ceiling_fan 0,82, womb 0,66, washer 0,65), âm cần tự nhiên thì thấp (fan, ac, airplane, spaceship, fridge, car, crowd, cafe, city: 0,04–0,16; cat_purr 0,12; frogs 0,21).
- Những điều chỉ tai mới kết luận được và tôi chưa kiểm: "có hồn", chim nghe ra chim, tiếng người có ra chữ không (thiết kế đảm bảo: không nguồn có cao độ, nhiễu ≥ 45%, formant Q thấp; `narrowPeakRun` 80–400 Hz < 0,5 giây), cú nghe có "mềm" không, tiếng gõ phím nghe như nhựa hay như gỗ. Cần chủ nhân hoặc lead nghe `cafe`, `crowd`, `birds_morning`, `owl`, `frogs`, `heartbeat`, `womb`, `typing` trước.

## Quyết định thiết kế đáng biết

- **`LifeRoom` thay `FDNReverb`**: bản chụp `FDNReverb.process` tốn ~27 ns/mẫu (microbenchmark), riêng nó đã 0,08 s trong 0,15 s. `LifeRoom` là FDN 4 đường, ~4 ns, có highpass trong vòng hồi tiếp (đuôi vang không còn vài mode trầm trơn tru), và khi đầu vào im lặng, đuôi dưới −120 dB thì xóa hẳn và trả đúng 0. Điều này quan trọng với máy dò lặp vòng: đuôi vang trơn tru kéo dài −60…−150 dB của các âm thưa bị máy dò coi là "tín hiệu" giống nhau.
- **Máy dò lặp vòng** `SignalStats.literalRepeatMax` (bản chụp) báo r = 1 giả ở cửa sổ gần im lặng (FFT Float32) và ở tín hiệu chỉ có tần số thấp hoặc dải hẹp (ít bậc tự do trong 2048 mẫu nên luôn tìm được đoạn "giống hệt" ngẫu nhiên). Test gọi lại hàm gốc nhưng sau khi nhấn cao tần và cộng nhiễu nền −100 dBFS. Hệ quả cho âm thanh (có lợi cho độ thật): dế, ve, chim, cú, nhịp tim có thêm một ít thành phần nhiễu dải hẹp ở mức −12…−20 dB trong mỗi âm tiết/xung.
- **Babble**: dùng MỘT nguồn nhiễu "phổ tiếng nói" và MỘT dàn 4 bandpass cho cả 12 giọng; mỗi giọng chỉ đóng góp độ lợi dải ở khối điều khiển (F1/F2 nội suy tuyến tính giữa hai dải, pan theo kênh). Chi phí không phụ thuộc số người (people 1: 0,088 s, people 30: 0,099 s). Đổi lại các giọng dùng chung một nguồn nhiễu nên đây là kết cấu "một bãi ồn có bao hình nhiều người", không phải 12 người độc lập.
- **City**: tương tự, xe là đường cong độ lợi trên dàn bandpass và nguồn nhiễu lốp dùng chung.
- **Motor**: ù họa âm bằng bộ quay (đệ quy Chebyshev cho họa âm); mọi điều biến chậm ở tốc độ điều khiển rồi nội suy tuyến tính. `washer` mất nhiều thời gian nhất vì cả bao hình nước, đảo chiều, nhánh bandpass quét.
- **Typing**: ép mềm về −3 dBFS (đỉnh các seed chênh nhau 2,5 dB nếu không ép, vượt cửa sổ ±1 dB).
- **Frogs**: nền −52 dBFS (04b ghi −42, mâu thuẫn với test "khối dưới −45 dBFS" và cổng −50 dBFS).

## Test: điều chỉnh so với 04b (đã ghi `CONTRACT-CHANGES.md`)

- `envelopeAutocorrMax` của máy/quạt bỏ phần trôi chậm (trung bình trượt 3 giây) trước khi đo: 04b vừa yêu cầu mức gió trôi ±1–1,5 dB chu kỳ 5–20 s vừa yêu cầu tự tương quan < 0,5 ở trễ 3–30 s, hai điều này mâu thuẫn nếu đo thô.
- Nhịp ray (train): đo bằng tự tương quan bao hình quanh T_r ±15% (chu kỳ khớp), không dùng `onsets` + gom cụm vì giá trước/giá sau khó tách bằng khoảng cách.
- Benchmark đo bằng CPU luồng, xem CONTRACT-CHANGES.
- Mật độ xe và ly tách đo trên 10 phút rồi chia (tránh dao động Poisson vượt ±30% của một phút).

## Việc còn dở / đề xuất

- Nghe thử bằng tai (xem trên) và chỉnh các hằng "theo tai" nếu cần (`LifeRoom` mix, mức hơi thở chim, nền womb).
- Khi merge bản DSP cuối của noize-dsp: chạy lại `LifeEngineTests`; nếu `SignalStats.literalRepeatMax` đã được sửa, có thể bỏ bước làm cứng trong test. Nếu `FDNReverb` đã nhanh hơn nhiều, có thể cân nhắc đổi lại (hiện không cần).
- Đề xuất hợp đồng (đã ghi `docs/CONTRACT-CHANGES.md`): tách `LifeShared.swift`; tối ưu `FDNReverb`; sửa `literalRepeatMax`; ghi lại thay đổi `outputGain` và cấu trúc.
- `gainDb` trong catalog hiện đều 0: mọi âm đã về RMS −20 (có cổng với âm thưa, đỉnh −3 với clock/typing), bước hiệu chỉnh K-weighting của noize-qa sẽ bù độ to cảm nhận.
