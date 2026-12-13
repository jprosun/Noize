# Noize · Dữ liệu

Mọi dữ liệu nằm trong máy: hai tài nguyên chỉ đọc đóng gói trong app (`catalog.json`, `scenes.json`) và bốn file JSON của người dùng trong `Application Support/Noize/`, cộng các file âm nhập. File này quy định từng trường, định dạng trên đĩa, thời điểm ghi, cách xử lý file hỏng và bộ kiểm tra catalog. Hợp đồng Swift nằm ở `Packages/NoizeKit/Sources/NoizeCore/Contracts/`.

## Định dạng chung

- JSON UTF-8. `JSONEncoder` dùng `outputFormatting = [.prettyPrinted, .sortedKeys]`, `dateEncodingStrategy = .iso8601`; `JSONDecoder` dùng `dateDecodingStrategy = .iso8601`. Ngày giờ luôn ở UTC, dạng `2026-12-13T16:40:12Z`.
- `UUID` mã hóa thành chuỗi chữ hoa như `"3F2A9C1E-5B7D-4E8A-9C21-7D4E5F6A8B90"`.
- Khóa JSON trùng tên thuộc tính Swift (camelCase), trừ `ParamSpec.defaultValue` mã hóa thành `"default"`.
- Trường Optional bằng `nil` thì bộ mã hóa tự sinh bỏ khóa đó; khi đọc, khóa vắng hoặc `null` đều thành `nil`.
- Bốn file người dùng được `FileStore` (noize-core, `Sources/NoizeCore/Persistence/`) bọc trong một lớp vỏ. Vỏ là chi tiết bên trong `FileStore`: hàm `load`/`save` của `PersistenceStoring` vẫn nhận và trả kiểu gốc.

```swift
// Sources/NoizeCore/Persistence/StoredFile.swift (noize-core, internal)
struct StoredFile<T: Codable>: Codable {
    var schemaVersion: Int      // phiên bản định dạng file, hiện là 1
    var savedAt: Date
    var data: T
}
```

- File sao lưu không có vỏ: nó chính là `BackupFile`. `catalog.json` và `scenes.json` cũng không có vỏ.

## Các model

Cột "Ai ghi": **lead** = tài nguyên tĩnh do lead soạn; **qa** = `scripts/calibrate-loudness` đề xuất, lead duyệt; **AppModel** = lúc chạy, qua `FileStore`; **phiên** = máy trạng thái của noize-core.

### SoundCategory

| Trường | Kiểu | Phạm vi | Mặc định | Ý nghĩa | Ai ghi |
|---|---|---|---|---|---|
| `id` | String | `^[a-z_]+$`, duy nhất | — | `noise`, `rain`, `water`, `wind_fire`, `nature`, `home`, `travel`, `meditation`, `frequency`, `baby` | lead |
| `name` | String | 1–30 ký tự | — | Tên nhóm tiếng Việt | lead |
| `symbol` | String | SF Symbol | — | Biểu tượng nhóm | lead |
| `fallbackSymbol` | String | SF Symbol có từ iOS 14 | — | Dùng khi `symbol` không có trên máy | lead |
| `colorHex` | String | `^#[0-9A-F]{6}$` | — | Màu nhấn của nhóm | lead |

### ParamSpec

| Trường | Kiểu | Phạm vi | Mặc định | Ý nghĩa | Ai ghi |
|---|---|---|---|---|---|
| `min` | Double | nhỏ hơn `max` | — | Giá trị nhỏ nhất | lead |
| `max` | Double | lớn hơn `min` | — | Giá trị lớn nhất | lead |
| `defaultValue` (JSON `default`) | Double | `min…max` | — | Mặc định của engine | lead |
| `label` | String? | 1–30 ký tự | `nil` | Có nhãn nghĩa là người dùng chỉnh được (`isExposed`) | lead |
| `unit` | String? | `""`, `Hz`, `giây`, `giọt/giây`, `lần/giây`, `người`, `nhịp/phút` | `nil` | `""` = hiển thị phần trăm của khoảng | lead |
| `step` | Double? | lớn hơn 0 khi có nhãn | `nil` | Bước thanh trượt | lead |

### EngineSpec

| Trường | Kiểu | Phạm vi | Ý nghĩa | Ai ghi |
|---|---|---|---|---|
| `variants` | [String] | ít nhất 1, không trùng | Biến thể engine hiểu | lead |
| `params` | [String: ParamSpec] | khóa camelCase | Mọi tham số của engine, kể cả tham số nội bộ không nhãn | lead |
| `exposedOrder` | [String] | mỗi khóa có trong `params` và có nhãn | Thứ tự thanh trượt trong bảng chỉnh lớp | lead |

### SoundDefinition

| Trường | Kiểu | Phạm vi | Mặc định | Ý nghĩa | Ai ghi |
|---|---|---|---|---|---|
| `id` | String | `^[a-z0-9_]+$`, duy nhất, không bao giờ đổi sau khi phát hành | — | Mã âm, được mix đã lưu tham chiếu | lead |
| `name` | String | 1–30 ký tự | — | Tên hiển thị | lead |
| `category` | String | id của một `SoundCategory` | — | Nhóm | lead |
| `symbol`, `fallbackSymbol` | String | SF Symbol | — | Biểu tượng ô âm | lead |
| `engine` | String | khóa trong `Catalog.engines`, trùng `EngineKind.rawValue` | — | Bộ máy tạo âm | lead |
| `variant` | String | thuộc `variants` của engine | — | Biến thể | lead |
| `params` | [String: Double] | khóa thuộc `params` của engine, giá trị trong `min…max` | `{}` | Giá trị riêng của âm, đè mặc định engine | lead |
| `defaultVolume` | Double | lớn hơn 0 và không quá 1; âm `tone` không quá 0,6 | — | Âm lượng lớp khi vừa thêm | lead |
| `gainDb` | Double | −24…+24 | 0 | Hiệu chỉnh độ to để các âm nghe đều nhau | qa |
| `needsHeadphones` | Bool | true chỉ khi engine `tone` và biến thể `binaural` | false | Hiện huy hiệu tai nghe | lead |
| `isTonal` | Bool | true đúng khi engine thuộc `bell`, `chimes`, `drone`, `pluck`, `tone` | false | Âm có cao độ | lead |
| `tags` | [String] | con của `sleep`, `focus`, `relax`, `meditate`, `mask`, `baby` | — | Dùng cho tìm kiếm | lead |
| `description` | String | 1–120 ký tự | — | Mô tả ngắn | lead |
| `hiddenParams` | [String]? | khóa thuộc `exposedOrder` | `nil` | Tham số có nhãn nhưng không áp dụng cho âm này | lead |

