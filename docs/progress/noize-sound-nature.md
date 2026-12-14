# noize-sound-nature

Thẻ W2-NATURE, nhánh `wave2/noize-sound-nature`. Chưa commit (theo luật thẻ).

## Đã làm

Viết lại thân 9 engine trong `Packages/NoizeKit/Sources/NoizeDSP/Engines/` theo `docs/04a-AM-THIEN-NHIEN.md`, giữ tên kiểu và `init(config:)`, không đụng GeneratorFactory, Contracts/, Resources/, Primitives/, Analysis/, Chain/.

| Engine | Âm | Ghi chú chính |
|---|---|---|
| NoiseEngine | white, pink, brown, grey, blue, violet, green, deep, soft | Hai chuỗi A/B chạy chung một làn SIMD2, mid/side theo `stereoWidth` |
| RainEngine | light, heavy, tin_roof, window, leaves, tent | Giọt, bọt, tin mode, gõ kính, vệt nước, lá, vải lều trên làn SIMD8 |
| ThunderEngine | thunder_distant | Pool 5 tiếng sấm, rumble + boom |
| WaterEngine | stream, waterfall, fountain | Bọt Minnaert, bắn nước, ầm, vòi, giọt rơi |
| WavesEngine | ocean_waves, lake_lapping, distant_surf | Dâng, vỡ, rút, sỏi, vỗ bờ/thân thuyền, bọt hồ |
| DripsEngine | cave_drips, after_rain | Nguồn giọt gần đều (CV 0,08–0,25), FDN theo `space` |
| UnderwaterEngine | underwater, aquarium | Chuỗi bọt trầm; hum 50 Hz, bơm, sủi, lọc, bọt to |
| WindEngine | wind_soft, wind_strong, wind_forest, wind_mountain | Lõi gió theo đường cơn giật, rít, đập, xào xạc lá |
| FireEngine | campfire, fireplace | Phừng phực, xì, cụm tách Poisson, nổ, xèo |

Test: `Packages/NoizeKit/Tests/NoizeDSPTests/NatureEngineTests.swift` (Swift Testing). Suite `NatureEngineTests` gồm:
- Test chung cho 32 âm: mức −20 dBFS, đỉnh ≤ −1 dBFS, không NaN, DC; xác định theo seed và không phụ thuộc cỡ khối (512 so với 333, lệch < 1e-6); reset; không lặp trong 120 s; đổi tham số không bụp; ở 44,1 kHz mức lệch ≤ 1,5 dB so với 48 kHz (gió đo 240 s vì cơn giật trôi chậm).
- Test riêng §8 của từng engine (suite con `Noise`, `Rain`, `Thunder`, `Water`, `Waves`, `Drips`, `Underwater`, `Wind`, `Fire`), và `LevelRange`: mỗi tham số có nhãn đặt ở min/max vẫn nằm trong −28…−14 dBFS.
- `Benchmark` (`@Suite(.serialized)`, ContinuousClock, lấy lần nhanh nhất trong 3 lần render 60 s).
- `Calibration`: `testPrintCalibration` (chỉ chạy khi `NOIZE_PRINT_CALIBRATION=1`, lọc bằng `NOIZE_IDS`), `testExportAuditions` (chỉ chạy khi `NOIZE_AUDITIONS=1`).

Mọi engine có `debugEventCount`, `debugSmoothed` và cờ `debugLayers` (tắt từng lớp để đo; voice của lớp bị tắt vẫn giữ slot nên các lớp khác render y hệt).

## Lệnh kiểm tra và kết quả

Mọi lần chạy dưới đây đều trên DSP nền bản cuối (commit `24573a0 update DSP foundation to final noize-dsp`, vào nhánh lúc 08:55 ngày 14/12). Engine chỉ dùng init có `sampleRate:`; vài chỗ khởi tạo tạm bằng 48 kHz trong khai báo trường đều được thay bằng init có `sampleRate` thật trước khi dùng.

Máy đang rất tải trong lúc đo (load average 50–110, do nhiều phiên khác cùng build).

