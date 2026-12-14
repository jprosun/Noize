# Đợt 6 · nhóm PRUNE: gỡ code chết của ba âm đã bỏ

Nhánh `wave6/prune` (từ `main` a9e8736). Spec: `docs/12-GOP-Y-DOT-6.md` mục 3 "PRUNE". Ba âm `fountain` (Đài phun nước), `lake_lapping` (Sóng hồ), `distant_surf` (Biển xa) đã được lead gỡ khỏi catalog (sounds, scenes) và `recordings.json`; nhóm này gỡ phần code engine không còn ai gọi. Không đổi `App/`, `scenes.json`, `Contracts/`, bản thu, code chuông, mưa, giọt nhỏ (`DripsEngine`, `AfterRainEngine`).

## Đã gỡ

| File | Trước → sau (dòng) | Gỡ gì |
|---|---|---|
| `NoizeDSP/Engines/FountainEngine.swift` | 215 → xóa | cả engine fountain (do `WaterEngine` giao lại cho variant `fountain`) |
| `NoizeDSP/Engines/LakeEngine.swift` | 346 → xóa | cả engine lake (do `WavesEngine` giao lại cho variant `lake`) |
| `NoizeDSP/Engines/WaterEngine.swift` | 1007 → 761 | variant `fountain` (enum, hệ số gain, bubbleRateFactor, splashLevel, mix); tia xì (`jet`, `jetBP`, `jetWalk`, `jetGain`); giọt rơi (`dropletClock`, `dropletDue`, `droplets: BurstBank`, `triggerDroplet`); các struct chỉ giọt dùng (`BurstLanes`, `BurstTrigger`, `BurstBank`, `bandpass`, `StereoBiquad.setBandpass`); móc `algo: AlgoDelegate?` và 4 đường chuyển giao; bit debug 16, 32 (`debugLayers` mặc định 63 → 15) |
| `NoizeDSP/Engines/WavesEngine.swift` | 1123 → 839 | enum `Variant` (ocean, lake, distantSurf) thay bằng ba hằng của ocean (`gain` 2,55; `referenceSize` 0,7; `levels`); nhánh lake trong `startWave`, `updateWave`, `updateControl`, `renderSegment`; `slap()`, `bubble()`; `Wave` bớt 4 trường lake; `bubbles: ToneBank` cùng `ToneLanes`, `ToneTrigger`, `ToneBank`; `alpha` của `bandpass`; móc `algo`; bit debug 32, 64 (`debugLayers` mặc định 127 → 31) |
| `NoizeCore/Resources/catalog.json` | −3 dòng | `engines.water.variants`: bỏ `fountain`; `engines.waves.variants`: bỏ `lake`, `distant_surf` (chỉ hai danh sách này) |
| `NoizeDSP/Engines/AlgoKit.swift` | 230 → 231 | chỉ sửa chú thích đầu file (xem mục "Giữ lại") |
| `Tests/NoizeToolsTests/WaterHissReport.swift` | −4 dòng ròng | bỏ `fountain`, `lake_lapping`, `distant_surf` khỏi `waterIDs` (10 → 7 âm), bỏ hai ca đo từng lớp và hai nhánh `FountainEngine`/`LakeEngine`, sửa ví dụ `NOIZE_WATER_ONLY` |
| `Tests/NoizeDSPTests/NatureEngineTests.swift` | −1 dòng ròng | bỏ lớp jet, droplets (water) và slap, bubbles (waves) khỏi danh sách lớp của bản in hiệu chỉnh; sửa một chú thích |
| `docs/04a-AM-THIEN-NHIEN.md` | | mục 4 (Water) và 5 (Waves): bỏ fountain, lake, distant_surf khỏi bảng âm, mô tả nghe, sơ đồ, tham số, thuật toán, bộ nhớ, ngưỡng test; thêm ghi chú "Đã gỡ ở đợt 6"; bảng đầu file: Water 3 → 2 âm, Waves 3 → 1 âm |
| `docs/10-BAN-THU.md` | | bảng ánh xạ: `ocean_waves` không còn đi chung với `distant_surf` |

Tổng code engine gỡ khỏi `Sources`: 1091 dòng ròng (215 + 346 + 246 + 284).

## Giữ lại, và lý do