### Catalog

| Trường | Kiểu | Giá trị hiện tại | Ý nghĩa |
|---|---|---|---|
| `schemaVersion` | Int | 1 | Phiên bản định dạng catalog |
| `categories` | [SoundCategory] | 10 nhóm, theo thứ tự hiển thị | |
| `engines` | [String: EngineSpec] | 26 engine | |
| `sounds` | [SoundDefinition] | 89 âm, theo thứ tự hiển thị | |

### LayerState

| Trường | Kiểu | Phạm vi | Mặc định | Ý nghĩa | Ai ghi |
|---|---|---|---|---|---|
| `id` | UUID | duy nhất trong mix | `UUID()` | Khóa để engine so khác (`apply`) | AppModel |
| `soundID` | String | id trong catalog, hoặc `user:<UUID>` | — | Âm của lớp | AppModel |
| `volume` | Double | 0…1; lớp engine `tone` không quá 0,6 | `defaultVolume` của âm; âm nhập 0,5 | Âm lượng lớp | AppModel |
| `pan` | Double | −1…1 | 0 | Trái phải; lớp binaural luôn 0 | AppModel |
| `muted` | Bool | | false | Tắt tiếng tạm | AppModel |
| `lowCutHz` | Double | 20…2.000 | 20 (tắt) | Cắt trầm riêng lớp | AppModel |
| `highCutHz` | Double | 200…20.000 và ≥ 2 × `lowCutHz` | 20.000 (tắt) | Cắt chói riêng lớp | AppModel |
| `animate` | Double | 0…1 | 0 | Độ "sống" | AppModel |
| `params` | [String: Double] | chỉ khóa có nhãn của engine, trong `min…max` | `{}` | Ghi đè của người dùng | AppModel |

### NotchSettings (Bản 2)

| Trường | Kiểu | Phạm vi | Mặc định | Ý nghĩa |
|---|---|---|---|---|
| `enabled` | Bool | | false | Bật bộ lọc khoét |
| `frequencyHz` | Double | 250…12.000 | 4.000 | Tần số giữa |
| `widthOctaves` | Double | 0,5 hoặc 1 | 1 | Độ rộng |

### EQSettings

| Trường | Kiểu | Phạm vi | Mặc định | Ý nghĩa |
|---|---|---|---|---|
| `lowCutHz` | Double | 20…1.000 | 20 (tắt) | Cắt trầm tổng |
| `highCutHz` | Double | 1.000…20.000 và ≥ 2 × `lowCutHz` | 20.000 (tắt) | Cắt chói tổng |
| `tilt` | Double | −1…1 | 0 | Màu âm: âm là trầm, dương là sáng |
| `bands` | [Double] | đúng 10 phần tử, mỗi phần tử −18…+6 dB | 10 số 0 | Dải 31,5 Hz … 16 kHz theo `EQSettings.bandFrequencies` |
| `notch` | NotchSettings | | tắt | Bản 2 |

### MixState

| Trường | Kiểu | Phạm vi | Mặc định | Ý nghĩa | Ai ghi |
|---|---|---|---|---|---|
| `title` | String | 1–60 ký tự | "Mix của bạn" | Tên hiển thị và trên màn hình khóa | AppModel |
| `layers` | [LayerState] | 0…8 phần tử; `soundID` không trùng; tối đa 4 lớp `user:` | `[]` | Các lớp | AppModel |
| `masterVolume` | Double | 0…1 | 0,7 | Âm lượng tổng | AppModel |
| `eq` | EQSettings | | phẳng | Tần số tổng | AppModel |
| `sourceID` | String? | "scene:<id>" hoặc "saved:<UUID>" | `nil` | Mix đến từ bộ âm hay mix đã lưu nào; nil = tự trộn | AppModel |
| `isEdited` | Bool? | | `nil` | true khi đã chỉnh sau khi áp nguồn (hiện "(đã chỉnh)", nút "Lưu thay đổi") | AppModel |

### Purpose

| Giá trị | Tên hiển thị | Thứ tự mặc định |
|---|---|---|
| `sleep` | Ngủ | 1 |
| `focus` | Tập trung | 2 |
| `relax` | Thư giãn | 3 |
| `meditate` | Thiền | 4 |
| `mask` | Che ồn | 5 |
| `baby` | Ru bé | 6 |
| `frequency` | Tần số | 7 (luôn cuối) |

### SceneLayer và ScenePreset