- `tools/swift-test.sh noize-sound-nature-release -c release --filter NatureEngineTests`: 50 test, 13 suite, khoảng 380 ca (tính cả ca theo tham số). Mọi test chức năng đều đạt. Ở lần chạy chung, benchmark grey (0,069 s) và green (0,051 s) trượt vì thread bị hệ điều hành tạm dừng: CPU time chỉ 0,040 và 0,035 s.
- `tools/swift-test.sh noize-sound-nature-release -c release --filter NatureEngineTests.Benchmark` (chạy riêng, lấy lần nhanh nhất trong 5 lần render 60 s stereo): **cả 32 âm đạt**.
  - Noise (giới hạn 0,05 s): white 0,0056 · pink 0,0209 · brown 0,0155 · grey 0,0379 · blue 0,0309 · violet 0,0073 · green 0,0381 · deep 0,0256 · soft 0,0239.
  - Còn lại (giới hạn 0,15 s): rain light 0,052 · heavy 0,113 · tin 0,101 · window 0,090 · leaves 0,065 · tent 0,103 · thunder 0,031 · stream 0,072 · waterfall 0,145 · fountain 0,132 · ocean 0,119 · lake 0,064 · distant_surf 0,125 · cave 0,075 · after_rain 0,077 · underwater 0,040 · aquarium 0,084 · wind 0,048/0,066/0,074/0,063 · campfire 0,054 · fireplace 0,086.
  - Waterfall (CPU 0,130 s) và fountain sát giới hạn khi máy tải nặng; lúc máy nhẹ hơn chúng đo được 0,112 và 0,099.
- `tools/swift-test.sh noize-sound-nature --filter NatureEngineTests` (debug): lead dừng giữa chừng vì quá tải CPU; dùng kết quả Release.
- Không có cảnh báo biên dịch mới trong các file của tôi.

Mức đo (RMS 60 s sau 2 s đầu; sóng 120 s; âm thưa dùng active RMS): cả 32 âm nằm trong −20 ± 1,5 dBFS (âm thưa ± 2), đỉnh ≤ −1 dBFS, DC < 0,005.

## Lệch so với 04a (có lý do)

Mức trộn:
- Mức từng lớp trong 04a giả định nguồn ồn có RMS 1, còn primitive cho RMS khoảng 0,1. Mỗi engine có hằng `mix`/`gain` hiệu chỉnh bằng đo, để lớp cân nhau và tổng ra −20 dBFS. Tỉ lệ đã đo nằm trong comment từng engine.
- Rain: tiếng mưa nền "thở" ±1 dB theo `breath`. 04a không có bước này; thêm để biên độ RMS 5 s đạt khoảng 1–6 dB của §8.
- Rain: thêm bù mức theo `intensity` quanh giá trị catalog (5–9,7 dB mỗi đơn vị tùy biến thể). Theo công thức gốc, intensity 0 → 1 tăng 13–19 dB, vượt cả §8 (5–12 dB) lẫn khung −28…−14 dBFS.
- Rain heavy: tiếng thịch đổi cực tính luân phiên. Sine tắt dần bắt đầu ở pha 0 có trung bình dương, cộng dồn thành DC 0,018.
- Waves: bù 3 dB mỗi đơn vị `size` quanh giá trị catalog. Không bù thì ocean ở size 0 dưới −28, lake ở size 1 trên −14.
- Waves: jitter chu kỳ ±30% (để CV ≥ 0,15).
- Drips: bù −3,5 dB mỗi thập phân `rate` và −2 dB mỗi đơn vị `space`. Jitter nguồn ±20% (±15% chỉ cho CV 0,087, sát ngưỡng 0,08). Tiếng "tinh" làm bằng sine.
- Drips after_rain: nền mưa phùn 0,16 thay vì 0,06, vì giọt thưa làm mức hoạt động không đủ −20.
- Wind: cơn giật được kéo giãn quanh mức nền của `strength`: mức = b·((0,3 + 0,7g)/b)^depth, chặn ở 3b, với depth 2–3 tùy biến thể. Công thức gốc chỉ cho độ lệch chuẩn đường bao 200 ms bằng 1/3 đến 1/2 khoảng §8. Mức trung bình vẫn theo `strength` nên strength 0 vẫn có gió.
- Wind: hệ số xào xạc `rustleBoost` 2,0 (để centroid của forest vào 1,5–5 kHz).
- Fire: tiếng xì 0,55 (04a ghi 0,06); hệ số tách 1,14, nổ 0,31, xèo 4. Cân lại sau khi đổi thang ồn, để crest ≤ 18 dB và centroid nằm trong khoảng §8.
- Underwater aquarium: hum giảm một nửa, bơm 0,1 thay vì 0,05. Với số gốc, vạch 50 Hz cao hơn vùng 40–60 Hz 26 dB (§8 đòi 6–20).
- Water stream: bọt 0,80. Độ lệch chuẩn đường bao 20 ms gốc là 1,4 dB, §8 đòi ≥ 1,5.
- Thunder: pool 5 tiếng sấm.

