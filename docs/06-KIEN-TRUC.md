# Noize · Kiến trúc

App SwiftUI dùng một Swift Package nội bộ tên `NoizeKit`, chia ba module. `NoizeDSP` tạo âm theo thời gian thực, `NoizeAudio` phát qua AVAudioEngine, `NoizeCore` giữ dữ liệu và logic phiên. App chỉ làm giao diện và nối các module qua `AppModel`.

## Phụ thuộc giữa các module

```
App (SwiftUI, AppModel) ──► NoizeAudio ──► NoizeDSP
        │                       └────────► NoizeCore
        └──────────────────────────────► NoizeCore
```

- `NoizeDSP`: chỉ `Foundation`, `Accelerate` và target C nhỏ `CNoizeAtomics` (hàm nguyên tử cho hàng đợi không khóa). Không biết gì về AVFoundation, SwiftUI hay catalog.
- `NoizeCore`: chỉ `Foundation`. Model, đọc catalog, lưu trữ, máy trạng thái của phiên.
- `NoizeAudio`: `AVFoundation`, `MediaPlayer`, `NoizeDSP`, `NoizeCore`. Code chỉ có trên iOS (AVAudioSession, MPNowPlayingInfoCenter) bọc trong `#if os(iOS)` để `swift test` chạy được trên macOS.
- `App`: SwiftUI, UIKit khi cần (rung, giữ màn hình sáng, chọn file). Chỉ `AppModel` được gọi `NoizeAudio`; view không gọi thẳng engine.

## Cây thư mục và chủ sở hữu

Mỗi thư mục có đúng một agent chủ. Agent chỉ tạo và sửa file trong thư mục mình sở hữu. File của lead là hợp đồng: agent khác chỉ đọc.

```
Noize/
├── CLAUDE.md, README.md, project.yml           lead
├── App/
│   ├── NoizeApp.swift, AppModel.swift           lead (Đợt 0 dựng khung, Đợt 3 nối thật)
│   ├── Assets.xcassets/                          lead (AppIcon, AccentColor, LaunchBackground, NowPlayingArtwork)
│   ├── DesignSystem/                             noize-ui-system
│   ├── Shell/                                    noize-ui-system (RootView, thanh tab nổi, mini player, toast)
│   ├── Preview/                                  noize-ui-system (dữ liệu mẫu cho Preview)
│   ├── Features/Listen/                          noize-ui-listen (tab Nghe)
│   ├── Features/SleepScreen/                     noize-ui-listen
│   ├── Features/Saved/                           noize-ui-listen (tab Đã lưu)
│   ├── Features/Library/                         noize-ui-library (tab Âm thanh)
│   ├── Features/Mixer/                           noize-ui-library (khay trộn, bảng chỉnh lớp)
│   ├── Features/Frequency/                       noize-ui-library (tab Tần số)
│   ├── Features/Sessions/                        noize-ui-sessions (tab Phiên)
│   ├── Features/Settings/                        noize-ui-sessions
│   └── Features/Onboarding/                      noize-ui-sessions
├── UITests/                                      noize-qa
├── Packages/NoizeKit/
│   ├── Package.swift                             lead
│   ├── Sources/CNoizeAtomics/                    lead (header C: load acquire, store release, fence)
│   ├── Sources/NoizeDSP/
│   │   ├── Contracts/                            lead (GeneratorContracts.swift, GeneratorFactory.swift)
│   │   ├── Primitives/                           noize-dsp
│   │   ├── Chain/                                noize-dsp (LayerChain, SharedEngineState, EventQueue)
│   │   ├── Analysis/                             noize-dsp (FFT, RMS, độ dốc phổ)
│   │   └── Engines/                              3 agent âm, mỗi engine một file (bảng bên dưới); BellVoice.swift của noize-sound-tonal
│   ├── Sources/NoizeCore/
│   │   ├── Contracts/                            lead (Models.swift, Sessions.swift, Store.swift)
│   │   ├── Catalog/, Persistence/, Sessions/     noize-core
│   │   └── Resources/                            lead (catalog.json, scenes.json)
│   ├── Sources/NoizeAudio/
│   │   ├── Contracts/                            lead (AudioContracts.swift, MockAudioEngine.swift)
│   │   └── Engine/                               noize-engine
│   └── Tests/
│       ├── NoizeDSPTests/                        noize-dsp; mỗi agent âm một file test riêng
│       ├── NoizeCoreTests/                       noize-core
│       ├── NoizeAudioTests/                      noize-engine
│       └── NoizeToolsTests/                      noize-qa (hiệu chỉnh độ to, xuất file nghe thử)
├── scripts/                                      noize-qa
├── docs/                                         lead; agent ghi tiến độ vào docs/progress/<agent>.md
└── design/                                       lead (mockup, icon gốc)
```

