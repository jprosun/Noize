# lead-wiring (W3-LEAD: nối AppModel thật)

Nhánh `wave3/lead-wiring`. Chưa commit. Không sửa `App/DesignSystem/`, `App/Shell/`, `App/Features/`, `Packages/`, `project.yml`.
Mọi thuộc tính, hàm và chữ ký cũ của `AppModel` giữ nguyên; chỉ thêm mới (ghi ở `docs/CONTRACT-CHANGES.md`, agent "lead-wiring (W3)").

## Đã làm

### File

- `App/AppModel.swift` (sửa): `didSet` cho `mix`, `savedMixes`, `importedSounds`, `settings`, `isSleepScreenPresented`. Thêm `init(catalog:scenes:engine:store:)`, `applyScene(_:autoplay:silent:)`. Các hàm cũ gọi sang phần nối thật.
- `App/Model/` (mới):
  - `AppModel+Persistence.swift`: nạp và lưu dữ liệu, file hỏng, backup và khôi phục, xóa dữ liệu.
  - `AppModel+Sessions.swift`: bốn phiên, đồng hồ 4 Hz, Now Playing.
  - `AppModel+Playback.swift`: phát và dừng, sự kiện engine, vòng đời app, idle timer.
  - `AppModel+Imports.swift`: nhập âm.
  - Kiểu phụ: `ActiveSession`, `AppModelWiring`, `StoreWriter`, `SessionHaptics`, `AudioFileInfo`, `AppText` (chuỗi toast theo bảng của 01), `AppLog`.

### Hành vi

- **live / preview:** `live()` dùng `NoizeAudioEngine()` + `FileStore()`; nạp catalog lỗi thì có toast `catalogError`; bản Debug log kết quả CatalogValidator. `preview()` vẫn dùng Mock, không có store.
- **Lưu trữ (05):**
  - Ghi trên hàng đợi `noize.store`, gộp lệnh ghi theo file (R-W-2/3); ghi lỗi thì toast, tối đa 1 lần mỗi 10 phút (R-W-4).
  - Mix gần nhất tự lưu 2 s sau lần đổi cuối. Áp bộ âm, áp mix đã lưu, xóa dữ liệu thì lưu ngay. Vào nền thì ghi hết, có `beginBackgroundTask`.
  - File hỏng: đổi thành `.broken`, dùng mặc định, toast "Không đọc được …" lúc mở app. File không đọc được: chỉ đọc, không ghi đè. `settings` hỏng mà còn mix thì giữ `onboardingDone = true`.
  - Lớp trỏ tới âm không còn: bỏ lớp, toast `missingSound`. Danh sách âm nhập hỏng: dựng lại từ thư mục `Imported/`.
  - Không có mix gần nhất thì dùng `lastSceneID`, rồi `sleep_deep`, rồi bộ âm đầu tiên.
- **Phiên (F09–F12, R-SES-1…6):**
  - Mỗi lúc một phiên; máy trạng thái tick 4 lần/giây (Timer ở mode `.common`). `SessionEvent` được đổi thành lệnh engine (hẹn nhỏ dần, chuông, cue thở). `session` và `sessionSpec` cập nhật theo.
  - Hẹn giờ ngủ: đếm ngược dừng theo mix (R-F09-3). Nhấn Phát lúc đang nhỏ dần thì hẹn lại (R-F09-10). `extendSession` tối đa 720 phút. Kết thúc khi nhận `.fadeOutCompleted`; quá 3 s chưa nhận thì tự dừng (R-F09-6).
  - Pomodoro: giờ nghỉ đổi sang bộ âm nghỉ, hết nghỉ trả lại mix (cả khi hủy). Mix gần nhất lưu mix tập trung, không lưu bộ âm nghỉ.
  - Thiền: `keepMixPlaying = false` thì dừng mix.
  - Bài thở: phát cue tiếng (R-F12-5); vào nền thì tạm dừng. Rung theo pha do `SessionRunView` lo, AppModel không rung (quyết định của lead).
  - Phiên xong lúc app ở nền: toast chờ đến khi app về trước.
- **Sự kiện engine (F01, F14):**
  - `isPlaying` lấy theo `engine.isPlaying` lúc xử lý sự kiện.
  - Gián đoạn: báo `interrupted` khi không tự phát lại. App khác chiếm âm thanh: dừng, không tự phát lại (R-F14-8). Rút tai nghe: `headphonesUnplugged`. Đổi route thì cập nhật `isHeadphoneRoute`. Media services reset: đặt lại cài đặt cho engine.
  - Phát lỗi: thử lại 1 lần sau 1 s, rồi toast `playFailed`. Mix rỗng thì tự dừng sau 1 s. Dừng quá 5 phút (không có Pomodoro hay thiền) thì `engine.stop()` (R-F01-8).
- **Lớp âm:** lớp nhóm `frequency` tối đa 60% (R-F06-2), kẹp ở `addLayer`, `replaceLayer`, `setLayerVolume`/`updateLayer` và khi áp bộ âm, mix đã lưu, nạp dữ liệu, hoàn tác. `updateLayer` mà `params` đổi (vd "Đặt lại lớp này" với `params = [:]`) thì gửi engine `catalog.resolvedParams`; mix vẫn lưu `params` rỗng (R-F04-9).
- **Nhập âm (F21):** URL từ fileImporter → `ImportedSoundManager` (chép file ở `Task.detached`) → `engine.registerImported` → `importedSounds`. Có đổi tên, xóa (xóa cả file), toast theo 01. Âm nhập được đăng ký với engine lúc cần lần đầu.
- **Backup / khôi phục:**
  - Xuất: `BackupCodec` ra thư mục tạm, tên file `Noize-sao-luu-YYYYMMDD.json`.
  - Nhập: mở security scope, giới hạn 5 MB. File hỏng hoặc bản mới hơn thì đặt toast rồi ném lỗi; thành công thì `restoreDone`.
  - `resetAllData` xóa cả file âm nhập.
