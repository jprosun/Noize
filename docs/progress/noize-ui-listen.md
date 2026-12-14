# noize-ui-listen (W2-LISTEN)

Tab Nghe, Màn hình ngủ, tab Đã lưu theo `docs/02` mục 6.1, 6.6, 6.7, gắn với `AppModel` (engine còn Mock nên chưa có âm nhưng trạng thái đúng).

## Đã làm

**`App/Features/Listen/`**
- `ListenView` (lời chào theo giờ, `PlayButton`, tên mix + dòng phụ, hàng "ĐANG PHÁT", "BỘ NHANH", hàng điều khiển). Bố cục `ViewThatFits` theo chiều dọc: cỡ thường → cỡ gọn → `ScrollView` (máy thấp). Đủ chỗ thì không cuộn (iPhone 15 Pro dùng cỡ gọn, vẫn không cuộn).
- `ListenHeaderView`, `ListenMixInfoView`, `ListenLayerRow` (LayerChip + chip "+" sang tab Âm thanh), `ListenSceneRow` (12 bộ, bộ của mục đích đã chọn lên trước), `ListenControlRow` (hẹn giờ · âm lượng tổng · Màn hình ngủ; từ Dynamic Type `accessibility1` xếp hai dòng), `ListenRoundButton`.
- `QuickSleepTimerSheet`: chip phút 15/30/45/60/90/120/"8 giờ" (mặc định `settings.lastSleepMinutes ?? 45`), phân đoạn nhỏ dần (mặc định theo `settings.lastSleepFadeSeconds`/`defaultFadeOutSeconds`, kéo về nấc gần nhất), "Bắt đầu hẹn giờ" (đang dừng thì `play()`), mix trống tắt nút kèm dòng giải thích; có phiên ngủ: "Còn mm:ss", "Thêm 15 phút", "Hủy hẹn giờ" (hỏi xác nhận, R-SES-6); đang có phiên khác thì hỏi "Kết thúc phiên “…” đang chạy?" (R-SES-1).
- `ListenText` (lời chào, quy tắc sắp 12 bộ, chuỗi dòng phụ, hậu tố "(đã chỉnh)"), `ListenTabInset`, `ListenSheetHeader`, `ListenPrimaryButton`, `ListenFlowLayout` (chip tự xuống dòng, `Layout` iOS 16).
- `LayerSheetLocal`: bảng chỉnh lớp tối giản (âm lượng, tắt tiếng, bỏ lớp) làm chỗ đứng cho `LayerSheet` của noize-ui-library.
- `ListenDebugHooks` (`#if DEBUG`): tham số khởi động để dựng trạng thái chụp ảnh (xem "Chụp ảnh").

**`App/Features/SleepScreen/`**: `SleepScreenView` (nền đen, vòng mờ 300, đồng hồ `display` `TimelineView(.everyMinute)`, dòng phụ "Còn n phút · tên mix", vạch tiến độ 150×2, gợi ý đáy tự ẩn sau 5 giây, chạm hiện điều khiển 10 giây rồi tự ẩn, vuốt xuống >120 pt hoặc "Thoát"), `SleepScreenControls`, `SleepScreenDevice`.
- Làm thêm theo `docs/01` F13: hạ độ sáng xuống `min(hiện tại, 0,2)` và trả lại khi thoát/vào nền (R-F13-4), dời đồng hồ ±8 pt mỗi phút chống lưu ảnh (R-F13-5), hết giờ hẹn khi màn đang mở thì hiện "Đã hết giờ hẹn · tắt lúc HH:mm" và trả lại chế độ tự khóa (R-F13-6).
- `isIdleTimerDisabled` đặt ngay trong view theo 02 mục 6.6 (`keepScreenOnInSleepScreen`). Thẻ W3-LEAD cũng ghi việc này: lead đừng đặt trùng.
- VoiceOver: điều khiển luôn hiện khi bật VoiceOver; cử chỉ `escape` để thoát.

