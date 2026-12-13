# noize-core

## Đã làm
- `Catalog/CatalogValidator.swift`: `validate(_:scenes:) -> [String]` (CV-1…4, 6…18) và `warnings(_:)` (CV-20, chỉ cảnh báo). CV-5, CV-19 thuộc Audio/App. Catalog và scenes đóng gói cho kết quả rỗng.
- `Persistence/FileStore.swift` (+ `StoredFile.swift`, `AppSettingsRepair.swift`): JSON trong thư mục gốc tùy ý (mặc định Application Support/Noize), vỏ `schemaVersion`/`savedAt`/`data`, ghi nguyên tử (`.atomic` + file protection trên iOS), khóa nội bộ, hỏng thì đổi tên `.broken` rồi ném `StoreError.corrupted`, lỗi đĩa ném `.unreadable` và không đổi tên, schemaVersion mới hơn coi là hỏng, `AppSettings` đọc khoan dung (thiếu khóa lấy mặc định, enum lạ bị bỏ).
- `Persistence/BackupCodec.swift`: encode/decode `BackupFile` (`BackupError.invalid`, `.tooNew`, giới hạn 5 MB), `restoredSettings` (onboardingDone = true), `fileName(for:)`.
- `Persistence/ImportedSoundManager.swift`: chép vào `Imported/<UUID>.<đuôi>`, tên không trùng, giới hạn 200 MB / 4 giây / 60 phút / 50 âm / 10 file mỗi lần, dọn file thừa khi lỗi, `pruningMissing`, `rebuildList`, `delete`. Thời lượng do `durationOf` truyền vào (Foundation thuần, không AVFoundation).
- `Persistence/SavedMixRules.swift`: tên, biểu tượng, màu, giới hạn 100, sắp xếp, di chuyển, hoàn tác xóa, đếm lớp thiếu (F08).
- `Sessions/`: `SleepSession`, `PomodoroSession`, `MeditationSession`, `BreathingSession` (+ `SessionClock`), đều có `secondsPerMinute: Double = 60`. `SleepSession.extend(byMinutes:at:)` cho "+15 phút".
- Test: 120 test (10 suite) trong `Tests/NoizeCoreTests/`, thời gian giả lập (`Sim` trong `SessionTestSupport.swift`), không sleep thật.

## Lệnh test và kết quả
Máy hiện có `/Applications/Xcode.app` nhưng chưa đồng ý license nên `swift` mặc định báo lỗi; phải đặt `export DEVELOPER_DIR=/Library/Developer/CommandLineTools` trước lệnh.
- `tools/swift-test.sh noize-core --filter NoizeCoreTests`: 120 test, 120 pass, 0 fail.
- `tools/swift-test.sh noize-core` (toàn gói): xanh (NoizeAudio 1, NoizeCore 120, NoizeDSP 2, NoizeTools 2). Không có cảnh báo biên dịch mới.

## AC đã có test
- F08: AC-F08-1, AC-F08-2 (logic hoàn tác vị trí), AC-F08-3 (mix cuối qua FileStore); R-F08-1…4, 9, 10. AC-DATA-1, AC-DATA-2.
- F09: AC-F09-2, AC-F09-3, phần logic AC-F09-1 (lịch nhỏ dần phút 14, kết thúc phút 15), AC-F09-4 thuộc AppModel; R-F09-3, 8, 10.
- F10: AC-F10-1, AC-F10-2 (sự kiện switch/restore), phần logic AC-F10-3 (lịch chuông trước, dừng mix không ảnh hưởng); R-F10-2, 3, 5, 7, 8.
- F11: AC-F11-1, AC-F11-3, phần logic AC-F11-2; R-F11-2.
- F12: AC-F12-1, AC-F12-2 (mức máy trạng thái: tạm dừng giữ pha), AC-F12-3 (không phát sự kiện cue khi tắt cả âm báo và rung); R-F12-2, 4.
- F15 (logic): AC-F15-3, giới hạn kích thước, thời lượng, số lượng, tên.
- F18: AC-F18-1, AC-F18-2; R-F18-3, 5, 6.
- Không kiểm ở mức này (thuộc engine/UI/thiết bị): AC-F09-1 thực tế khóa máy, AC-F10-3, AC-F11-2 sai số giờ trên engine, AC-F15-1/2 (nối vòng, RAM).

## Quyết định thiết kế cần lead biết
- Hủy Pomodoro khi đang nghỉ có đổi bộ âm: phát `cancelBells` rồi `restorePreviousMix`.
- Bỏ qua pha khi đang tạm dừng: phiên chạy tiếp ở pha mới. Bỏ qua ở pha cuối: kêu 3 tiếng rồi `.finished`.
- `autoStartNext = false`: hết pha thì `isPaused = true`, nhãn "Sẵn sàng: {pha}"; `resume` là nút "Bắt đầu", lúc đó mới đổi bộ âm và chuông pha kế kêu ngay.
- `BreathingSession` chỉ phát `breathCue` khi `toneCues || haptics`; AppModel vẫn kiểm từng cờ khi phát âm và rung. Hủy/tạm dừng/tiếp tục bài thở không có sự kiện.
- `SleepSession.resume` khi đang ở pha nhỏ dần (chưa tạm dừng) thực hiện R-F09-10: `cancelFadeOut` + hẹn lại theo thời gian còn lại.
- Thiền: nhãn "Chuẩn bị" (remaining là số giây chuẩn bị) rồi "Đang thiền"; hẹn mọi chuông ngay khi bắt đầu; tạm dừng hủy, tiếp tục hẹn lại chuông còn lại.
- Nhãn hẹn giờ ngủ không có trong bảng chuỗi 01: dùng "Đang đếm" và "Đang nhỏ dần".
- `FileStore.save` đồng bộ; R-W-2 (hàng đợi `noize.store`) và R-W-3 (gộp ghi) là việc của AppModel.

## Việc dở
Không có việc dở trong phạm vi thẻ.

## Đề xuất hợp đồng
Đã ghi 3 dòng vào `docs/CONTRACT-CHANGES.md`: `extend` ngoài protocol; `AppSettings.init(from:)` dùng `decodeIfPresent`; lệch 3 giây (05) và 4 giây (01) của file nhập.

## Vấn đề cần lead
- Môi trường: license Xcode chưa được chấp nhận làm `swift`/`xcrun` thất bại nếu không đặt `DEVELOPER_DIR` về Command Line Tools; `tools/swift-test.sh` nên tự xử lý.