Engine thuộc agent nào:

| Agent | File trong `Sources/NoizeDSP/Engines/` |
|---|---|
| noize-sound-nature | NoiseEngine, RainEngine, ThunderEngine, WaterEngine, WavesEngine, DripsEngine, UnderwaterEngine, WindEngine, FireEngine |
| noize-sound-life | InsectsEngine, FrogsEngine, BirdsEngine, PurrEngine, HeartbeatEngine, MotorEngine, TrainEngine, TicksEngine, TypingEngine, BabbleEngine, CityEngine, ShushEngine |
| noize-sound-tonal | BellEngine, ChimesEngine, DroneEngine, PluckEngine, ToneEngine |

Đợt 0 lead tạo sẵn 26 file engine dạng "stub" (phát im lặng) và `GeneratorFactory` gọi tới chúng. Agent âm chỉ thay ruột file của mình, không đụng `GeneratorFactory`.

## Các luồng (thread)

| Luồng | Ai chạy | Được làm gì |
|---|---|---|
| Main actor | SwiftUI, `AppModel`, phương thức của `AudioEngineControlling` | Cập nhật state, gọi engine, đọc ghi file nhỏ |
| Luồng render âm thanh | Khối render của `AVAudioSourceNode` | Chỉ tính mẫu âm. Tuân thủ luật thời gian thực bên dưới |
| Hàng đợi điều khiển `noize.engine.control` | NoizeAudio | Dựng hoặc gỡ node, khởi động lại engine, nạp file âm nhập |
| Luồng tap phổ | `installTap` | FFT 2048 mẫu bằng vDSP, gom 64 dải, đẩy về main ở 30 Hz |

### Luật thời gian thực trong khối render

1. Không cấp phát bộ nhớ: không tạo `Array`, `String`, `Dictionary`, closure mới; không `append`.
2. Không khóa (`NSLock`, `DispatchQueue.sync`, semaphore), không `print`, không gọi Objective-C, không đọc ghi file.
3. Bộ đệm dùng `UnsafeMutablePointer<Float>` cấp phát sẵn lúc khởi tạo, cỡ tối đa 4096 khung.
4. Tham số: luồng chính ghi giá trị đích vào ô `Float` cấp phát sẵn; luồng render đọc rồi làm mượt bằng bộ lọc một cực khoảng 20 ms. Ghi đọc `Float` 32 bit căn lề là nguyên tử trên arm64; nhóm nhiều giá trị cần nhất quán (trạng thái fade) dùng seqlock.
5. Sự kiện một lần (gõ chuông, âm báo, nghe thử) đi qua hàng đợi vòng một ghi một đọc (SPSC) cấp phát sẵn 64 ô.
6. Khối render bắt `unowned(unsafe)` tới `LayerChain` để tránh đếm tham chiếu.
7. Chống số denormal: cộng 1e-20 vào đường hồi tiếp của bộ lọc, hoặc đặt cờ flush-to-zero.
8. Mọi bộ tạo âm phải xác định theo `seed`: cùng seed, cùng tham số thì ra cùng chuỗi mẫu (để test).

## Đồ thị âm thanh

