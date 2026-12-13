# noize-ui-system (W1-UISYS)

## Đã làm
Token, 14 component dùng chung, RootView 5 tab + thanh tab nổi + mini player + ToastHost, DesignSystemGallery (`#if DEBUG`), PreviewData, 8 view chờ cho Đợt 2.

## Kiểm tra
- Máy đã có Xcode 27.2 nhưng chưa đồng ý license nên `xcrun` trần báo lỗi; dùng `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`.
- `xcodegen generate` + `xcodebuild ... -destination 'generic/platform=iOS Simulator' -derivedDataPath build/noize-ui-system build`: **BUILD SUCCEEDED**, không cảnh báo ở file của agent này (deployment target 16.0).
- Chưa chụp ảnh gallery (chưa có máy ảo/runtime iOS dùng được). Chưa chạy thử trên máy ảo: cử chỉ, VoiceOver, Giảm chuyển động chưa kiểm thực tế.
- Xem gallery: chạy app với tham số `-noizeGallery` (scheme Debug).

## File
- `App/DesignSystem/`: NoizeColor, NoizeFont, NoizeSpacing (+NoizeRadius, NoizeSize), NoizeMotion, NoizeHaptics, NoizeFormat, AppBackground, NoizeFloatingSurface, NoizePressStyle, AppModel+Appearance, DesignSystemGallery.
- `App/DesignSystem/Components/`: GlassCard, NoizeSlider, FilterChip (+FilterChipRow), NoizeSegmentedControl, SectionHeader, PlayButton, TimerRing, HzStepper, SoundTile, LayerChip, LayerRow, SceneCard, SymbolImage, ConfirmButton, WaveBars.
- `App/Shell/`: RootView, AppTab, FloatingTabBar, MiniPlayerBar, ToastHost, FeatureFlags.
- `App/Preview/`: PreviewData, PreviewStage.
- View chờ: Features/{Listen,Library,Frequency,Sessions,Saved,Settings,Onboarding,SleepScreen}.

## Cách dùng (cho agent Đợt 2)
Mọi màn: nền `AppBackground().ignoresSafeArea()`; chữ `.noizeFont(.role)`; màu `NoizeColor.*`; cỡ `NoizeSpacing/Radius/Size`; hoạt ảnh `.noizeAnimation(NoizeMotion.x, value:)` (tự giảm khi Giảm chuyển động); rung `NoizeHaptics.tap()...`; định dạng `NoizeFormat.*`.
- Thanh tab/mini player gắn bằng `safeAreaInset` trên TabView: ScrollView trong tab tự dừng phía trên thanh, KHÔNG tự cộng đệm thanh tab (cần kiểm trên máy; nếu thiếu thì báo lead).
- `GlassCard(padding:) { }`
- `NoizeSlider(value: Binding<Double>, range:, step:, scale: .linear/.logarithmic, detents:, tint:, isCompact:, onEditingChanged:, accessibilityLabel:, valueText:)`
- `FilterChip(title:isSelected:action:)`; `FilterChipRow(items:selection:title:)` (đặt trong cột lề 20, tự tràn mép)
- `NoizeSegmentedControl(items:selection:title:)`
- `SectionHeader("Tên", actionTitle:, action:)` (tự viết hoa)
- `PlayButton(isPlaying:isEnabled:progress:isSessionPaused:mixTitle:remainingText:isCompact:action:)`; `ModelPlayButton()` nối AppModel
- `TimerRing(progress:style: TimerRingStyle(kind:isBreak:) ,timeText:phaseLabel:subtitle:accessibilitySummary:diameter:)`
- `HzStepper(value:range:fineStep:onClamp:)` (`onClamp` trả chuỗi để đặt `model.toast`)
- `SoundTile(title:symbol:fallbackSymbol:categoryID:soundID:isActive:volume:needsHeadphones:isDimmed:onTap:onPreview:onDetail:)`, `SoundTile.importButton(isBusy:action:)`, `ModelSoundTile(sound:onDetail:)` (tự toggleLayer, mờ khi đủ 8 lớp, rung cảnh báo)
- `LayerChip(...)` / `ModelLayerChip(layer:onOpen:)`; `LayerRow(...)` / `ModelLayerRow(layer:onOpen:)`
- `SceneCard(scene:size: .compact/.regular, isActive:summary:action:)` / `ModelSceneCard(scene:size:)`
- `SymbolImage(name:fallback:)`; `WaveBars(color:count:barWidth:maxHeight:isAnimating:)`
- `ConfirmButton(dialogTitle:message:confirmLabel:action:) { label }` (confirmationDialog)
- `model.appearance(for: layer)` -> symbol/nhóm màu; `model.mixSummary`.
- Preview: `PreviewData.model(.threeLayersSleep/.empty/.eightLayers/.savedMixes)`, `PreviewData.catalog/scenes/importedSounds`, `PreviewStage`.

## Việc dở / lưu ý
- Chưa có sheet chuẩn (đầu sheet tiêu đề + "Xong") và ô tìm kiếm: không thuộc danh sách component; agent màn tự làm.
- RootView: Onboarding và Màn hình ngủ là lớp phủ ZStack (không fullScreenCover); SleepScreenView tự ẩn status bar.
- ToastHost chỉ hiện toast hoàn tác khi `undoLabel` đổi giá trị.
- Thanh tab ẩn khi bàn phím mở.

## Đề xuất hợp đồng
Đã ghi vào docs/CONTRACT-CHANGES.md: `undoToken`; cho phép dựng AppModel mẫu có imported/mix.title.