| Trường | Kiểu | Phạm vi | Ý nghĩa |
|---|---|---|---|
| `SceneLayer.sound` | String | id trong catalog (không phải âm nhập) | Âm của lớp |
| `SceneLayer.volume` | Double | lớn hơn 0 và không quá 1; âm `tone` không quá 0,6 | Âm lượng |
| `SceneLayer.pan`, `lowCutHz`, `highCutHz`, `animate` | Double? | như `LayerState` | Vắng thì dùng mặc định của `LayerState` |
| `SceneLayer.params` | [String: Double]? | khóa có nhãn của engine | Ghi đè tham số |
| `ScenePreset.id` | String | `^[a-z0-9_]+$`, duy nhất, không đổi sau phát hành | Mã bộ âm |
| `ScenePreset.name` | String | 1–30 ký tự | Tên |
| `ScenePreset.purpose` | Purpose | | Mục đích |
| `ScenePreset.symbol`, `fallbackSymbol` | String | SF Symbol | Biểu tượng thẻ |
| `ScenePreset.gradient` | [String] | đúng 2 mã `#RRGGBB` | Nền thẻ, từ trái trên tới phải dưới |
| `ScenePreset.layers` | [SceneLayer] | 1…8, âm không trùng | |
| `ScenePreset.eq` | EQSettings? | | `nil` = phẳng |
| `ScenePreset.timer` | TimerSpec? | | Gợi ý phiên, không tự chạy |
| `ScenePreset.note` | String? | tối đa 100 ký tự | Ghi chú hiển thị |
| `ScenesFile.schemaVersion` | Int | 1 | |
| `ScenesFile.scenes` | [ScenePreset] | 37 bộ, theo thứ tự hiển thị trong mỗi mục đích | |

### SavedMix

| Trường | Kiểu | Phạm vi | Mặc định | Ý nghĩa | Ai ghi |
|---|---|---|---|---|---|
| `id` | UUID | duy nhất | `UUID()` | | AppModel |
| `name` | String | 1–40 ký tự sau khi cắt khoảng trắng | — | Tên | AppModel |
| `symbol` | String | một trong 24 biểu tượng ở R-F08-2 | — | | AppModel |
| `colorHex` | String | một trong 8 màu ở R-F08-3 | `#8C9BFF` | | AppModel |
| `mix` | MixState | | — | Bản chụp đầy đủ | AppModel |
| `createdAt` | Date | | lúc lưu | | AppModel |
| `updatedAt` | Date | ≥ `createdAt` | lúc lưu | Đổi khi đổi tên, đổi biểu tượng, ghi đè mix | AppModel |
| `sortIndex` | Int | 0…n−1, liên tục | số mix hiện có | Thứ tự hiển thị | AppModel |

### ImportedSound

| Trường | Kiểu | Phạm vi | Ý nghĩa | Ai ghi |
|---|---|---|---|---|
| `id` | UUID | duy nhất | Cũng là tên file | AppModel |
| `name` | String | 1–40 ký tự, không trùng giữa các âm nhập | Tên hiển thị | AppModel |
| `fileName` | String | `<UUID>.<đuôi>`, đuôi thuộc `mp3`, `m4a`, `wav`, `aif`, `aiff`, `caf` (chữ thường) | File trong `Imported/` | AppModel |
| `durationSeconds` | Double | ≥ 4 | Thời lượng thật của file (vòng lặp dùng tối đa 600 giây đầu) | AppModel |
| `addedAt` | Date | | Lúc nhập | AppModel |

### AppSettings

| Trường | Kiểu | Phạm vi | Mặc định | Ý nghĩa |
|---|---|---|---|---|
| `schemaVersion` | Int | 1 | 1 | Phiên bản model |
| `theme` | ThemeChoice | `dark`, `light`, `system` | `dark` | Giao diện |
| `maxVolume` | Double | 0,3…1, bước 0,05 | 0,85 | Giới hạn an toàn |
| `fadeInSeconds` | Double | 0…10, bước 0,5 | 3 | To dần khi phát |
| `defaultFadeOutSeconds` | Double | 10, 30, 60, 120, 180, 300, 600 | 60 | Nhỏ dần mặc định của hẹn giờ ngủ |
| `mixWithOthers` | Bool | | false | Phát cùng nhạc khác |
| `keepScreenOnInSleepScreen` | Bool | | true | Giữ sáng ở màn hình ngủ |
| `haptics` | Bool | | true | Rung phản hồi |
| `purposes` | [Purpose] | không trùng, không có `frequency` | `[]` | Thứ tự ưu tiên mục đích |
| `onboardingDone` | Bool | | false | Đã qua lần đầu mở |
| `tinnitusHz` | Double? | 250…12.000 | `nil` | Bản 2 |
| `lastSceneID` | String? | id bộ âm | `nil` | Bộ âm áp gần nhất |
| `dismissedHints` | [String]? | khóa lời nhắc | `nil` | Lời nhắc đã chọn "Không nhắc lại" |
| `lastSleepMinutes`, `lastSleepFadeSeconds`, `lastPomodoro`, `lastMeditation`, `lastBreathing` | Optional | | `nil` | Cấu hình phiên lần trước | AppModel |

Mọi trường của `AppSettings` do AppModel ghi qua `updateSettings(_:)` hoặc `completeOnboarding(purposes:startScene:)`.

### Phiên

