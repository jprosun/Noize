# noize-ui-listen (W2-LISTEN)

Tab Nghe, Màn hình ngủ, tab Đã lưu theo `docs/02` mục 6.1, 6.6, 6.7, gắn với `AppModel` (engine còn Mock nên chưa có âm nhưng trạng thái đúng).

## Đã làm

**`App/Features/Listen/`**
- `ListenView` (lời chào theo giờ, `PlayButton`, tên mix + dòng phụ, hàng "ĐANG PHÁT", "BỘ NHANH", hàng điều khiển). Bố cục `ViewThatFits` theo chiều dọc: cỡ thường → cỡ gọn → `ScrollView` (máy thấp). Đủ chỗ thì không cuộn (iPhone 15 Pro dùng cỡ gọn, vẫn không cuộn).
- `ListenHeaderView`, `ListenMixInfoView`, `ListenLayerRow` (LayerChip + chip "+" sang tab Âm thanh), `ListenSceneRow` (12 bộ, bộ của mục đích đã chọn lên trước), `ListenControlRow` (hẹn giờ · âm lượng tổng · Màn hình ngủ; từ Dynamic Type `accessibility1` xếp hai dòng), `ListenRoundButton`.
- `QuickSleepTimerSheet`: chip phút 15/30/45/60/90/120/"8 giờ" (mặc định `settings.lastSleepMinutes ?? 45`), phân đoạn nhỏ dần (mặc định theo `settings.lastSleepFadeSeconds`/`defaultFadeOutSeconds`, kéo về nấc gần nhất), "Bắt đầu hẹn giờ" (đang dừng thì `play()`), mix trống tắt nút kèm dòng giải thích; có phiên ngủ: "Còn mm:ss", "Thêm 15 phút", "Hủy hẹn giờ" (hỏi xác nhận, R-SES-6); đang có phiên khác thì hỏi "Kết thúc phiên “…” đang chạy?" (R-SES-1).
- `ListenText` (lời chào, quy tắc sắp 12 bộ, chuỗi dòng phụ, hậu tố "(đã chỉnh)"), `ListenSheetHeader`, `ListenPrimaryButton`, `ListenFlowLayout` (chip tự xuống dòng, `Layout` iOS 16).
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
Các lỗi ở Shell/DesignSystem tôi nêu lúc đầu đã được sửa ở lượt sau, xem mục "Sửa khung app". Còn lại: tab bar ở `accessibility1` đã giới hạn `xxLarge`.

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

## Sửa khung app (lượt 2, lead cho phép sửa `App/Shell/` và `App/DesignSystem/`)
Build xanh, không cảnh báo (`xcodebuild ... generic/platform=iOS Simulator`). Chụp lại trên `Noize-listen-small` (SE) và `Noize-listen-61` (15 Pro), ảnh `fix-*.jpg` trong `docs/progress/screens/noize-ui-listen/`.

1. **Thanh tab không đổi mục chọn.** `RootView.tabSelection` bắt bản sao cũ của `RootView` nên thanh tab đọc giá trị cũ. Nay dựng `Binding` từ `$tabRaw`. Kiểm: chạm Phiên, Đã lưu thì vòng sáng chạy theo (`fix-se-sessions-tabbar-highlight`, `fix-61-sessions-tabbar-highlight`).
2. **Nội dung bị thanh tab che.** `safeAreaInset` đặt ngoài `TabView` không truyền xuống view của tab; đặt `safeAreaInset` trong từng tab thì lộ nền đen ở đáy (đã thử cả hai). Cách chọn: thanh tab và mini player thành `overlay` của `TabView`; `RootView` đặt `\.tabContentInset` cho từng tab (`App/Shell/TabBarMetrics.swift`: thanh 66 + khe 4/12 + 12, cộng mini player 58 + 12 nếu hiện, về 0 khi bàn phím mở). Nội dung cuộn của tab gọi `.noizeTabBottomInset()` ở cuối (ScrollView) hoặc đọc `@Environment(\.tabContentInset)` (List). Đã bỏ `ListenTabInset.swift`; áp cho Nghe, Đã lưu và `SessionsView` (một dòng thay `.padding(.bottom, md)`). **Tab Âm thanh, Tần số (noize-ui-library) phải làm tương tự**; tab Âm thanh chỉ cộng thêm chiều cao khay trộn. Kiểm: `fix-se-listen-scrolled-end`, `fix-se-saved-end-badges`, `fix-61-saved-end-miniplayer`.
3. **`SceneCard`.** Huy hiệu ngủ ghi "60 phút" (không "1 giờ"); kích thước thẻ nhân theo Dynamic Type bằng `@ScaledMetric` (đặt trong `SceneCardFace` bên trong `.dynamicTypeSize(...xxLarge)`) và biểu tượng nằm trong `VStack` cùng chữ nên không đè nhau (`fix-61-listen-ax1`). Thanh tab cũng bị giới hạn `xxLarge` và co chữ 0,8 để "Âm thanh" không bị cắt.
4. **`App/DesignSystem/PurposeUI.swift`**: `extension Purpose { displayName, shortName, symbol, fallbackSymbol, static frequencyLast(_:) }` theo 02 mục 6.8. Đã bỏ `PurposeInfoLocal.swift` (Settings, Onboarding gọi `purpose.displayName`...) và `SavedText.groupTitle` (nay `purpose.shortName`). Settings còn mở và hiện đúng 7 mục đích (`fix-61-settings-purposes`).

**Bẫy cần biết (đã mất thời gian):** đọc `UIApplication.shared...windows[].safeAreaInsets` ngay trong `body` của `RootView` làm `RootView` ngừng dựng lại khi `model` đổi (Lần đầu mở không biến mất sau `completeOnboarding`). `TabBarMetrics` vì thế nhận `homeInset` từ `GeometryReader` ở `RootView`. `FloatingTabBar` có thêm tham số `bottomGap` (mặc định 4).

Kiểm nhanh: tab Phiên (4 thẻ, mini player, không bị thanh tab che) và Cài đặt (mở từ bánh răng, nhóm "Mục đích của bạn" hiện tên và biểu tượng từ `PurposeUI`) vẫn đúng. Chưa kiểm lại các màn khác của ui-sessions (sheet thiết lập, màn chạy phiên, Lần đầu mở đủ 3 bước).