- **Khác:**
  - Onboarding áp bộ âm theo mục đích, không tự phát.
  - Giữ màn hình sáng ở Màn hình ngủ theo `keepScreenOnInSleepScreen`; AppModel chỉ trả lại cờ idle timer do chính nó đặt.
  - `handleScenePhase`.
  - Bản Debug có "Phiên thử nhanh" (`secondsPerMinute = 1`).

## Cách kiểm

- `xcodegen generate`, rồi `xcodebuild … -destination 'generic/platform=iOS Simulator' -derivedDataPath build/lead-wiring build`: **BUILD SUCCEEDED**, không có cảnh báo biên dịch. Chỉ có dòng `appintentsmetadataprocessor … Metadata extraction skipped`, dòng này có từ trước.
- `tools/swift-test.sh lead-wiring`: xanh, 261 test (1 + 82 + 120 + 58), log ở `build/lead-wiring-test.log`.
- Máy ảo riêng `Noize-wiring-17` (iPhone 17, iOS 27.2, UDID 137D859A-…), build theo UDID, cài, mở app:
  - Mở app lần đầu: onboarding → "Bắt đầu" → tab Nghe. Mini player hiện "Ngủ sâu" (bộ âm dự phòng, đang dừng). Phát: log `Engine event: started`, render chạy (âm vẫn là stub im lặng trên nhánh này).
  - Tắt rồi mở lại app: log `Loaded data: 1 saved mixes, 0 imported, 4 layers`. Mix gần nhất "Thử lưu" giữ đúng âm lượng từng lớp. `settings.json` giữ `onboardingDone`, onboarding không hiện lại.
  - Kịch bản thử tạm (Debug, cờ chạy `-noizeWiringSmoke`; đã xóa trước khi bàn giao), kết quả đúng:
    - Phát/dừng, áp bộ âm, thêm lớp, lưu mix.
    - Pomodoro 2 chu kỳ: Tập trung → Nghỉ ngắn (đổi sang "Thác nước") → Tập trung (trả mix) → toast "Xong 2 chu kỳ tập trung.".
    - Thiền: Chuẩn bị → Đang thiền → toast. Bài thở: tạm dừng thì đóng băng thời gian, tiếp tục thì chạy tiếp.
    - Hẹn giờ ngủ: dừng thì đóng băng, phát thì chạy tiếp, gia hạn được, nhỏ dần → `.fadeOutCompleted` → dừng.
    - Hủy Pomodoro giữa giờ nghỉ thì trả mix. Áp mix đã lưu, xuất backup, xóa mix rồi hoàn tác: đều đúng.
- Sau khi lead giao thêm việc 7–9 (bỏ rung bài thở, kẹp âm lượng lớp tần số, đặt lại lớp): build generic và test chạy lại, xanh. Chưa chạy lại trên máy ảo (thay đổi nhỏ, phần UI liên quan nằm trên main).
- Lỗi tìm ra khi thử và đã sửa: `pause()` ngay sau `play()` bị `.playing(true)` cũ của engine ghi đè cờ phát (race trong engine, ghi ở CONTRACT-CHANGES). AppModel vá bằng `lastPauseRequestAt`.

## Quyết định

- Đổi pha hẹn giờ ngủ không rung. Pomodoro và thiền rung nhẹ khi đổi pha, trừ lúc bắt đầu.
- Idle timer: AppModel chỉ giữ cho Màn hình ngủ. Bài thở và SessionRunView tự đặt (code UI hiện có).
- Không gửi lặp lệnh "không có tiến độ" cho Now Playing (bài thở đổi pha mỗi vài giây).
- `.started` đến trong 2 s sau lệnh dừng của AppModel mà người dùng không muốn phát thì coi là sự kiện cũ và dừng lại. Nếu người dùng bấm Phát ở Control Center trong đúng 2 s đó thì lệnh bị bỏ qua (gần như không xảy ra).

## Việc dở / cho đợt sau

- Nhánh này còn giao diện placeholder (Nghe, Âm thanh, Phiên…), nên chưa bấm thử màn hình thật. Cần chạy lại sau khi gộp các nhánh UI.
- Đề xuất cho engine: (1) không tự phát lại sau `.otherAudioTookOver` (AppModel đang vá); (2) sửa race `.playing(true)` cũ (AppModel đang vá).
- Pomodoro `autoStartNext = false`: lúc chờ "Bắt đầu" pha kế ở nền, iOS có thể treo app (không còn chuông giữ engine).
- Engine âm thanh trên nhánh này là stub im lặng: chưa nghe được mix, chuông, cue thở thật.

## Chỉ kiểm được trên iPhone thật

- Hẹn giờ ngủ khi khóa màn hình: nhỏ dần, `.fadeOutCompleted`, chuông và cue đúng giờ khi app ở nền.
- Cuộc gọi, Siri, báo thức (gián đoạn); app khác chiếm âm thanh; rút tai nghe; đổi route Bluetooth.
- Now Playing và nút trên màn hình khóa, Control Center (phát/dừng, thanh tiến độ phiên).
- Media services reset, ghi dữ liệu khi vào nền hoặc bị tắt, giữ màn hình sáng ở Màn hình ngủ, rung (máy ảo không rung).
- Nhập file thật từ app Tệp (security scope, file lớn, iCloud chưa tải về), backup và khôi phục qua Tệp.