| Kiểu | Trường | Phạm vi | Mặc định |
|---|---|---|---|
| SessionKind | | `sleep`, `pomodoro`, `meditation`, `breathing` | |
| BellKind | | `singing_bowl`, `temple_bell`, `gong`, `chime`; chỉ số giọng chuông (AudioEvent.a): 0, 1, 2, 3 | |
| PomodoroConfig | `focusMinutes` | 1…90 | 25 |
| | `shortBreakMinutes` | 1…30 | 5 |
| | `longBreakMinutes` | 1…60 | 15 |
| | `cyclesBeforeLongBreak` | 2…8 | 4 |
| | `totalCycles` | 1…12 | 4 |
| | `autoStartNext` | Bool | true |
| | `breakSceneID` | id bộ âm hoặc `nil` (giữ nguyên mix) | `relax_waterfall` |
| | `chime` | BellKind | `chime` |
| MeditationConfig | `minutes` | 1…120 | 15 |
| | `warmupSeconds` | 0, 5, 10, 15, 30, 60 | 10 |
| | `intervalMinutes` | 0 (tắt) hoặc 1…30 và nhỏ hơn `minutes` | 0 |
| | `bell` | BellKind | `singing_bowl` |
| | `startStrikes` | 1…3 | 1 |
| | `endStrikes` | 1…5 | 3 |
| | `keepMixPlaying` | Bool | true |
| BreathingPattern | `id` | `box`, `relax478`, `coherent`, `calm`, `custom` | |
| | `inhale` | 2…10 giây (mẫu tùy chỉnh) | |
| | `holdIn`, `holdOut` | 0…10 giây | |
| | `exhale` | 2…12 giây | |
| BreathingConfig | `pattern` | BreathingPattern | `coherent` |
| | `minutes` | 1…30 | 5 |
| | `toneCues`, `haptics` | Bool | true |
| TimerSpec | `kind` | SessionKind | |
| | `minutes`, `fadeOutSeconds` | bắt buộc khi `kind == sleep`: 5…720 phút, 10…600 giây, `fadeOutSeconds < minutes × 60` | |
| | `pomodoro` | bắt buộc khi `kind == pomodoro` | |
| | `meditation` | bắt buộc khi `kind == meditation` | |
| | `breathing` | bắt buộc khi `kind == breathing` | |

`SessionSnapshot` (không lưu xuống đĩa):

| Trường | Kiểu | Ý nghĩa |
|---|---|---|
| `kind`, `title` | SessionKind, String | Loại và tên phiên ("Hẹn giờ ngủ", "Pomodoro", "Thiền", tên mẫu thở) |
| `phaseLabel` | String | Nhãn pha theo bảng chuỗi văn bản của docs/01 |
| `remainingSeconds` | Double? | Thời gian còn lại của cả phiên (hẹn giờ ngủ, thiền, thở) hoặc của pha hiện tại (Pomodoro) |
| `progress` | Double 0…1 | Tiến độ cho vòng quanh nút Phát: cả phiên, riêng Pomodoro là pha hiện tại |
| `isPaused` | Bool | |
| `cycle`, `totalCycles` | Int? | Pomodoro |
| `breathPhase`, `breathPhaseProgress` | BreathPhase?, Double? | Bài thở |

`SessionEvent`: xem bảng chuyển đổi R-SES-4 trong docs/01.

### StoreFile và BackupFile

| Kiểu | Trường | Ý nghĩa |
|---|---|---|
| StoreFile | `settings`, `savedMixes`, `lastMix`, `importedSounds` | Tên file trên đĩa: `settings.json`, `saved-mixes.json`, `last-mix.json`, `imported-sounds.json` |
| BackupFile | `schemaVersion` | 1 |
| | `exportedAt` | Lúc xuất |
| | `settings` | AppSettings |
| | `savedMixes` | [SavedMix] |
| | `lastMix` | MixState? |

## Tệp trên máy

| Tệp | Kiểu `data` | Đọc khi | Ghi khi | Đọc lỗi |
|---|---|---|---|---|
| `settings.json` | AppSettings | Mở app, trước mọi file khác | Ngay sau mỗi thay đổi cài đặt, lần đầu mở, tắt lời nhắc | Đổi tên `.broken`, dùng `AppSettings()` nhưng đặt `onboardingDone = true` nếu `saved-mixes.json` hoặc `last-mix.json` đọc được |
| `imported-sounds.json` | [ImportedSound] | Mở app, sau settings | Ngay sau nhập, đổi tên, xóa; khi dọn mục mất file | Đổi tên `.broken`, dựng lại danh sách từ file trong `Imported/` (tên = "Âm của bạn n") |
| `saved-mixes.json` | [SavedMix] | Mở app | Ngay sau lưu, ghi đè, đổi tên, xóa, đổi thứ tự, hoàn tác | Đổi tên `.broken`, danh sách rỗng |
| `last-mix.json` | MixState | Mở app, sau cùng | 2 giây sau thay đổi mix cuối cùng; ngay khi app vào nền; ngay sau áp bộ âm hay mix đã lưu | Đổi tên `.broken`, mix của bộ `settings.lastSceneID` hoặc `sleep_deep` |
| `Imported/<UUID>.<đuôi>` | âm thanh | Khi engine đăng ký âm nhập | Khi nhập; xóa khi xóa âm | Bỏ âm đó khỏi danh sách |
| `Noize-sao-luu-YYYYMMDD.json` | BackupFile | Khi khôi phục | Khi chạm Sao lưu, ghi vào thư mục tạm rồi mở bảng chia sẻ | Từ chối, không đổi gì |

Phiên (`SessionMachine`) và `SessionSnapshot` không ghi xuống đĩa.

## Ví dụ JSON

`settings.json`:

```json
{
  "data": {
    "defaultFadeOutSeconds": 60,
    "fadeInSeconds": 3,
    "haptics": true,
    "keepScreenOnInSleepScreen": true,
    "lastSceneID": "sleep_deep",
    "maxVolume": 0.85,
    "mixWithOthers": false,
    "onboardingDone": true,
    "purposes": ["focus", "relax", "meditate", "sleep"],
    "schemaVersion": 1,
    "theme": "dark"
  },
  "savedAt": "2026-12-13T16:40:12Z",
  "schemaVersion": 1
}
```

`saved-mixes.json` (lớp thứ ba là âm nhập):

