# noize-ui-sessions (W2-SESSIONS)

## Đã làm

**Tab Phiên** (`App/Features/Sessions/`)
- `SessionsView`: đầu trang, băng "Đang chạy" (nút Mở), lưới 2 × 2 `SessionKindCard`, 4 sheet thiết lập (`.sheet(item:)`), màn chạy bằng `.fullScreenCover`. Sheet đóng hẳn (`onDismiss`) rồi mới mở màn chạy hoặc Màn hình ngủ (luật "mỗi lúc một sheet").
- `SleepSetupSheet`, `PomodoroSetupSheet`, `MeditationSetupSheet`, `BreathingSetupSheet` trên khung `SessionSetupScaffold` (tiêu đề + "Xong", nút "Bắt đầu" ở chân, hộp xác nhận "Kết thúc phiên “…” đang chạy?" → `cancelSession()` rồi bắt đầu, R-SES-1). Giá trị ban đầu lấy từ `settings.last*`. Bài thở có thêm mẫu "Tùy chỉnh" (R-F12-1).
- `SessionRunView`: TimerRing (ngủ, tập trung, thiền) hoặc `BreathingOrb` (thở); chấm chu kỳ Pomodoro; Tạm dừng/Tiếp tục/"Bắt đầu" (khi Pomodoro chờ pha kế); Bỏ qua pha; Kết thúc có xác nhận (bài thở thì hủy ngay, R-F12-10); chevron thu màn mà phiên vẫn chạy; thiền nền #05070F, tự ẩn nút sau 10 giây, chạm hiện lại; trạng thái "Xong phiên" khi `model.session` thành nil mà người dùng không bấm Kết thúc; bài thở giữ màn hình sáng (R-F12-8), rung `breath()` khi đổi pha và `breathing.haptics` bật.
- `BreathingOrb`: tỉ lệ 0,55 ↔ 1,0 easeInOut theo `breathPhase` + thời lượng pha trong `sessionSpec?.breathing?.pattern`; tạm dừng thì đứng lại; Giảm chuyển động thì đứng yên 0,8 + vòng tiến độ 4 pt; đọc thông báo VoiceOver khi đổi pha.

**Cài đặt** (`App/Features/Settings/`): `NavigationStack` + `Form` đủ các nhóm trong 02 mục 6.8 (Âm thanh, Giao diện, Mục đích, Dữ liệu, Sức khỏe, Về Noize) và nhóm Debug "Phiên thử nhanh" (`#if DEBUG`, gắn `model.fastSessions`). Sao lưu = bảng chia sẻ hệ thống (`UIActivityViewController`), khôi phục = `fileImporter([.json])` + xác nhận, xóa toàn bộ = hai lớp xác nhận (chuỗi `confirm.resetAll1/2` của 01).

**Lần đầu mở** (`App/Features/Onboarding/`): 3 bước, chỉ chuyển bằng nút. Bước 1 lưới 7 mục đích có số thứ tự chạm; bước 2 tối đa 6 `SceneCard` (2 bộ đầu mỗi mục đích), chạm là `applyScene` nghe ngay; bước 3 ba mẹo. "Bỏ qua" nạp `sleep_deep` (R-F17-2). "Bắt đầu" dừng phát rồi `completeOnboarding` để tab Nghe ở trạng thái Dừng (AC-F17-1).

## Kiểm tra
- `xcodegen generate` + `xcodebuild -project Noize.xcodeproj -scheme Noize -destination 'generic/platform=iOS Simulator' -derivedDataPath build/noize-ui-sessions build` (DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer): **BUILD SUCCEEDED**, không cảnh báo ở file của mình (chỉ còn dòng "Metadata extraction skipped… AppIntents" có sẵn).
- Rà mã: không có `.engine.` trong `App/Features/` (AC-UI-16), không force unwrap, không API iOS 17.
- Chạy trên máy ảo **Noize-sessions-17e** (iPhone 17e, iOS 27.2): đi hết onboarding 3 bước; mọi sheet; bắt đầu, tạm dừng, thu màn, kết thúc của cả 4 loại phiên; hộp xác nhận thay phiên; thiền tự ẩn nút sau 10 giây; trạng thái "Xong phiên"; đổi giao diện Sáng ngay trong Cài đặt. Cỡ chữ `accessibility1` (Dynamic Type) đã kiểm 6 màn.
- Ảnh: `docs/progress/screens/noize-ui-sessions/` (34 ảnh JPEG nửa độ phân giải, hậu tố `-17e`, tối và sáng; `a11y1-*` là cỡ chữ lớn). Ảnh Cài đặt chụp trước khi nới đệm dọc hàng từ 2 lên 6 pt nên hàng hơi sát hơn bản cuối.
- **Chưa làm:** máy iPhone 17 (cỡ lớn) — công cụ điều khiển máy ảo hỏi quyền truy cập và người dùng chưa trả lời, trong khi máy chỉ đủ bộ nhớ cho một máy nữa nên không boot ngoài. Không chụp ở iPhone SE (runtime không có). Chưa thử VoiceOver, Giảm chuyển động, rung trên thiết bị thật. Màn "Cài đặt" lúc chụp mở bằng một nút debug tạm đã gỡ (tab Nghe của ui-listen chưa có nút bánh răng).