Cấu trúc (không đổi cách nghe):
- Voice sống trong attack + 1,2·T60. Khi đầy, cướp voice sắp hết nhất.
- Ồn trong làn voice là LCG riêng từng làn. Ồn stereo lấy hai số đều mỗi mẫu.
- Bọt trầm ở deep: LP 2 kHz thay bằng hệ số.
- Lịch sự kiện dùng `PoissonClock.nextIntervalSamples()` thay cho `tick()` mỗi mẫu.
- Các lớp tone dùng chung pool.
- Fire: voice kết thúc đúng mẫu đường bao về 0, không đợi hết lần gọi. Trước đó output lệch tới 0,002 khi đổi cỡ khối.

Test:
- Không lặp (Test chung 5): ngưỡng max(0,2; mức ngẫu nhiên + 0,05). Mức ngẫu nhiên là cùng đoạn dò đó tìm trong một bản render độc lập (seed 43). Với âm dải hẹp (brown, deep, underwater, lake, distant_surf), mức ngẫu nhiên đã khoảng 0,2. Âm bị lặp thật vẫn cho r gần 1.
- Không huýt (water): `narrowPeakRun` < 0,1 s. Hàm dùng hop 4096 (85 ms mỗi khung), nên 80 ms của 04a không đo được chính xác.
- Deep: đếm chuỗi bọt trong 180 s rồi quy ra 60 s. Riêng sai số Poisson của 60 s đã khoảng 13%, dễ chạm 20%.
- Forest: tương quan đường bao lõi với 3–9 kHz đo ở trễ 0,2 s và 0,4 s, lấy giá trị lớn hơn. Cửa sổ 200 ms không cho trễ đúng 0,3 s.

## Nghe thử

`NOIZE_AUDITIONS=1 tools/swift-test.sh noize-sound-nature-release -c release --filter testExportAuditions` → 32 file `build/auditions/<id>.wav` (30 s, 48 kHz, stereo 16 bit). Dùng bản release vì cho ra cùng mẫu với debug (xác định theo seed) mà nhanh hơn.

**Chưa ai nghe bằng tai.** Tôi chỉ phân tích bằng script trên 28 s (bỏ 2 s đầu):
- Không file nào bị clip; đỉnh cao nhất −1,01 dBFS (đúng trần SoftClip).
- RMS từ −21,6 đến −19,3 dBFS (đoạn 28 s nên lệch hơn số đo 60 s). Thunder −23,6 (active −21,5); trong 30 s có những đoạn im, đúng như thiết kế.
- DC ≤ 0,0054 (distant_surf). Với đoạn ngắn, phần trầm làm DC dao động; trên 60 s thì dưới 0,005.
- Tương quan L/R từ 0,0 đến 0,63, không âm nào bị lệch hẳn một bên.
- Phân tích bản nghe thử phát hiện một lỗi: rain heavy ra −2,5 dBFS sau lần đổi cực tính tiếng thịch (đường bao làn là min(ramp, decay), peak âm làm ramp chạy về −∞). Đã sửa bằng cách đặt dấu vào gain pan và xuất lại file; rain heavy giờ −19,7.

Lead nên nghe trước:
- after_rain: giọt thưa, crest khoảng 24 dB, trần mềm hoạt động nhiều.
- Gió (độ giật đã kéo giãn).
- rain_tin_roof: độ ngân của mái tôn.
- aquarium: hum và bơm.
- campfire và fireplace.

## Việc dở

- Chưa nghe bằng tai (xem trên).
- Helper SIMD đang chép trong 4–5 file engine; chờ lead quyết có đưa vào Primitives không (đề xuất bên dưới).
- Test của noize-dsp trong snapshot Primitives/Analysis không thuộc thẻ này, tôi không chạy và không sửa.

## Đề xuất hợp đồng

Đã ghi 7 dòng vào `docs/CONTRACT-CHANGES.md`:
1. Đưa bộ voice SIMD8 và ồn/lọc stereo vào Primitives.
2. Thêm `SignalStats.maxRepeatCorrelation` vào Analysis.
3. Ngưỡng không lặp theo mức ngẫu nhiên.
4. 04a ghi mức lớp là tính trên nguồn RMS 1.
5. 04a cho phép bù mức theo tham số (rain intensity, waves size, drips rate/space).
6. Hop của `narrowPeakRun` so với quy tắc 80 ms.
7. Q của tiếng "óc" thân thuyền ở lake.

(Đề xuất giữ `BrownNoise(seed:sampleRate:)` và `FDNReverb.reset()` đã bỏ: DSP bản cuối có sẵn hai API này.)

## Vấn đề cần lead

- Benchmark nhạy với tải máy: waterfall và fountain còn ít dư địa khi máy bận. Nếu cần chắc hơn, có thể tối ưu tiếp hai engine này (chưa làm).