- **Ba lần rút `seeder.next()` trong `WaterEngine.State.init`** (trước kia là `jet`, `jetWalk`, `dropletClock`). Gỡ hẳn thì `bubbleClock` và `rng` nhận seed khác, `stream` và `waterfall` đổi âm. Giờ rút xong bỏ đi (`_ = seeder.next()`), có chú thích tại chỗ. Thứ tự: ... `surgeWalk`, (bỏ), (bỏ), `bubbleClock`, (bỏ), `rng`.
- **`WavesEngine`**: không có lần rút seed nào dành riêng cho lake (`waveRng`, `gravelClock`, `gravelRng`, `floor` đều của ocean). `waveRng` chỉ bị lake tiêu thêm trong `startWave`, `slap`, `bubble`, các nhánh đó đã gỡ, ocean không đi qua. 4 nhóm làn của `hits` (sỏi) giữ nguyên.
- **`WaterEngine`**: 48 làn bọt của waterfall (`bubbleGroups`) giữ nguyên; `ToneBank`, `LaneBook`, `envelope`, `Pending` (bọt chuỗi) vẫn là của stream, waterfall.
- **`AlgoKit.swift`: không có gì chỉ fountain/lake dùng.** Mọi thành phần Fountain/Lake từng gọi (`Clock`, `Noise2`, `Pink2`, `Biquad2`, `OnePole2`, `Ramp`, `controlSmoother`, `db`, `clamp`, `control`, `AlgoDelegate`) vẫn còn engine khác dùng: `AfterRainEngine`, `RainSurfaceEngine`, `UnderwaterEngine`, `BabbleEngine`, `CicadaEngine`. `Noise2` còn vì `Brown2` (dưới nước) dựng trên nó. Nên chỉ sửa chú thích đầu file (bỏ "fountain", "sóng hồ" khỏi danh sách engine). `AlgoDelegate` còn dùng ở `DripsEngine`, `RainEngine`, `InsectsEngine`.
- Có vài thành viên `AlgoKit` không ai gọi từ trước đợt này, và Fountain/Lake cũng không gọi: `Noise2.mono()`, `AlgoKit.total`, `Biquad2.setHighpass`, `Biquad2.clear()`, `OnePole2.clear()`. Ngoài phạm vi PRUNE nên để nguyên; lead muốn thì dọn riêng.
- `Packages/NoizeKit/Sources/NoizeAudio/Resources/Recordings/CREDITS.md` dòng 88, 89 còn ghi `distant_surf (nền)` ở cột âm dùng của `ocean-gentle.mp3`, `ocean-waves.mp3`. Thuộc thư mục bản thu nên PRUNE không sửa; lead dọn khi gộp (spec mục 4: "CREDITS.md: lead gộp").
- Các log lịch sử (`docs/progress/noize-w5-*.md`, `noize-sound-*.md`, `docs/11-GOP-Y-DOT-5.md`, `docs/CONTRACT-CHANGES.md`) còn nhắc ba âm này: đó là nhật ký đợt trước, để nguyên.

## Fingerprint (bit-exact)

Lệnh (trước khi sửa, rồi sau khi sửa, cùng máy, cùng scratch):

```bash
NOIZE_FINGERPRINT=1 tools/swift-test.sh w6-prune-release -c release --filter NoizeToolsTests.SoundFingerprint
```

Lấy các dòng `fp …`, sắp xếp, `diff`. Kết quả: **131 dòng, diff rỗng**, cả hai nhánh thuật toán và bản thu của mọi âm trong catalog. Ba âm của engine bị sửa:

```
fp stream algorithmic       ee741865df33befe
fp waterfall algorithmic    d86dd76ae8283730
fp ocean_waves algorithmic  af38be2ecb5fb1c9
```

Phạm vi phép đo: 20 s mỗi âm, 48 kHz, khối 512, seed `LayerSeed.make(soundID, slot 0)`, tham số catalog và một lần đổi tham số đầu tiên của âm ở giây 10. Không đo thêm seed, tần số lấy mẫu hay khối khác (code gỡ chỉ là nhánh `if variant == ...`, không đổi phép tính nào còn lại).

## Biên dịch, test

- Cảnh báo biên dịch: 0 trước, 0 sau (Release, build mới đầy đủ ở baseline, build tăng dần sau khi sửa gồm cả test target).
- Full suite Release (`tools/swift-test.sh w6-prune-release -c release`, một lần): **xanh**, 4 lượt chạy (NoizeAudio, NoizeCore, NoizeDSP, NoizeTools) 43 + 279 + 120 + 90 = 532 test, 0 lỗi.
- Sau lượt full suite mình sửa thêm đúng một chỗ trong `NatureEngineTests.swift` (danh sách lớp của bản in hiệu chỉnh, test có cổng env, không chạy mặc định). Đã build lại cây cuối ở Release: 0 cảnh báo, và chạy lại fingerprint trên cây cuối: vẫn diff rỗng.

## Chưa chắc / cần lead biết

- Không có thay đổi nghe được: mọi âm còn lại giống từng bit; chủ nhân không cần nghe thử gì cho nhóm này.
- `catalog.json`: sound nào dùng `engine: water`/`waves` đều là `stream`, `waterfall`, `ocean_waves` (xác nhận bằng script đọc JSON), nên bỏ variant khỏi danh sách không làm kiểm catalog nào hỏng.