## Chỗ 01 và 02 lệch nhau, đã chọn
- Bắt đầu thay phiên: tiêu đề theo 02 ("Kết thúc phiên “…” đang chạy?"), nút "Kết thúc và bắt đầu" của 01.
- Xóa toàn bộ dữ liệu: chuỗi hai bước theo 01 (`confirm.resetAll1/2`), không theo 02.
- Bài thở: Kết thúc hủy ngay không hỏi (01 R-SES-6/R-F12-10), các phiên khác hỏi xác nhận.
- Lần đầu mở: giữ 7 ô mục đích và 3 bước theo 02 (01 ghi 6 ô và bước chào); "Tần số" luôn đứng cuối thứ tự (R-F17-4); "Bỏ qua" nạp `sleep_deep` (R-F17-2) thay vì `startScene: nil`.
- Phạm vi: Giới hạn âm lượng 30–100% bước 5% (nấc 10%); Nhỏ dần mặc định có đủ 10 giây, 30 giây, 1, 2, 3, 5, 10 phút; bước chuẩn bị thiền 0/10/30/60 giây (02) cộng giá trị cũ nếu khác; chuông giữa lọc theo thời lượng (< số phút). Pomodoro dùng Stepper theo bước của 02 (tập trung 10–90 bước 5…), không có nút nhanh 15/25/45… của 01.
- Pomodoro: `cycle` của core giữ nguyên số chu kỳ trong lúc nghỉ, nên chấm chu kỳ coi nhãn chứa "Nghỉ" là chu kỳ hiện tại đã xong.
- Sao lưu dùng bảng chia sẻ (02/01) chứ không `fileExporter`.
- Chữ trong quả cầu thở dùng màu tối #0E1330 thay vì trắng (trắng trên #6EE7D8 chỉ ~1,6:1, trượt AC-UI-3).

## Lỗi đã gặp và sửa khi chụp
- Đổi sang Sáng trong sheet Cài đặt: cửa sổ đổi nhưng sheet vẫn tối → `SettingsView` tự áp `.preferredColorScheme(settings.theme)`.
- Chấm "chưa tới" `#FFFFFF33` vô hình ở nền sáng → `NoizeColor.dotIdle` (khai báo trong `SessionDisplay.swift`).
- Cỡ chữ `accessibility1`: dãy chip tràn khỏi thẻ (layout trả bề rộng dòng dài nhất thay vì bề rộng được đề nghị) và ô onboarding cắt chữ → đã sửa cả hai.

## Việc dở / lưu ý
- Cài đặt: chưa có kéo đổi thứ tự mục đích (01 R-F16-1 có, 02 chỉ nói chọn nhiều); "To dần khi bắt đầu" chỉ có 0, 1, 3, 5, 10 giây theo 02 (01 cho bước 0,5 giây từ 0 đến 10); giá trị lẻ đã lưu vẫn hiện được.
- Hộp xác nhận khôi phục chưa có ngày của bản sao lưu (`confirm.restore` của 01) vì view không đọc file; dùng câu của 02.
- Bài thở ở chế độ "Phiên thử nhanh": mỗi pha co còn 1/60 thời lượng nhưng quả cầu vẫn lấy thời lượng trong `pattern`; mỗi lần đổi pha nó chuyển hướng giữa chừng, nhìn vẫn đúng pha nhưng không mượt.
- Toast "Các lời nhắc sẽ hiện lại." do view đặt khi bấm "Hiện lại các lời nhắc" (R-F16-3), ngoài ba chuỗi 02 cho phép.
- `PurposeInfoLocal` (Settings) thay `App/DesignSystem/PurposeUI.swift` chưa có.

## Đề xuất hợp đồng
Đã ghi vào `docs/CONTRACT-CHANGES.md` (5 dòng): `PurposeUI.swift`; `applyScene` không hiện toast Hoàn tác khi ở onboarding; xem ngày bản sao lưu trước khi khôi phục; rung bài thở nên do một bên lo; `sessionSecondsPerMinute` cho hoạt ảnh quả cầu.

## Cần AppModel Đợt 3 làm đúng (view dựa vào)
- `session.phaseLabel`: Pomodoro chờ pha kế bắt đầu bằng "Sẵn sàng" (nút đổi thành "Bắt đầu"); pha nghỉ chứa "Nghỉ"; thiền "Chuẩn bị"/"Đang thiền".
- `sessionSpec` đặt cùng lúc hoặc trước `session` (quả cầu và câu "Xong phiên" đọc `sessionSpec?.breathing`, `.pomodoro`, `.meditation`).
- Khi phiên tự kết thúc: `session = nil` (cùng `sessionSpec`) — màn chạy đang mở sẽ hiện "Xong phiên". Hủy do người dùng bấm Kết thúc cũng `session = nil` nhưng view đã đặt cờ nên không hiện.
- Thiền với `keepMixPlaying == false`: view gọi `pause()` sau `startMeditation`; engine vẫn phải chạy im lặng để chuông kêu (R-SES-5).
- Bài thở: AppModel tạm dừng khi vào nền (`handleScenePhase`); view chỉ hiện nút "Tiếp tục".