```json
{
  "data": [
    {
      "colorHex": "#60A5FA",
      "createdAt": "2026-12-13T16:41:00Z",
      "id": "C0FFEE00-1234-4ABC-8DEF-0123456789AB",
      "mix": {
        "eq": {
          "bands": [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
          "highCutHz": 1200,
          "lowCutHz": 20,
          "notch": {"enabled": false, "frequencyHz": 4000, "widthOctaves": 1},
          "tilt": -0.3
        },
        "layers": [
          {
            "animate": 0,
            "highCutHz": 20000,
            "id": "6B1E3F0A-2C4D-4E8F-9A1B-3C5D7E9F1A2B",
            "lowCutHz": 20,
            "muted": false,
            "pan": 0,
            "params": {},
            "soundID": "brown",
            "volume": 0.8
          },
          {
            "animate": 0.3,
            "highCutHz": 12000,
            "id": "0F9E8D7C-6B5A-4938-8271-605F4E3D2C1B",
            "lowCutHz": 60,
            "muted": false,
            "pan": -0.2,
            "params": {"intensity": 0.7},
            "soundID": "rain_tin_roof",
            "volume": 0.55
          },
          {
            "animate": 0,
            "highCutHz": 20000,
            "id": "A1B2C3D4-E5F6-4789-8ABC-DEF012345678",
            "lowCutHz": 20,
            "muted": false,
            "pan": 0,
            "params": {},
            "soundID": "user:3F2A9C1E-5B7D-4E8A-9C21-7D4E5F6A8B90",
            "volume": 0.4
          }
        ],
        "masterVolume": 0.7,
        "title": "Đêm mưa"
      },
      "name": "Đêm mưa",
      "sortIndex": 0,
      "symbol": "cloud.rain",
      "updatedAt": "2026-12-13T16:41:00Z"
    }
  ],
  "savedAt": "2026-12-13T16:41:00Z",
  "schemaVersion": 1
}
```

`last-mix.json`:

```json
{
  "data": {
    "eq": {
      "bands": [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
      "highCutHz": 1200,
      "lowCutHz": 20,
      "notch": {"enabled": false, "frequencyHz": 4000, "widthOctaves": 1},
      "tilt": 0
    },
    "layers": [
      {
        "animate": 0,
        "highCutHz": 20000,
        "id": "11111111-2222-4333-8444-555555555555",
        "lowCutHz": 20,
        "muted": false,
        "pan": 0,
        "params": {},
        "soundID": "brown",
        "volume": 0.8
      },
      {
        "animate": 0,
        "highCutHz": 20000,
        "id": "66666666-7777-4888-9999-AAAAAAAAAAAA",
        "lowCutHz": 20,
        "muted": false,
        "pan": 0,
        "params": {},
        "soundID": "rain_light",
        "volume": 0.4
      },
      {
        "animate": 0,
        "highCutHz": 20000,
        "id": "BBBBBBBB-CCCC-4DDD-8EEE-FFFFFFFFFFFF",
        "lowCutHz": 20,
        "muted": false,
        "pan": 0,
        "params": {"speed": 0.3},
        "soundID": "ceiling_fan",
        "volume": 0.5
      }
    ],
    "masterVolume": 0.65,
    "title": "Ngủ sâu (đã chỉnh)"
  },
  "savedAt": "2026-12-13T16:45:02Z",
  "schemaVersion": 1
}
```

`imported-sounds.json`:

```json
{
  "data": [
    {
      "addedAt": "2026-12-13T16:30:00Z",
      "durationSeconds": 241.6,
      "fileName": "3F2A9C1E-5B7D-4E8A-9C21-7D4E5F6A8B90.m4a",
      "id": "3F2A9C1E-5B7D-4E8A-9C21-7D4E5F6A8B90",
      "name": "mưa rừng"
    }
  ],
  "savedAt": "2026-12-13T16:30:00Z",
  "schemaVersion": 1
}
```

`Noize-sao-luu-20261213.json`:

```json
{
  "exportedAt": "2026-12-13T17:00:00Z",
  "lastMix": {
    "eq": {
      "bands": [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
      "highCutHz": 20000,
      "lowCutHz": 20,
      "notch": {"enabled": false, "frequencyHz": 4000, "widthOctaves": 1},
      "tilt": 0
    },
    "layers": [
      {
        "animate": 0,
        "highCutHz": 20000,
        "id": "9D3C2B1A-0F1E-4D2C-8B3A-495867788990",
        "lowCutHz": 20,
        "muted": false,
        "pan": 0,
        "params": {"people": 8},
        "soundID": "cafe",
        "volume": 0.5
      }
    ],
    "masterVolume": 0.6,
    "title": "Cà phê ngày mưa"
  },
  "savedMixes": [
    {
      "colorHex": "#FACC15",
      "createdAt": "2026-12-10T01:15:00Z",
      "id": "5E6F7A8B-9C0D-4E1F-A2B3-C4D5E6F7A8B9",
      "mix": {
        "eq": {
          "bands": [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
          "highCutHz": 20000,
          "lowCutHz": 20,
          "notch": {"enabled": false, "frequencyHz": 4000, "widthOctaves": 1},
          "tilt": 0
        },
        "layers": [
          {
            "animate": 0,
            "highCutHz": 20000,
            "id": "9D3C2B1A-0F1E-4D2C-8B3A-495867788990",
            "lowCutHz": 20,
            "muted": false,
            "pan": 0,
            "params": {"people": 8},
            "soundID": "cafe",
            "volume": 0.5
          }
        ],
        "masterVolume": 0.6,
        "title": "Cà phê ngày mưa"
      },
      "name": "Làm việc buổi sáng",
      "sortIndex": 0,
      "symbol": "cup.and.saucer",
      "updatedAt": "2026-12-12T02:20:00Z"
    }
  ],
  "schemaVersion": 1,
  "settings": {
    "defaultFadeOutSeconds": 60,
    "fadeInSeconds": 3,
    "haptics": true,
    "keepScreenOnInSleepScreen": true,
    "lastSceneID": "focus_cafe_rain",
    "maxVolume": 0.85,
    "mixWithOthers": false,
    "onboardingDone": true,
    "purposes": ["focus", "relax"],
    "schemaVersion": 1,
    "theme": "dark"
  }
}
```

Trích `catalog.json` thật (nhóm `rain`, engine `rain`, hai âm `rain_light` và `pure_tone`; khóa đã sắp theo thứ tự chữ cái):

