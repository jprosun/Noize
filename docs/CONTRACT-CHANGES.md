# Đề xuất sửa hợp đồng

Agent ghi một dòng cho mỗi đề xuất; không tự sửa file hợp đồng. Lead điền cột Quyết định ở cổng và báo lại agent liên quan.

| Ngày | Agent | File hợp đồng | Đề xuất | Lý do | Quyết định của lead |
|---|---|---|---|---|---|
| 13/12/2026 | soạn đặc tả (01) | Models.swift | `AppSettings.dismissedHints`, `lastSleepMinutes`, `lastSleepFadeSeconds`, `lastPomodoro`, `lastMeditation`, `lastBreathing` | Lời nhắc một lần, nhớ cấu hình phiên | Nhận, đã sửa |
| 13/12/2026 | soạn đặc tả (01) | Models.swift | `MixState.sourceID`, `MixState.isEdited` | "(đã chỉnh)", "Lưu thay đổi" | Nhận, đã sửa |
| 13/12/2026 | soạn đặc tả (01, 02) | AppModel.swift | `undoLabel`, `undo()`, `overwriteSaved(id:)`, `extendSession(byMinutes:)`, `skipSessionPhase()`, `handleScenePhase(_:)`, `shouldShowHint`, `dismissHint`, `resetHints`, `addLayer(soundID:params:) -> UUID?`, `replaceLayer(id:with:)`, `sessionSpec`, `previewBell(_:)`, `activeSceneID`, `isHeadphoneRoute` | Nhu cầu nghiệp vụ và màn hình | Nhận, đã sửa |
| 13/12/2026 | soạn đặc tả (01) | Sessions.swift | `SessionMachine.skipPhase(at:)` | Bỏ qua pha Pomodoro | Nhận, đã sửa |
| 13/12/2026 | soạn đặc tả (05) | Store.swift | `StoreError` | Phân biệt file hỏng và lỗi đĩa | Nhận, đã sửa |
| 13/12/2026 | soạn đặc tả (05) | Models.swift | `ImportedSound.loopSeconds` | Hiện "dùng 10 phút đầu" | Không nhận: âm nhập đọc dần từ đĩa, cả file là vòng lặp |
| 13/12/2026 | soạn đặc tả (01, 03) | AudioContracts.swift | `isHeadphoneRoute`, `EngineEvent.routeChanged(headphones:)`, `EngineEvent.otherAudioTookOver`, `setNowPlayingProgress(elapsedSeconds:totalSeconds:)`, `registerImported` trả `TimeInterval`; nghe thử hạ mix 10 dB | Cảnh báo binaural, thông báo đúng, màn hình khóa | Nhận, đã sửa |
| 13/12/2026 | soạn đặc tả (03) | AudioContracts.swift | `remoteNextScene`, `remotePreviousScene` | Chuyển bộ âm từ màn hình khóa | Không nhận (R-F14-3); engine tắt hai nút |
| 13/12/2026 | soạn đặc tả (03, 04) | SharedEngineState, LayerChain | `beginBlock(rawSampleTime:frameCount:)`, `currentSampleTime`, `currentFadeLevel`; đồng hồ liên tục | Lịch fade và chuông đúng sau khi engine khởi động lại | Nhận, stub đã có |
| 13/12/2026 | soạn đặc tả (03) | Engines/BellVoice.swift | Stub BellVoice ở Đợt 0 | noize-engine biên dịch sớm | Nhận, thêm hằng `BellVoice.Kind`, `BellVoice.Cue` |
| 13/12/2026 | soạn đặc tả (03) | Assets | Ảnh `NowPlayingArtwork` | Màn hình khóa | Nhận, đã thêm |
| 13/12/2026 | soạn đặc tả (04) | Package.swift | Target C `CNoizeAtomics`; test target `NoizeToolsTests` (noize-qa) | Rào bộ nhớ không deprecated; test công cụ | Nhận, đã thêm |
| 13/12/2026 | soạn đặc tả (04, 04a, 04b, 04c) | API bắt buộc trong 04-DSP | `fnv1a64`, `Rng.derive`, `SineOsc(phase:)`, `ExpDecay.release`, `PoissonClock.nextIntervalSamples`, `VelvetNoise.setDensity`, `SoftClip.ceiling`, `RenderHarness(sampleRate:onBlock:)`, hàm đo chung trong Analysis | Dùng chung giữa các agent | Nhận, API đã cập nhật |
| 13/12/2026 | soạn đặc tả (04c) | API bắt buộc | Ngữ nghĩa `PartialBank.beatHz` = hai sine f ± beat/2 | Chuông xoay đập đúng | Nhận, 04-DSP đã sửa |
| 13/12/2026 | soạn đặc tả (04c) | API bắt buộc | `KarplusStrong.pluckAdditive`, `PrecisionSineOsc` | | Không nhận; ToneEngine tự viết dao động pha Double |
| 13/12/2026 | lead | 03, 04-DSP, 05 | Thống nhất seed của lớp: `fnv1a64(soundID) &+ UInt64(chỉ số lớp) &* 0x9E3779B97F4A7C15` | Các tài liệu nháp ghi khác nhau | Đã sửa |
| 14/12/2026 | lead | CLAUDE.md, mọi file test NoizeKit | Đổi XCTest sang Swift Testing; thêm `tools/swift-test.sh` | Máy chỉ có Command Line Tools, không có XCTest; Swift Testing chạy được và vẫn tương thích Xcode sau này | Đã sửa (Đợt 0) |
| 14/12/2026 | lead | 07 (cách làm song song) | Mỗi subagent làm trong git worktree riêng `../Noize-worktrees/<agent>` (nhánh `wave<N>/<agent>`), lead merge ở cổng | `swift test` biên dịch cả gói; làm chung một thư mục thì code dở của agent này làm vỡ build của agent khác | Đã áp dụng từ Đợt 1 |
| 14/12/2026 | noize-ui-system | AppModel.swift | Thêm `undoToken: Int` (tăng mỗi lần `captureUndo`) hoặc cho ToastHost quan sát được lần hoàn tác lặp cùng nhãn | `onChange(of: undoLabel)` không bắn khi hai thao tác liên tiếp có cùng nhãn ("Đã bỏ tất cả âm.") nên toast Hoàn tác không hiện lần hai | Nhận, đã thêm `undoToken` (cổng 1) |
| 14/12/2026 | noize-ui-system | AppModel.swift | `previewImported`/hàm dựng model mẫu có `importedSounds`, `mix.title` | Preview không đặt được vì `private(set)`; tạm dùng `saveCurrentMix` và `PreviewData.importedSounds` | Nhận, đã thêm `loadPreviewState(importedSounds:mixTitle:)` trong `#if DEBUG` |
| 14/12/2026 | noize-core | Sessions.swift | `extend(byMinutes:at:)` chỉ có trên `SleepSession` (không thuộc `SessionMachine`); AppModel giữ kiểu cụ thể hoặc thêm hàm vào protocol với mặc định rỗng | `extendSession(byMinutes:)` (R-F09-8) cần hẹn lại nhỏ dần | Nhận; Đợt 3 AppModel giữ kiểu `SleepSession` cụ thể |
| 14/12/2026 | noize-core | Models.swift | `AppSettings` thêm `init(from:)` dùng `decodeIfPresent` và giải mã enum khoan dung | Hiện FileStore vá bằng JSON trung gian (`AppSettingsRepair`); sửa trong model thì gọn hơn | Không nhận lúc này: `AppSettingsRepair` đã chạy và có test, tránh đổi model giữa chừng |
| 14/12/2026 | noize-core | 05 (ImportedSound), 01 (R-F15-2) | `durationSeconds` ghi "≥ 3" ở 05 nhưng 01 đòi tối thiểu 4 giây; noize-core dùng 4 (`ImportedSoundManager.minDurationSeconds`) | Hai tài liệu lệch nhau | Nhận 4 giây theo 01; đã sửa 05 |
| 14/12/2026 | noize-dsp | 03 §6 bước 4 (LayerChain) | Thêm `LayerChain.init(generator:sampleRate:maxFrames:calibrationGainDb:shared:seed:)`; init cũ giữ nguyên (seed 0); noize-engine truyền seed lớp | `RandomWalk` của animate cần `seed lớp ^ 0xA5A5` (03 dòng 329) để lớp khác nhau trôi khác nhau và xác định được |  Nhận; noize-engine truyền seed lớp theo công thức đã thống nhất |

| 14/12/2026 | lead | 04-DSP | `KarplusStrong.pluck` khởi tạo lại đường trễ (bỏ chữ "CỘNG" ở mô tả thuật toán) | 04-DSP tự mâu thuẫn; noize-dsp đã làm theo bản khởi tạo lại | Đã sửa 04-DSP |
| 14/12/2026 | lead | 03 ↔ 01, 05 | Chỗ 03 lệch với 01/05 (nghe thử: seed theo slot 100, bao 0,5/0,5 s, âm lượng `10^(gainDb/20)·defaultVolume²·masterGainFull`, dìm mix 0,2 s/trả 0,5 s; tiếp tục sau interruption fade 3 s; hủy hẹn giờ đang fade về mức đủ trong 1 s; Logger subsystem `noize`) | noize-engine báo mâu thuẫn và chọn tạm theo 01/05/CLAUDE.md | Nhận các lựa chọn của noize-engine; quy tắc: 01 (nghiệp vụ) và CLAUDE.md thắng 03 khi lệch |