**`App/Features/Saved/`**: `SavedView` (một `List`: đầu trang, "CỦA BẠN" có Sắp xếp/Xong + `EditMode`, vuốt trái Xóa / vuốt phải Sửa, kéo sắp xếp `moveSaved`, menu giữ lâu có thêm "Cập nhật bằng mix hiện tại" = `overwriteSaved`; rỗng; "GỢI Ý" theo mục đích), `SavedMixRow`, `SavedMixCard`, `SavedSceneGroup`, `SavedEmptyView`, `SavedText`, `SaveMixSheet`.
- `SaveMixSheet(mode: .new | .edit(SavedMix))`: tên ≤ 40 ký tự, 24 biểu tượng, 12 màu, xem trước. **noize-ui-library gọi `SaveMixSheet(mode: .new)` cho nút "Lưu mix" ở khay trộn** (`.sheet(item:)` với `SaveMixSheet.Mode`).
- "Lưu mix" mờ khi mix trống hoặc đủ 100 mix nhưng vẫn chạm được để hiện thông báo (`toast.emptyMixSave`, `toast.maxSaved`).
- Mix đã lưu thiếu âm nhập hiện " · Thiếu n âm" ở dòng phụ (R-F08-10).

## Build và ảnh
- `xcodegen generate` + `xcodebuild -project Noize.xcodeproj -scheme Noize -destination 'generic/platform=iOS Simulator' -derivedDataPath build/noize-ui-listen build`: **BUILD SUCCEEDED**, không cảnh báo (kiểm log).
- Máy ảo riêng đã tạo (iOS 27.2): `Noize-listen-small` = iPhone SE (3rd generation), `Noize-listen-61` = iPhone 15 Pro (6.1"). Đã tắt máy ảo khi xong, chưa xóa.
- Ảnh trong `docs/progress/screens/noize-ui-listen/` (JPEG đã thu nhỏ): `61-*` = 15 Pro, `se-*` = SE. Gồm Nghe (tối, sáng, mix trống, 8 lớp, Dynamic Type accessibility1, cuộn tới cuối trên SE), sheet hẹn giờ (chưa chạy và đang chạy, sáng), Màn hình ngủ (có/không điều khiển), Đã lưu (tối, sáng, cuộn tới cuối, đang sắp xếp, rỗng + thứ tự mục đích), SaveMixSheet.
- Đã thử trên máy ảo (thao tác thật): bắt đầu hẹn giờ 45 phút, "+15 phút", hủy hẹn giờ có hỏi; mở/thoát Màn hình ngủ (vuốt xuống), điều khiển tự ẩn sau 10 giây; lưu mix mới, vuốt Xóa + "Hoàn tác" (mix về đúng chỗ, AC-F08-2), Sửa, kéo đổi thứ tự; chạm Phát khi mix trống hiện thông báo (AC-F01-3); `purposes = [meditate, focus]` thì cả "Bộ nhanh" lẫn nhóm "Gợi ý" xếp Thiền, Tập trung lên đầu (AC-F07-1, AC-UI-14 phần Nghe).
- Chưa kiểm: VoiceOver thật, Giảm chuyển động, độ sáng 0,2 (không đo được trên máy ảo), ảnh sáng cho Màn hình ngủ (luôn đen), SE ở chế độ sáng cho Đã lưu, `accessibility2`.

### Chụp ảnh lại
```bash
xcrun simctl launch <udid> com.yourname.noize -noizeSkipOnboarding -noizeTheme light -noizeScenario saved -noizePurposes meditate,focus
```
(`-noizeScenario saved|empty|eight`; sau `empty`/`saved` có toast Hoàn tác 5 giây, đợi rồi chụp.)

## Đối chiếu AC-UI
| Mã | Kết quả |
|---|---|
| AC-UI-1 | Đạt ở cỡ mặc định trên 15 Pro và SE (SE cuộn, cuộn tới cuối thấy đủ hàng điều khiển). |
| AC-UI-2 | Nghe ở `accessibility1`: hàng điều khiển xuống hai dòng, cuộn được. Lỗi ở `SceneCard` cỡ gọn: chữ "Mưa mái tôn" đè lên biểu tượng (xem "Vấn đề cho lead"). |
| AC-UI-3 | Chữ dùng token đạt 4,5:1 theo bảng 02; riêng nhãn "45'" ở nút hẹn giờ đổi từ `playing` sang `accent` vì `playing` sáng chỉ ~3,4:1 trên nền trắng. Chưa đo bằng Accessibility Inspector. |
| AC-UI-4 | Nội dung cuối Nghe và Đã lưu nằm trên thanh tab nổi, kể cả khi mini player hiện (ảnh `*-scrolled-end`). |
| AC-UI-9 | Mini player hiện ở Đã lưu khi mix có lớp, không hiện ở Nghe (RootView). |
| AC-UI-10 | Đạt: nền đen, chữ đỏ cam, không thanh trạng thái, điều khiển hiện khi chạm và tự ẩn sau 10 giây, vuốt xuống thoát. |
| AC-UI-12 | Nhãn/giá trị VoiceOver đặt đủ trong code (nút Phát dùng `ModelPlayButton`, slider có nhãn + giá trị %); chưa nghe thử bằng VoiceOver. |
| AC-UI-13 | Mọi biểu tượng qua `SymbolImage` có đường lùi. |
| AC-UI-15 | Giữ vị trí cuộn do `TabView` (không dựng lại); chưa thử riêng. |
| AC-UI-16 | Không có `.engine.` trong 3 thư mục. |

AC nghiệp vụ liên quan: AC-F01-3, AC-F07-1, AC-F07-3 (Hoàn tác do ToastHost), AC-F08-1 (phần giao diện), AC-F08-2, AC-F13-1/-2 (code; chưa đo trên máy thật), AC-F09-4 (hỏi `confirm.replaceSession` khi đang có phiên khác).

## Vấn đề cho lead (không thuộc thư mục của tôi)
1. **`FloatingTabBar` không đổi mục đang chọn.** Chạm "Phiên"/"Đã lưu": nội dung đổi đúng nhưng vòng sáng vẫn ở "Nghe". Lỗi có cả khi bỏ `@SceneStorage` trong view của tôi (đã thử). Nghi `tabSelection` là `Binding` bắt bản sao cũ của `RootView`: nên truyền giá trị `tab` và closure `onSelect` thay vì `Binding`.
2. **`safeAreaInset` ở `RootView` không truyền xuống nội dung từng tab** (iOS 27.2 máy ảo): nội dung bị thanh tab che. Tôi tự bù bằng `ListenTabInset` (đo vùng an toàn dưới có sẵn rồi chỉ bù phần thiếu, nên vẫn đúng nếu iOS 16 có truyền). Agent tab khác (Âm thanh, Tần số, Phiên) cần làm tương tự; `ListenTabInset.bottomPadding(measuredSafeBottom:showsMiniPlayer:)` dùng lại được.
3. `SceneCard` cỡ thường: huy hiệu hẹn giờ ngủ hiện "1 giờ" (`minutesText(60)`) trong khi 02 mục 4.13 ghi "60 phút"; cỡ gọn ở Dynamic Type `accessibility1` (bị kẹp `xxLarge`) chữ tên 2 dòng đè lên biểu tượng.
4. Tab bar ở `accessibility1`: nhãn "Âm thanh" bị cắt thành "Âm t…".

## Việc dở
- Thay `LayerSheetLocal(layerID:)` bằng `LayerSheet` của noize-ui-library khi merge (một chỗ: `ListenView`, có `TODO(contract)`); sau đó xóa `LayerSheetLocal.swift`.
- Nút gợi ý hẹn giờ của bộ âm (R-F07-6, "Hẹn giờ 60 phút") chưa làm: 02 mục 6.1 không chừa chỗ ở tab Nghe. Thẻ cỡ thường ở Đã lưu chỉ hiện huy hiệu, chưa bấm được.
- `ListenDebugHooks` chỉ có ở Debug; lead có thể giữ cho QA hoặc xóa file và dòng `#if DEBUG` trong `ListenView`.

## Đề xuất hợp đồng
Đã ghi vào `docs/CONTRACT-CHANGES.md` (4 dòng):
1. `play()` khi mix trống tự đặt `toast.emptyMix`, không đổi `isPlaying` (hiện `ListenView` tự đặt toast, `TODO(contract)`).
2. 02 mục 6.1 (12 bộ nhanh) lệch 01 R-F07-3 (8 bộ); đang làm theo 02.
3. `moveSaved` dùng chỉ số trong mảng: khi nạp từ FileStore phải sắp mảng theo `sortIndex`.
4. `clearMix()` nên đặt lại `mix.title = "Mix của bạn"` (hiện tab Nghe vẫn hiện tên bộ cũ với mix trống).