```json
{
  "categories": [
    {
      "colorHex": "#60A5FA",
      "fallbackSymbol": "cloud.rain",
      "id": "rain",
      "name": "Mưa",
      "symbol": "cloud.rain"
    }
  ],
  "engines": {
    "rain": {
      "exposedOrder": ["intensity", "distance"],
      "params": {
        "distance": {
          "default": 0.3,
          "label": "Khoảng cách",
          "max": 1,
          "min": 0,
          "step": 0.01,
          "unit": ""
        },
        "intensity": {
          "default": 0.5,
          "label": "Độ nặng hạt",
          "max": 1,
          "min": 0,
          "step": 0.01,
          "unit": ""
        },
        "resonanceHz": {
          "default": 0,
          "label": null,
          "max": 6000,
          "min": 0,
          "step": null,
          "unit": null
        }
      },
      "variants": ["light", "heavy", "tin_roof", "window", "leaves", "tent"]
    }
  },
  "sounds": [
    {
      "category": "rain",
      "defaultVolume": 0.6,
      "description": "Mưa lâm râm hạt nhỏ, đều đều.",
      "engine": "rain",
      "fallbackSymbol": "cloud.rain",
      "gainDb": 0,
      "hiddenParams": null,
      "id": "rain_light",
      "isTonal": false,
      "name": "Mưa nhẹ",
      "needsHeadphones": false,
      "params": {"distance": 0.3, "intensity": 0.3},
      "symbol": "cloud.drizzle",
      "tags": ["sleep", "relax", "focus"],
      "variant": "light"
    },
    {
      "category": "frequency",
      "defaultVolume": 0.15,
      "description": "Một tần số duy nhất, chỉnh chính xác từng Hz.",
      "engine": "tone",
      "fallbackSymbol": "waveform.path.ecg",
      "gainDb": 0,
      "hiddenParams": ["beatHz"],
      "id": "pure_tone",
      "isTonal": true,
      "name": "Âm đơn tần",
      "needsHeadphones": false,
      "params": {"carrierHz": 432},
      "symbol": "tuningfork",
      "tags": ["meditate"],
      "variant": "pure"
    }
  ]
}
```

Trích `scenes.json` thật (ba bộ có ba loại gợi ý phiên khác nhau):

```json
{
  "scenes": [
    {
      "eq": {
        "bands": [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        "highCutHz": 1200,
        "lowCutHz": 20,
        "notch": {"enabled": false, "frequencyHz": 4000, "widthOctaves": 1},
        "tilt": 0
      },
      "fallbackSymbol": "moon",
      "gradient": ["#4F55DE", "#8C5CF2"],
      "id": "sleep_deep",
      "layers": [
        {"sound": "brown", "volume": 0.8},
        {"sound": "rain_light", "volume": 0.4}
      ],
      "name": "Ngủ sâu",
      "note": null,
      "purpose": "sleep",
      "symbol": "moon.zzz",
      "timer": {"fadeOutSeconds": 60, "kind": "sleep", "minutes": 60}
    },
    {
      "eq": {
        "bands": [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        "highCutHz": 20000,
        "lowCutHz": 20,
        "notch": {"enabled": false, "frequencyHz": 4000, "widthOctaves": 1},
        "tilt": 0
      },
      "fallbackSymbol": "cup.and.saucer",
      "gradient": ["#78350F", "#D97706"],
      "id": "focus_cafe_rain",
      "layers": [
        {"sound": "cafe", "volume": 0.5},
        {"sound": "rain_window", "volume": 0.4}
      ],
      "name": "Cà phê ngày mưa",
      "note": null,
      "purpose": "focus",
      "symbol": "cup.and.saucer",
      "timer": {
        "kind": "pomodoro",
        "pomodoro": {
          "autoStartNext": true,
          "breakSceneID": "relax_waterfall",
          "chime": "chime",
          "cyclesBeforeLongBreak": 4,
          "focusMinutes": 25,
          "longBreakMinutes": 15,
          "shortBreakMinutes": 5,
          "totalCycles": 4
        }
      }
    },
    {
      "eq": {
        "bands": [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        "highCutHz": 20000,
        "lowCutHz": 20,
        "notch": {"enabled": false, "frequencyHz": 4000, "widthOctaves": 1},
        "tilt": 0
      },
      "fallbackSymbol": "bell",
      "gradient": ["#713F12", "#CA8A04"],
      "id": "meditate_temple",
      "layers": [
        {"sound": "temple_bell", "volume": 0.45},
        {"sound": "wind_forest", "volume": 0.25},
        {"sound": "birds_forest", "volume": 0.1}
      ],
      "name": "Chuông chùa",
      "note": null,
      "purpose": "meditate",
      "symbol": "bell",
      "timer": {
        "kind": "meditation",
        "meditation": {
          "bell": "temple_bell",
          "endStrikes": 3,
          "intervalMinutes": 0,
          "keepMixPlaying": true,
          "minutes": 15,
          "startStrikes": 1,
          "warmupSeconds": 10
        }
      }
    }
  ],
  "schemaVersion": 1
}
```

## schemaVersion và di chuyển dữ liệu

- R-D-1: Ba con số độc lập: vỏ `StoredFile.schemaVersion` (định dạng file), `AppSettings.schemaVersion` (model cài đặt), `BackupFile.schemaVersion` (định dạng sao lưu). Bản 1 đều là 1.
- R-D-2: Thêm trường mới: khai báo Optional, không tăng `schemaVersion`. Đổi tên, đổi kiểu, đổi nghĩa trường: tăng `schemaVersion` và viết hàm `migrate_vN_to_vN+1` trong `FileStore` nhận `Data` cũ trả `Data` mới; chạy nối tiếp từ phiên bản trên đĩa tới phiên bản hiện tại, rồi ghi lại ngay.
- R-D-3: `schemaVersion` trên đĩa lớn hơn bản app hiểu: coi như đọc lỗi (R-D-4). Với file sao lưu: từ chối với `toast.restoreTooNew`.
- R-D-4: Enum gặp giá trị lạ (ví dụ `Purpose` mới ở bản sau): mảng `purposes` bỏ phần tử lạ; trường đơn thì dùng mặc định. `FileStore` đọc mảng enum bằng giải mã từng phần tử, không làm hỏng cả file.
- R-D-5: id âm và id bộ âm không bao giờ đổi sau khi phát hành. Bỏ một âm khỏi catalog thì mix cũ trỏ tới nó được xử lý như âm thiếu (R-F08-10 trong docs/01).