```
LayerNode 1…8 (AVAudioSourceNode, stereo) ─┐
PreviewNode (AVAudioSourceNode)            ├─► layerMixer (AVAudioMixerNode)
                                           │        │
                                           │        ▼
                                           │   masterEQ (AVAudioUnitEQ, 16 dải)
                                           │        ▼
                                           │   notchEQ (AVAudioUnitEQ, 1 dải, Bản 2)
                                           │        ▼
                                           │   limiter (AVAudioUnitEffect, Apple PeakLimiter)
                                           │        ▼
BellNode (AVAudioSourceNode) ──────────────┴─► engine.mainMixerNode ─► outputNode
```

- Định dạng: stereo, Float32, không xen kẽ, tần số lấy mẫu theo phần cứng (thường 48 000 Hz).
- Mỗi `LayerNode` gọi `LayerChain.render`. `LayerChain` bọc một `SoundGenerator` và lo: cắt trầm, cắt chói riêng lớp; âm lượng, pan, tắt tiếng có làm mượt; độ "sống"; hệ số hiệu chỉnh độ to `gainDb`; fade tổng dùng chung.
- Fade tổng (to dần khi bắt đầu, nhỏ dần cuối hẹn giờ, nhỏ dần khi dừng) tính theo đồng hồ mẫu `AudioTimeStamp.mSampleTime` nên đúng tới từng mẫu kể cả khi khóa máy. Mọi lớp đọc chung một `SharedEngineState`.
- `BellNode` đi thẳng vào `mainMixerNode`, không qua EQ, để chuông thiền và chuông Pomodoro không bị cắt chói làm méo.
- Tap phổ gắn ở đầu ra `limiter`, chỉ bật khi tab Tần số hoặc tab Nghe đang hiện.

### Bảng dải của `masterEQ`

| Dải | Loại | Tần số | Điều khiển bởi |
|---|---|---|---|
| 0, 1 | highPass (hai dải nối tiếp = 24 dB/quãng tám) | `eq.lowCutHz` (20 = bỏ qua) | Cắt trầm |
| 2 | lowShelf | 300 Hz | Độ nghiêng: gain = −4 dB × `eq.tilt` |
| 3…12 | parametric, băng thông 1 quãng tám | 31,5; 63; 125; 250; 500; 1k; 2k; 4k; 8k; 16k Hz | `eq.bands[0…9]`, từ −18 đến +6 dB |
| 13 | highShelf | 3 kHz | Độ nghiêng: gain = +6 dB × `eq.tilt` |
| 14, 15 | lowPass (hai dải nối tiếp) | `eq.highCutHz` (20 000 = bỏ qua) | Cắt chói |

`eq.tilt` từ −1 (trầm, ấm) đến +1 (sáng). Nếu máy giới hạn số dải của AVAudioUnitEQ dưới 16, lead gộp hai dải highPass hoặc lowPass thành một, giữ nguyên ý nghĩa.

## Lưu trữ

```
Application Support/Noize/
├── settings.json            AppSettings
├── saved-mixes.json         [SavedMix]
├── last-mix.json            MixState (tự lưu 2 giây sau mỗi thay đổi)
├── imported-sounds.json     [ImportedSound]
└── Imported/<uuid>.<ext>    file âm người dùng nhập
```

- Mọi file có `schemaVersion`; đọc bằng `decodeIfPresent` để bản cũ vẫn mở được.
- Ghi nguyên tử (`Data.write(options: .atomic)`).
- Sao lưu: `Noize-sao-luu-YYYYMMDD.json` gồm settings, saved mixes, mix cuối; không gồm file âm nhập.

## Lệnh build và test

```bash
brew install xcodegen                     # một lần
xcodegen generate                         # tạo Noize.xcodeproj từ project.yml
swift test --package-path Packages/NoizeKit --scratch-path .build/<agent> --filter NoizeDSPTests
xcrun simctl list devices available       # chọn tên máy ảo iPhone có sẵn
xcodebuild -project Noize.xcodeproj -scheme Noize \
  -destination 'platform=iOS Simulator,name=<tên máy ảo>' \
  -derivedDataPath build/<agent> build
```

Mỗi agent dùng `--scratch-path` và `-derivedDataPath` riêng theo tên mình để chạy song song không tranh khóa.