## Đọc file hỏng

1. `FileStore.load` gặp lỗi giải mã thì đổi tên file thành `<tên>.broken` (ghi đè bản `.broken` cũ) rồi ném `StoreError.corrupted(file)`.
2. AppModel bắt lỗi, dùng giá trị mặc định theo bảng "Tệp trên máy", gom tên các phần hỏng và hiện một `toast.dataBroken` sau khi giao diện hiện xong.
3. File không tồn tại: `load` trả `nil`, không phải lỗi, không báo.
4. Lỗi quyền hoặc lỗi đọc đĩa (không phải lỗi giải mã): không đổi tên file; dùng mặc định cho lần chạy này; không ghi đè file đó cho tới lần mở app sau.

## Ghi file

- R-W-1: Ghi nguyên tử bằng `Data.write(to:options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])`. Mức bảo vệ này cho phép tự lưu khi máy đang khóa ban đêm.
- R-W-2: Mọi lệnh ghi chạy trên hàng đợi nối tiếp `noize.store` (QoS utility), không chạy trên main. AppModel truyền bản sao giá trị (struct), nên không có tranh chấp dữ liệu.
- R-W-3: Ghi trùng cùng file trong lúc đang chờ: chỉ giữ bản mới nhất.
- R-W-4: Ghi lỗi (hết dung lượng): giữ dữ liệu trong bộ nhớ, hiện `toast.saveFailed` một lần mỗi 10 phút, thử lại ở lần thay đổi sau.
- R-W-5: Thư mục `Application Support/Noize/` và `Imported/` được tạo khi mở app nếu chưa có. File trong đó nằm trong bản sao lưu iCloud hoặc Finder của iPhone theo mặc định của iOS.

## CatalogValidator

noize-core viết `CatalogValidator.validate(_ catalog: Catalog, scenes: [ScenePreset]) -> [String]` trả danh sách lỗi dạng chữ (rỗng là hợp lệ). Chạy ở ba nơi: test `NoizeCoreTests/CatalogValidatorTests` (phải trả rỗng), `NoizeAudioTests/EngineKindTests` (các mục cần `NoizeDSP`), và lúc mở app ở bản Debug (`assert` nếu có lỗi; bản Release bỏ qua).

| # | Kiểm tra | Chạy ở |
|---|---|---|
| CV-1 | `schemaVersion == 1` cho catalog và scenes | Core |
| CV-2 | id nhóm duy nhất, khớp `^[a-z_]+$`; `colorHex` khớp `^#[0-9A-F]{6}$`; mỗi nhóm có ít nhất một âm | Core |
| CV-3 | Mỗi `ParamSpec`: `min < max`, `min ≤ default ≤ max`; có `label` thì phải có `unit` và `step > 0` | Core |
| CV-4 | `exposedOrder` của mỗi engine: khóa có trong `params` và có nhãn, không trùng | Core |
| CV-5 | `Set(catalog.engines.keys) == Set(EngineKind.allCases.map(\.rawValue))` | Audio |
| CV-6 | id âm duy nhất, khớp `^[a-z0-9_]+$`, không bắt đầu bằng `user` | Core |
| CV-7 | `category` của âm tồn tại; `engine` có trong `catalog.engines`; `variant` thuộc `variants` | Core |
| CV-8 | Khóa trong `params` của âm có trong engine; giá trị trong `min…max` | Core |
| CV-9 | `defaultVolume` lớn hơn 0 và không quá 1; âm engine `tone` không quá 0,6; `gainDb` trong −24…+24 | Core |
| CV-10 | `name` 1–30 ký tự; `description` 1–120 ký tự; `tags` thuộc tập cho phép | Core |
| CV-11 | `needsHeadphones` đúng khi và chỉ khi engine `tone` biến thể `binaural`; `isTonal` đúng khi và chỉ khi engine thuộc `bell`, `chimes`, `drone`, `pluck`, `tone` | Core |
| CV-12 | `hiddenParams` (nếu có) là con của `exposedOrder` của engine | Core |
| CV-13 | Đúng 89 âm và 37 bộ âm (sửa con số khi catalog thay đổi có chủ ý) | Core |
| CV-14 | id bộ âm duy nhất, khớp `^[a-z0-9_]+$`; `gradient` đúng 2 mã hex hợp lệ; `name` 1–30 ký tự | Core |
| CV-15 | Bộ âm có 1…8 lớp; âm của mỗi lớp tồn tại, không trùng trong bộ; `volume` lớn hơn 0 và không quá 1 (âm `tone` không quá 0,6) | Core |
| CV-16 | `params` của lớp trong bộ: khóa có nhãn của engine, giá trị trong `min…max`; `pan`, `lowCutHz`, `highCutHz`, `animate` trong phạm vi của `LayerState` | Core |
| CV-17 | `eq` của bộ: 10 dải trong −18…+6; `lowCutHz` 20…1.000; `highCutHz` 1.000…20.000; `highCutHz ≥ 2 × lowCutHz`; `tilt` trong −1…1 | Core |
| CV-18 | `timer` của bộ: đủ trường theo `kind`; hẹn giờ ngủ 5…720 phút, nhỏ dần 10…600 giây và nhỏ hơn thời lượng; Pomodoro và thiền trong phạm vi bảng "Phiên"; `breakSceneID` tồn tại | Core |
| CV-19 | Mọi `symbol` và `fallbackSymbol` mở được bằng `UIImage(systemName:)`; thiếu `symbol` thì ghi log, thiếu cả `fallbackSymbol` thì là lỗi | App (Debug) |
| CV-20 | Mỗi biến thể của mỗi engine được ít nhất một âm dùng (chỉ cảnh báo) | Core |

Catalog và scenes hiện tại đã được chạy thử bộ kiểm tra CV-1 đến CV-18 bằng script và không có lỗi.

## Gộp tham số

`Catalog.resolvedParams(for:overrides:)` gộp theo thứ tự, sau đè trước:

1. `defaultValue` của mọi tham số trong engine (kể cả tham số nội bộ không nhãn).
2. `params` của âm trong catalog.
3. `LayerState.params` của người dùng (hoặc `SceneLayer.params` khi áp bộ âm).

Ví dụ `rain_tin_roof` với người dùng kéo "Độ nặng hạt" lên 0,7: mặc định engine `{intensity: 0.5, distance: 0.3, resonanceHz: 0}` → âm `{intensity: 0.55, distance: 0.15, resonanceHz: 2800}` → người dùng `{intensity: 0.7}` = `{intensity: 0.7, distance: 0.15, resonanceHz: 2800}`.

NoizeAudio đổi kết quả sang `[String: Float]` cho `GeneratorConfig.params`. Đổi tham số khi đang phát đi qua `setParameter(key:value:)`, không tạo lại bộ tạo âm.

## Âm nhập: quy ước `user:<UUID>`

- `LayerState.soundID` của âm nhập là `"user:" + uuid.uuidString`, ví dụ `user:3F2A9C1E-5B7D-4E8A-9C21-7D4E5F6A8B90`. Dùng `LayerState.importedSoundID(_:)` để tạo và `layer.importedID` để đọc.
- UUID này trùng `ImportedSound.id` và trùng tên file `Imported/<UUID>.<đuôi>`.
- Catalog không bao giờ có id bắt đầu bằng `user` (CV-6), nên không thể nhầm.
- Âm nhập không có tham số riêng; `LayerState.params` của lớp âm nhập luôn rỗng.

## Giới hạn

| Thứ | Giới hạn |
|---|---|
| Lớp trong một mix | 8 |
| Lớp âm nhập trong một mix | 4 |
| Âm lượng lớp engine `tone` | 0,6 |
| Mix đã lưu | 100 |
| Âm nhập | 50 |
| Dung lượng một file nhập | 200 MB |
| Thời lượng file nhập | ít nhất 3 giây; vòng lặp dùng tối đa 600 giây đầu |
| Số file chọn một lần khi nhập | 10 |
| Tên mix đã lưu, tên âm nhập | 1–40 ký tự |
| Tiêu đề mix | 1–60 ký tự |
| Dung lượng file sao lưu khi khôi phục | 5 MB (lớn hơn thì từ chối với `toast.restoreInvalid`) |
| Hẹn giờ ngủ | 5–720 phút |

Ký tự tính theo `String.count` của Swift (cụm ký tự người đọc thấy).

## Seed của lớp

Mỗi bộ tạo âm nhận một `seed` ổn định để cùng mix luôn ra cùng chuỗi mẫu (phục vụ test và nghe lại):

```
seed = fnv1a64(utf8(soundID)) &+ UInt64(slot) &* 0x9E3779B97F4A7C15
```

- `fnv1a64`: FNV-1a 64 bit, offset basis `0xCBF29CE484222325`, prime `0x100000001B3`, chạy trên các byte UTF-8 của `soundID`, phép nhân tràn 64 bit.
- `slot`: chỉ số của lớp trong `mix.layers` tại lúc engine tạo bộ tạo âm (0…7). Nghe thử dùng `slot = 100`. Lớp đã chạy giữ seed cũ dù các lớp khác bị bỏ.
- `&+`, `&*`: cộng và nhân tràn 64 bit.
- Bộ tạo âm cần nhiều dòng ngẫu nhiên (trái, phải, sự kiện) thì tự tách seed con từ seed này bằng SplitMix64 (docs/04).

Giá trị kiểm tra cho unit test:

| soundID | slot | fnv1a64 | seed |
|---|---|---|---|
| `brown` | 0 | `0xEA78181E1CF48DCF` | `0xEA78181E1CF48DCF` (16895280519694290383) |
| `pink` | 0 | `0xBF30EC0DC5331C0D` | `0xBF30EC0DC5331C0D` (13776770804013538317) |
| `rain_light` | 1 | `0xDE0231DBF6DA95A8` | `0x7C39AB95762511BD` (8951374392796189117) |
| `user:3F2A9C1E-5B7D-4E8A-9C21-7D4E5F6A8B90` | 2 | `0x9E310974FA82B400` | `0xDA9FFCE7F917AC2A` (15753588094812007466) |

Hàm tính seed đặt ở `NoizeAudio` (nơi tạo `GeneratorConfig`), tên `LayerSeed.make(soundID:slot:)`.

## Đề xuất sửa hợp đồng — đã chốt

| # | Đề xuất | Quyết định |
|---|---|---|
| H1 | `AppSettings.dismissedHints` | Nhận |
| H2 | `MixState.sourceID`, `MixState.isEdited` | Nhận (Optional, file cũ vẫn đọc được) |
| H7 | `AppSettings.lastSleepMinutes`, `lastPomodoro`, `lastMeditation`, `lastBreathing` | Nhận, thêm `lastSleepFadeSeconds` |
| D1 | `StoreError` | Nhận, đã có trong Store.swift |
| D2 | `ImportedSound.loopSeconds` | Không nhận: engine đọc dần từ đĩa nên cả file là vòng lặp (01 R-F15-3) |
