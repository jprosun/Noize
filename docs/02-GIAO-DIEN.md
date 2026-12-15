# Noize · Giao diện

Giao diện Noize theo hướng "Đêm yên" đã duyệt: nền xanh chàm tối, thẻ kính mờ, bo góc mềm, ít chữ, nhiều biểu tượng, 5 tab dưới đáy. File này là nguồn duy nhất về giao diện cho bốn agent UI. Số đo tính bằng pt trên màn hình rộng 390 pt (iPhone 15 Pro rộng 393, iPhone SE 375); bố cục co giãn theo chiều ngang, không cố định tọa độ tuyệt đối.

Mọi view chỉ đọc thuộc tính `@Published` của `AppModel` và gọi hàm của `AppModel` (xem `App/AppModel.swift`). View không gọi engine, không đọc ghi file. Trạng thái thuần giao diện (tab đang chọn, chế độ Đơn giản/Nâng cao, sheet đang mở) giữ bằng `@State`, `@SceneStorage` hoặc `@AppStorage` với khóa bắt đầu bằng `ui.`.

## 1. Nguyên tắc và mockup

- Mockup hướng: `design/mockups/phac-thao-1.jpg` (Nghe, Âm thanh) và `design/mockups/phac-thao-2.jpg` (Tần số, Màn hình ngủ). Lấy màu, bo góc, mật độ từ đó; số liệu chính xác lấy từ file này.
- Tối mặc định. Giao diện sáng dùng cùng bố cục, đổi bảng màu (mục 3.1). Màn hình ngủ luôn nền đen.
- Một màn hình, một việc chính. Nút chính to, rõ; thao tác phụ nằm trong sheet.
- Mọi thao tác đổi âm có phản hồi ngay: âm đổi trong 0,1 giây, giao diện đổi cùng lúc, có rung nhẹ nếu bật.
- Chỉ dùng API có từ iOS 16.0. Cấm: `@Observable`, SwiftData, `.sensoryFeedback`, `ContentUnavailableView`, `.symbolEffect`, `.scrollTargetBehavior`, `.containerRelativeFrame`, `onChange` hai tham số, macro `#Preview` (dùng `PreviewProvider`), TipKit, `presentationBackground` và `presentationCornerRadius` (có từ iOS 16.4).

Khác biệt so với mockup:

| Mockup | Bản làm thật |
|---|---|
| 4 tab | 5 tab: Nghe, Âm thanh, Tần số, Phiên, Đã lưu |
| Trộn tối đa 4 lớp, "20 âm" | Tối đa 8 lớp (`MixState.maxLayers`); 87 âm trong 10 nhóm, đếm từ catalog |
| Bộ lọc 4 nhóm | 10 nhóm theo catalog, thêm nhóm "Của bạn" cho âm nhập |
| Mọi ô tiếng ồn cùng một biểu tượng | Ô tiếng ồn màu hiện ô tròn màu riêng của từng loại (mục 3.3) |
| Hàng "Khoét ù tai · Bản 2" | Ẩn trong Bản 1 (`FeatureFlags.tinnitus = false`) |
| Nút Phát luôn có vòng tiến độ | Vòng tiến độ chỉ hiện khi có phiên; không có phiên chỉ còn vòng nền |

## 2. Phân việc giữa bốn agent UI

| Phần | Thư mục, file | Agent | Đợt |
|---|---|---|---|
| Token, nền, định dạng số, rung | `App/DesignSystem/` | noize-ui-system | 1 |
| Thành phần dùng chung: GlassCard, NoizeSlider, FilterChip, NoizeSegmentedControl, SectionHeader, PlayButton, TimerRing, HzStepper, SoundTile, LayerChip, LayerRow, SceneCard, SymbolImage, ConfirmButton | `App/DesignSystem/Components/` | noize-ui-system | 1 |
| RootView, FloatingTabBar, MiniPlayerBar, ToastHost, FeatureFlags | `App/Shell/` | noize-ui-system | 1 |
| Dữ liệu mẫu cho Preview | `App/Preview/PreviewData.swift` | noize-ui-system | 1 |
| Tab Nghe, sheet hẹn giờ nhanh, Màn hình ngủ | `App/Features/Listen/`, `App/Features/SleepScreen/` | noize-ui-listen | 2 |
| Tab Đã lưu, SaveMixSheet | `App/Features/Saved/` | noize-ui-listen | 2 |
| Tab Âm thanh, SoundDetailSheet | `App/Features/Library/` | noize-ui-library | 2 |
| MixerTray, LayerSheet | `App/Features/Mixer/` | noize-ui-library | 2 |
| Tab Tần số, EQGraph, EQResponse, preset EQ, thẻ âm tần số | `App/Features/Frequency/` | noize-ui-library | 2 |
| Tab Phiên, sheet thiết lập, màn chạy phiên, BreathingOrb | `App/Features/Sessions/` | noize-ui-sessions | 2 |
| Cài đặt | `App/Features/Settings/` | noize-ui-sessions | 2 |
| Lần đầu mở | `App/Features/Onboarding/` | noize-ui-sessions | 2 |

Agent Đợt 2 không sửa `App/DesignSystem/` hay `App/Shell/`. Cần thêm biến thể cho một thành phần dùng chung thì ghi vào `docs/CONTRACT-CHANGES.md`; trong lúc chờ, tự làm bản riêng trong thư mục của mình và đặt tên có hậu tố `Local`.

## 3. Design tokens

### 3.1 Màu

Khai báo trong `App/DesignSystem/NoizeColor.swift` dạng `enum NoizeColor` với thuộc tính tĩnh trả `Color`, tự đổi theo `ColorScheme` (dùng `Color(uiColor: UIColor { trait in ... })`). Hex có 8 chữ số là RRGGBBAA.

| Token | Tối | Sáng | Dùng cho |
|---|---|---|---|
| `bgTop` | #0A0E1F | #F7F8FC | Nền, điểm đầu gradient dọc |
| `bgMid` | #121836 | #F1F2F9 | Nền, 60% chiều cao |
| `bgBottom` | #151B38 | #ECEEF7 | Nền, điểm cuối |
| `glowTop` | #5C60DC8C | #4F5BD51F | Quầng sáng tròn ở đỉnh nền |
| `glowBottom` | #5EEAD41A | #0E9F8E14 | Quầng sáng góc dưới phải |
| `surface` | #FFFFFF0F | #FFFFFF | Thẻ kính, ô âm, chip |
| `surfaceFloating` | #1E2346B8 | #FFFFFFD9 | Thanh tab, khay trộn, mini player (đặt trên lớp vật liệu mờ) |
| `surfaceSolid` | #1B2040 | #FFFFFF | Thay `surfaceFloating` khi bật Giảm độ trong suốt |
| `border` | #FFFFFF17 | #1C203314 | Viền 1 pt của thẻ |
| `textPrimary` | #EEF0FF | #1C2033 | Chữ chính |
| `textSecondary` | #9AA3C7 | #666D86 | Chữ phụ, nhãn mục |
| `textTertiary` | #6B7398 | #8A90A8 | Chữ gợi ý trong ô nhập; không dùng cho nội dung phải đọc |
| `accent` | #8C9BFF | #4F5BD5 | Nhấn chính, tab đang chọn, nút chính |
| `accentPressed` | #7A89F5 | #4350C4 | Nút chính khi nhấn |
| `onAccent` | #0E1330 | #FFFFFF | Chữ và biểu tượng trên nền `accent` |
| `playing` | #6EE7D8 | #0E9F8E | Đang phát, pill "Trộn n/8", cột sóng |
| `warning` | #FFB86B | #C26A00 | Cảnh báo âm lượng, đủ 8 lớp |
| `error` | #FF7A85 | #D92D3A | Lỗi |
| `chipSelectedBg` | #EEF0FF | #1C2033 | Nền chip lọc đang chọn |
| `chipSelectedText` | #141936 | #FFFFFF | Chữ chip lọc đang chọn |
| `sleepRed` | #FF6B4A | #FF6B4A | Chữ Màn hình ngủ (luôn trên nền đen) |
| `scrim` | #04061099 | #1C203333 | Vùng bị cắt trong đồ thị, lớp phủ sau hộp thoại |

Gradient nút Phát (cả hai giao diện): tròn, tâm ở 35% ngang và 28% dọc, #B3BCFF → #8391FF (38%) → #5A4CE4 (100%). Gradient vòng tiến độ: tuyến tính chéo #6EE7D8 → #8C9BFF.

### 3.2 Màu nhóm âm

Giao diện tối lấy đúng `colorHex` của nhóm trong catalog. Giao diện sáng dùng bản đậm hơn để biểu tượng đủ tương phản trên nền trắng. Hàm: `NoizeColor.category(_ id: String) -> Color`.

| Nhóm (`id`) | Tối (catalog) | Sáng |
|---|---|---|
| noise | #A78BFA | #7C3AED |
| rain | #60A5FA | #2563EB |
| water | #2DD4BF | #0D9488 |
| wind_fire | #FB923C | #EA580C |
| nature | #4ADE80 | #16A34A |
| home | #38BDF8 | #0284C7 |
| travel | #FACC15 | #CA8A04 |
| meditation | #E9C46A | #B7791F |
| frequency | #F472B6 | #DB2777 |
| baby | #FDA4AF | #E11D48 |
| `imported` (nhóm "Của bạn", không có trong catalog) | #94A3B8 | #64748B |

Nhóm lạ không có trong bảng dùng `accent`.

### 3.3 Bảng màu mix đã lưu và ô màu tiếng ồn

12 màu cho mix đã lưu, theo thứ tự hiện trong bộ chọn (dùng nguyên giá trị cho cả hai giao diện): #8C9BFF, #6EE7D8, #A78BFA, #F472B6, #FB923C, #FACC15, #4ADE80, #38BDF8, #F87171, #E9C46A, #94A3B8, #FDA4AF. Biến `NoizeColor.savedMixPalette: [String]` giữ chuỗi hex để lưu vào `SavedMix.colorHex`.

Ô màu riêng cho 9 âm nhóm `noise` (đường kính 26 pt, viền 1 pt #FFFFFF33):

| Âm | Màu ô |
|---|---|
| white | #F5F5F5 |
| pink | #F9A8D4 |
| brown | #B7793E |
| grey | #9CA3AF |
| blue | #60A5FA |
| violet | #A78BFA |
| green | #4ADE80 |
| deep | #8B5E3C |
| soft | #FBCFE8 |

### 3.4 Kiểu chữ

Phông hệ thống (SF Pro), hiện tiếng Việt chuẩn. Khai báo trong `NoizeFont.swift` dạng `enum NoizeFontRole` và modifier `.noizeFont(_ role:)`. Modifier dùng `@ScaledMetric(relativeTo:)` để cỡ chữ đi theo Dynamic Type, rồi `.font(.system(size: scaled, weight:, design: .default))`. Toàn app giới hạn `.dynamicTypeSize(...DynamicTypeSize.accessibility2)` ở RootView.

| Vai trò | Cỡ | Độ đậm | Co theo | Ghi chú |
|---|---|---|---|---|
| `display` | 104 | `.ultraLight` | không co | Đồng hồ Màn hình ngủ, `.monospacedDigit()`, giãn chữ −4 |
| `timer` | 48 | `.light` | `.largeTitle` | Giờ còn lại ở màn chạy phiên, `.monospacedDigit()` |
| `hz` | 34 | `.semibold` | `.largeTitle` | Số Hz, `.monospacedDigit()`, giãn chữ −0,6 |
| `title1` | 30 | `.bold` | `.largeTitle` | Tiêu đề tab, giãn chữ −0,6 |
| `title2` | 22 | `.semibold` | `.title2` | Tên mix ở tab Nghe, tiêu đề sheet |
| `headline` | 17 | `.semibold` | `.headline` | Tiêu đề thẻ, tên hàng |
| `body` | 15 | `.regular` | `.subheadline` | Nội dung |
| `bodyStrong` | 15 | `.semibold` | `.subheadline` | Nút phụ, giá trị nổi bật |
| `callout` | 14 | `.semibold` | `.subheadline` | Tên ô âm, chip, tên lớp |
| `eyebrow` | 13 | `.medium` | `.footnote` | Dòng nhỏ trên tiêu đề tab |
| `caption` | 12 | `.regular` | `.caption` | Giá trị %, chú thích |
| `sectionLabel` | 12 | `.semibold` | `.caption` | Nhãn mục VIẾT HOA, giãn chữ +0,96 |
| `tabLabel` | 11 | `.semibold` | `.caption2` | Nhãn thanh tab; tối đa cỡ `.xxLarge` |

Số giờ, phần trăm, Hz luôn `.monospacedDigit()` để chữ không nhảy khi đổi. Ô âm, chip, thanh tab giới hạn `.dynamicTypeSize(...DynamicTypeSize.xxLarge)` để lưới không vỡ.

### 3.5 Khoảng cách, bo góc, kích thước

`enum NoizeSpacing`: `xxs` 4, `xs` 8, `sm` 12, `md` 16, `lg` 20, `xl` 24, `xxl` 32, `xxxl` 40. Lề màn hình `screen` = 20. Khoảng giữa các ô trong lưới và hàng chip `gutter` = 10.

`enum NoizeRadius`: `small` 8, `field` 12, `button` 14, `chip` = nửa chiều cao (capsule), `tile` 20, `card` 22, `miniPlayer` 22, `tray` 26, `sheet` 28 (vẽ trong nội dung sheet), `tabBar` 33.

`enum NoizeSize`: vùng chạm tối thiểu `hitTarget` 44; nút tròn nhỏ `roundButton` 40; nút tròn vừa `roundButtonLarge` 48; chiều cao chip 34; chiều cao ô âm 92; chiều cao thanh tab 66; chiều cao mini player 58; biểu tượng trong ô âm 26; biểu tượng trong chip lớp 19 (trong vòng tròn 34).

### 3.6 Nền, kính, bóng

- `AppBackground` (view): `LinearGradient` dọc `bgTop` → `bgMid` (60%) → `bgBottom`; chồng `RadialGradient` `glowTop` tâm ở giữa đỉnh (x 0,5, y −0,08), bán kính 0,62 × chiều cao, mờ dần về trong suốt; chồng `RadialGradient` `glowBottom` tâm góc dưới phải, bán kính 0,45 × chiều cao. Mọi màn hình, kể cả nội dung sheet, đặt `AppBackground().ignoresSafeArea()` làm nền.
- `GlassCard`: nền `surface`, viền 1 pt `border`, bo `card`. Giao diện sáng thêm bóng #1C203314 bán kính 12, lệch y 4.
- Thanh nổi (thanh tab, khay trộn, mini player): `.background(.ultraThinMaterial)` rồi phủ `surfaceFloating`; viền 1 pt `border`; bóng #00000059 bán kính 15, lệch y 10 (tối) hoặc #1C20331F bán kính 12, lệch y 6 (sáng).
- Giảm độ trong suốt (`@Environment(\.accessibilityReduceTransparency)`): bỏ vật liệu mờ, dùng `surfaceSolid`.
- Quầng nút Phát: bóng `accent` độ mờ 0,38, bán kính 40; vòng quầng ngoài: vòng tròn đường kính nút + 20, nét 10 pt, `accent` độ mờ 0,09.
- Ô âm đang phát: bóng màu nhóm độ mờ 0,5, bán kính 12.

### 3.7 Chuyển động

`enum NoizeMotion` trả `Animation`:

| Token | Giá trị | Dùng cho |
|---|---|---|
| `press` | `.easeOut(duration: 0.15)` | Thu nhỏ 0,96 khi nhấn nút, ô |
| `standard` | `.easeInOut(duration: 0.25)` | Chọn chip, bật tắt ô, đổi tab |
| `panel` | `.spring(response: 0.35, dampingFraction: 0.85)` | Khay trộn, mini player hiện ra |
| `screen` | `.easeInOut(duration: 0.3)` | Mờ chuyển giữa nội dung |
| `toastIn` / `toastOut` | `.easeOut(duration: 0.25)` / `.easeIn(duration: 0.2)` | Thông báo nhỏ |
| `breathe` | `.easeInOut(duration: 4).repeatForever(autoreverses: true)` | Quầng nút Phát khi đang phát: tỉ lệ 1,0 ↔ 1,06, độ mờ 0,38 ↔ 0,55 |
| `controlsAutoHide` | trễ 10 giây, mờ 0,3 giây | Màn hình ngủ, màn thiền |

Cột sóng nhỏ trên ô đang phát và mini player: 3 hoặc 5 cột rộng 2,5–3 pt, chiều cao chạy theo `TimelineView(.animation(minimumInterval: 1/15))` với các hình sin lệch pha, biên độ 40–100%.

Giảm chuyển động (`@Environment(\.accessibilityReduceMotion)`): tắt quầng thở, tắt cột sóng (đứng yên ở 60%), mọi chuyển cảnh thành mờ dần 0,2 giây, quả cầu thở không co giãn (xem 4.17).

### 3.8 Rung

`enum NoizeHaptics` trong `NoizeHaptics.swift`. Biến tĩnh `isEnabled` do RootView gán theo `model.settings.haptics` (cập nhật bằng `onChange(of: model.settings.haptics)`). Mọi hàm không làm gì khi `isEnabled == false`.

| Hàm | Bộ tạo rung | Khi nào |
|---|---|---|
| `tap()` | `UIImpactFeedbackGenerator(style: .light)` | Phát/dừng, bật tắt ô âm, chọn bộ âm, chọn chip |
| `select()` | `UISelectionFeedbackGenerator` | Thanh trượt qua nấc, đổi phân đoạn, đổi giá trị Picker, đồ thị EQ qua mỗi 1 dB |
| `press()` | `UIImpactFeedbackGenerator(style: .medium)` | Bắt đầu nghe thử khi giữ lâu, bắt đầu kéo điểm EQ |
| `success()` | `UINotificationFeedbackGenerator` `.success` | Lưu mix, kết thúc phiên tự nhiên, nhập âm xong |
| `warning()` | `UINotificationFeedbackGenerator` `.warning` | Đủ 8 lớp, âm lượng chạm giới hạn |
| `error()` | `UINotificationFeedbackGenerator` `.error` | Lỗi phát, lỗi nhập file |
| `breath()` | `UIImpactFeedbackGenerator(style: .soft)` | Đầu mỗi pha thở (khi cả `settings.haptics` và `BreathingConfig.haptics` bật) |

Gọi `prepare()` trên bộ tạo trước khi cần (vd. khi bắt đầu kéo thanh trượt).

### 3.9 Định dạng số

`enum NoizeFormat` trong `Formatters.swift`, locale `vi_VN`:

- Hz: dưới 1 000 → số nguyên kèm " Hz", hoặc một chữ số thập phân nếu lẻ ("136,1 Hz"); từ 1 000 → kHz, tối đa một chữ số thập phân ("1,2 kHz", "10 kHz").
- Cắt trầm bằng 20 Hz và cắt chói bằng 20 000 Hz hiện chữ "Tắt".
- Phần trăm: "80%". dB: "+4 dB", "−2,5 dB", "0 dB" (dấu trừ là ký tự U+2212).
- Thời lượng: dưới 1 giờ "mm:ss" ("42:18"); từ 1 giờ "h:mm:ss" ("1:05:00"). Ở câu văn: "42 phút", "1 giờ 30 phút".
- Ngày ở dòng nhỏ tab Nghe: `DateFormatter` locale `vi_VN`, mẫu "EEEE, d 'tháng' M" ("Chủ Nhật, 13 tháng 12").
- Tóm tắt lớp: tên các lớp nối bằng " + ", tối đa 3 tên rồi thêm " +n" ("Nâu + Mưa nhẹ", "Dế kêu + Ếch nhái ruộng + Gió nhẹ +2"). Tên lấy từ `model.displayName(for:)`.

## 4. Thành phần

### 4.1 GlassCard

`GlassCard<Content: View>(padding: CGFloat = 16, content:)`. Nền và viền theo 3.6, bo `card`. Không tự có tương tác. Dùng `.accessibilityElement(children: .contain)`.

### 4.2 PlayButton

- Giải phẫu, từ ngoài vào: vùng 236 pt; vòng nền nét 6 pt `#FFFFFF14`; vòng tiến độ nét 6 pt, đầu tròn, gradient 3.1, xoay −90° để bắt đầu ở đỉnh, cắt bằng `trim(from: 0, to: progress)`; chấm tròn 14 pt màu trắng có bóng `accent` ở đầu vòng tiến độ; vòng quầng; nút tròn 170 pt gradient 3.1 có viền sáng bên trong (vạch 2 pt `#FFFFFF59` ở mép trên); biểu tượng `pause.fill` hoặc `play.fill` 56 pt màu trắng.
- Cỡ gọn: khi chiều cao vùng an toàn dưới 700 pt (iPhone SE) dùng vùng 196 và nút 142, biểu tượng 46.
- Đầu vào: `isPlaying: Bool`, `isEnabled: Bool` (= `!model.mix.layers.isEmpty`), `progress: Double?` (= `model.session?.progress`; nil thì ẩn vòng tiến độ và chấm), `action`.
- Trạng thái: đang phát → biểu tượng tạm dừng, quầng thở (3.7); đang dừng → biểu tượng phát, quầng tĩnh độ mờ 0,2; không có lớp → độ mờ 0,45, không quầng, chạm không làm gì; phiên đang tạm dừng → vòng tiến độ độ mờ 0,5.
- Tương tác: chạm → `model.togglePlay()` và `NoizeHaptics.tap()`; nhấn thu nhỏ 0,96 (`press`).
- VoiceOver: nhãn "Phát" hoặc "Tạm dừng"; giá trị "Còn 42 phút" khi có phiên; gợi ý "Phát mix Ngủ sâu" (tên lấy từ `model.mix.title`). Khi không có lớp: nhãn "Phát", gợi ý "Chọn một bộ âm bên dưới trước".

### 4.3 SoundTile

- Kích thước: rộng = (chiều rộng nội dung − 2 × 10) / 3; cao tối thiểu 92; bo `tile`; nền `surface`, viền `border`.
- Giải phẫu: biểu tượng 26 pt (hoặc ô màu tiếng ồn 26 pt), cách 9 pt, tên `callout` tối đa 2 dòng căn giữa, đệm ngang 8.
- Huy hiệu: góc trên phải, khi đang phát, 3 cột sóng cao tối đa 11 pt màu nhóm; góc trên trái, khi `needsHeadphones`, biểu tượng `headphones` 11 pt màu `textSecondary`.
- Đang phát (`model.isActive(soundID:)`): viền 1,5 pt màu nhóm, nền màu nhóm độ mờ 0,13, bóng 3.6, biểu tượng màu nhóm, chữ `textPrimary`; vạch âm lượng ở đáy cách mép 16 pt và 9 pt từ đáy, cao 3 pt, phần đầy màu nhóm theo `volume` của lớp.
- Không đang phát: biểu tượng `textSecondary`, chữ #D9DDF5 (tối) hoặc `textPrimary` (sáng).
- Đủ 8 lớp và ô này không đang phát: độ mờ 0,45; chạm vẫn gọi `model.addLayer` để AppModel hiện thông báo, kèm `NoizeHaptics.warning()`.
- Ô "+ Nhập âm" (chỉ trong nhóm "Của bạn"): viền nét đứt 1,5 pt `textSecondary` (`StrokeStyle(dash: [5, 4])`), biểu tượng `plus` 26 pt, chữ "Nhập âm".
- Tương tác: chạm → `model.toggleLayer(soundID:)` + `tap()`; giữ 0,4 giây → `model.preview(soundID:)` + `press()` + mở SoundDetailSheet.
- VoiceOver: nhãn = tên âm; giá trị "Đang phát, âm lượng 80%" hoặc "Chưa phát"; gợi ý "Chạm hai lần để thêm vào mix" hoặc "để bỏ khỏi mix"; trait `.isButton`, thêm `.isSelected` khi đang phát; hành động tùy chỉnh "Nghe thử", "Chi tiết".

### 4.4 LayerChip

- Cao 56, đệm 10 dọc 12 ngang, bo 18, nền `surface`, viền `border`, rộng tối thiểu 150.
- Giải phẫu: vòng tròn 34 pt nền màu nhóm độ mờ 0,16 chứa biểu tượng 19 pt màu nhóm; tên `callout` một dòng; dưới tên vạch âm lượng cao 3, cách 7; bên phải phần trăm `caption` `textSecondary`.
- Tắt tiếng (`muted`): biểu tượng đổi thành `speaker.slash.fill`, cả chip độ mờ 0,5.
- Chạm → mở LayerSheet của lớp. Giữ → `contextMenu`: "Tắt tiếng" / "Bật tiếng" (`model.updateLayer(id:) { $0.muted.toggle() }`), "Bỏ lớp" (`model.removeLayer(id:)`).
- VoiceOver: "Nâu, 80%, đang phát" hoặc "đã tắt tiếng"; hành động tùy chỉnh "Tắt tiếng", "Bỏ lớp".

### 4.5 LayerRow

- Cao 47 (tối thiểu 44 vùng chạm). Vòng tròn biểu tượng 34; tên `callout` rộng 76 cắt đuôi; NoizeSlider (rãnh 5, núm 16) màu nhóm, giá trị `volume`; phần trăm rộng 34 căn phải; nút `xmark` 16 pt màu `textSecondary` có vùng chạm 44.
- Kéo thanh trượt → `model.setLayerVolume(id:volume:)` (gọi liên tục khi kéo); chạm tên hoặc biểu tượng → mở LayerSheet; chạm `xmark` → `model.removeLayer(id:)`.

### 4.6 NoizeSlider

- Thanh trượt tự vẽ (không dùng `Slider` hệ thống) để khớp mockup. Rãnh cao 6 (hoặc 5 ở bản nhỏ), bo tròn, nền `#FFFFFF1F` (tối) hoặc `#1C20331A` (sáng); phần đầy gradient `#6E7CFF → #A3AEFF` hoặc màu được truyền vào; núm tròn trắng 18 (hoặc 16) có bóng `#00000066` bán kính 3, lệch y 2. Tổng chiều cao vùng chạm 44.
- Tham số: `value: Binding<Double>`, `range`, `step`, `scale: .linear | .logarithmic`, `detents: [Double]` (rung `select()` khi đi qua), `tint: Color`, `onEditingChanged`.
- Thang log dùng cho mọi thanh Hz: vị trí = log(v/min)/log(max/min).
- Chạm vào rãnh nhảy tới vị trí đó; kéo bằng `DragGesture(minimumDistance: 0)`.
- VoiceOver: `.accessibilityElement()`, nhãn do nơi dùng truyền vào, giá trị là chuỗi đã định dạng (3.9), `.accessibilityAdjustableAction` tăng giảm một `step` (Hz thang log: một phần sáu quãng tám).

### 4.7 FilterChip

Cao 34, đệm ngang 14, bo capsule, chữ `callout`. Thường: nền `surface`, viền `border`, chữ `textSecondary`. Đang chọn: nền `chipSelectedBg`, chữ `chipSelectedText`, không viền. Hàng chip cuộn ngang, mép phải chạy ra sát cạnh màn hình (đệm phải âm 20 để gợi ý còn nữa). Chạm → `tap()`. VoiceOver: trait `.isSelected` khi chọn.

### 4.8 NoizeSegmentedControl

Cao 40, đệm trong 3, bo 13, nền `#FFFFFF12`, viền `border`. Mỗi phần bo 10, chữ `callout`; phần đang chọn nền `accent` độ mờ 0,22, chữ `textPrimary`; phần khác chữ `textSecondary`. Nền phần chọn trượt bằng `matchedGeometryEffect` với `standard`. Đổi phần → `select()`.

### 4.9 FloatingTabBar

- Thanh nổi cao 66, bo 33, cách hai cạnh 18, đệm trong 5. Đặt bằng `.safeAreaInset(edge: .bottom)` ở RootView; đệm dưới 4 khi máy có thanh vuốt (`safeAreaInsets.bottom > 0`), 12 khi không.
- 5 mục chia đều. Mỗi mục: biểu tượng 23 pt trên, nhãn `tabLabel` dưới, cách 3. Mục đang chọn: nền capsule `accent` độ mờ 0,16 bo 28, biểu tượng và chữ màu `accent`. Mục khác: `textSecondary`.
- Ẩn thanh tab hệ thống: mỗi tab đặt `.toolbar(.hidden, for: .tabBar)` ở view gốc của tab.
- Bàn phím mở thì ẩn thanh tab (theo dõi `UIResponder.keyboardWillShowNotification`).
- VoiceOver: mỗi mục là nút, trait `.isSelected`, nhãn bằng tên tab, giá trị "Tab 2 trên 5".

### 4.10 MiniPlayerBar

- Cao 58, bo 22, cách hai cạnh 14, nằm trên thanh tab 12 pt. Nền thanh nổi (3.6).
- Hiện khi tab đang chọn là Tần số, Phiên hoặc Đã lưu và `model.mix.layers` không rỗng. Ẩn ở tab Nghe (đã có nút Phát) và tab Âm thanh (khay trộn thay thế).
- Giải phẫu: nút tròn 38 nền `accent`, biểu tượng `pause.fill` hoặc `play.fill` 14 pt màu `onAccent`; khối chữ: dòng 1 `model.mix.title` (`callout`, một dòng), dòng 2 (`caption`, `textSecondary`): có phiên thì "\(phaseLabel) · còn mm:ss", không thì tóm tắt lớp (3.9); bên phải 5 cột sóng màu `playing` (đứng yên khi dừng).
- Chạm nút → `model.togglePlay()`; chạm phần còn lại → chuyển sang tab Nghe; vuốt lên → chuyển sang tab Nghe.
- Xuất hiện, biến mất: trượt từ dưới lên kết hợp mờ dần, `panel`.

### 4.11 ToastHost

- Đặt trên cùng ở RootView, dưới vùng an toàn trên 8 pt, rộng tối đa 340, căn giữa. Capsule bo 14, đệm 12 dọc 16 ngang, nền thanh nổi, chữ `bodyStrong` tối đa 2 dòng.
- Hiện khi `model.toast != nil`; sau 2,5 giây gán `model.toast = nil`. Có thông báo mới khi đang hiện thì thay chữ và đếm lại từ đầu. Vuốt lên để tắt sớm.
- Hoàn tác: khi `model.undoLabel` vừa đổi sang khác nil, ToastHost hiện chính chữ đó kèm nút chữ "Hoàn tác" (`accent`) trong 5 giây; chạm nút gọi `model.undo()`.
- VoiceOver: khi hiện, gửi `UIAccessibility.post(notification: .announcement, argument: text)`.

### 4.12 SectionHeader

Chữ `sectionLabel` viết hoa, `textSecondary`, cách trên 20, cách dưới 10. Tham số tùy chọn: nút chữ bên phải (`callout`, màu `accent`), vd "Xem tất cả". VoiceOver: trait `.isHeader`.

### 4.13 SceneCard

- Hai cỡ. Gọn (tab Nghe): 106 × 84, bo 20, đệm 12. Thường (tab Đã lưu, Lần đầu mở): 150 × 110, bo 20, đệm 14.
- Nền gradient chéo 140° từ `scene.gradient[0]` tới `scene.gradient[1]`. Biểu tượng 22 pt màu trắng góc trên trái (`scene.symbol`, quy tắc 6). Tên `callout` (gọn) hoặc `headline` (thường) màu trắng ở đáy. Cỡ thường thêm tóm tắt lớp `caption` trắng độ mờ 0,8 tối đa 2 dòng, và huy hiệu hẹn giờ góc trên phải nếu `scene.timer != nil` ("60 phút" với ngủ, "Pomodoro" với tập trung, "Thiền 15 phút" với thiền), nền `#00000033`, bo capsule, chữ `caption`.
- Đang dùng (khi `model.activeSceneID == scene.id`): vòng 2 pt màu nền rồi vòng 2 pt `#FFFFFFD9` bao ngoài.
- Chạm → `model.applyScene(scene)` + `tap()`.
- VoiceOver: "Bộ âm Ngủ sâu: Nâu, Mưa nhẹ. Gợi ý hẹn giờ 60 phút." Trait `.isSelected` khi đang dùng.

### 4.14 EQGraph

Thuộc noize-ui-library, file `App/Features/Frequency/EQGraph.swift` và `EQResponse.swift`.

- Khung: GlassCard không đệm, cao 238 (máy cao dưới 700 pt: 214), rộng bằng nội dung. Vẽ bằng `Canvas`. Vùng vẽ: trái `x0` = 40, phải cách mép 14, trên `y0` = 36, cao `H` = 168 (bản gọn 150).
- Trục ngang log: `x(f) = x0 + W × log10(f / 20) / 3`, f từ 20 Hz đến 20 kHz. Trục dọc: `y(dB) = y0 + (6 − dB) × H / 24`, từ +6 dB ở đỉnh tới −18 dB ở đáy.
- Lưới: đường ngang ở +6, 0, −6, −12, −18 dB; đường 0 dB liền màu `#FFFFFF29`, các đường khác nét đứt 2-4 màu `#FFFFFF0F`. Nhãn trục dọc ("+6", "0", "−6", "−12", "−18") cỡ 10,5 `textSecondary`, căn phải tại `x0 − 8`. Đường dọc mờ `#FFFFFF0A` tại 10 tần số dải; nhãn dưới vùng vẽ 18 pt: "31", "63", "125", "250", "500", "1k", "2k", "4k", "8k", "16k".
- Phổ: 64 cột từ `model.spectrum` (dB −90…0), cột thứ i đặt tại tần số log đều từ 20 Hz tới 20 kHz, rộng 3,4, bo 1,2. Chiều cao = clamp((dB + 90) / 90, 0, 1) × H, mọc từ đáy vùng vẽ. Tô gradient dọc `playing` độ mờ 0,34 → 0,04. Mảng rỗng thì không vẽ cột.
- Đường đáp ứng: `EQResponse.curve(eq:points:)` tính 160 điểm log đều, mỗi điểm là tổng dB của các bộ lọc RBJ ở 48 000 Hz đúng như bảng dải `masterEQ` trong docs/06-KIEN-TRUC.md: hai highPass Q 0,707 tại `lowCutHz` (bỏ qua khi bằng 20), lowShelf 300 Hz gain −4 × `tilt`, 10 peaking Q 1,41 tại `EQSettings.bandFrequencies` gain `bands[i]`, highShelf 3 kHz gain +6 × `tilt`, hai lowPass Q 0,707 tại `highCutHz` (bỏ qua khi bằng 20 000). Kẹp giá trị vẽ trong −22…+6 dB. Vùng dưới đường tô gradient `accent` độ mờ 0,30 → 0. Đường vẽ hai lần: nét 8 pt `accent` độ mờ 0,18 (quầng), rồi nét 2,4 pt #B4BDFF.
- Vùng cắt: hình chữ nhật từ `x0` tới `x(lowCutHz)` và từ `x(highCutHz)` tới mép phải, tô `scrim`. Đường dọc nét đứt 3-3 màu `playing` độ mờ 0,7 tại hai mốc cắt. Tay nắm: capsule 50 × 20 ở đáy vùng vẽ (cách đáy 6), nền #0E2A33, viền `playing`, chữ 10,5 đậm màu `playing`: giá trị Hz (3.9) hoặc "Tắt".
- Điểm dải: 10 vòng tròn bán kính 5, nền `surface` đặc (#141A3A tối, #FFFFFF sáng), viền 2 pt #B4BDFF, đặt tại (`x(fᵢ)`, `y(bands[i])`). Điểm nằm trong vùng cắt độ mờ 0,35 nhưng vẫn kéo được. Điểm đang chọn: bán kính 7,5 nền `accent` viền trắng 2, quầng bán kính 13 `accent` độ mờ 0,22; nhãn capsule 92 × 24 phía trên điểm cách 14, nền #EEF0FF, chữ 12 đậm #141936: "125 Hz · +4 dB".
- Cử chỉ: một `DragGesture(minimumDistance: 0)` trên cả khung. Khi bắt đầu, chọn mục gần nhất trong 22 pt theo chiều ngang: tay nắm cắt (ưu tiên khi chạm trong 30 pt cuối vùng vẽ) hoặc điểm dải. Kéo dọc điểm dải đổi dB theo Δy × 24 / H, làm tròn bước 0,5 dB, kẹp −18…+6. Kéo ngang tay nắm đổi tần số theo thang log, kẹp `lowCutRange`, `highCutRange`; kéo cắt trầm về dưới 21 Hz thì đặt 20 (Tắt), cắt chói trên 19 500 Hz thì đặt 20 000 (Tắt). Chạm đúp điểm dải → 0 dB. Chạm vùng trống → bỏ chọn.
- Gọi `model.updateEQ { $0.bands[i] = v }` (hoặc `lowCutHz`, `highCutHz`) tối đa 30 lần mỗi giây khi kéo, và một lần khi thả. Rung `press()` khi bắt đầu kéo, `select()` mỗi khi qua mốc 1 dB.
- VoiceOver: khung là vùng chứa; mỗi điểm dải là phần tử điều chỉnh được, nhãn "Dải 125 Hz", giá trị "+4 dB", tăng giảm 0,5 dB; hai tay nắm là phần tử điều chỉnh được, nhãn "Cắt trầm" và "Cắt chói", bước một phần sáu quãng tám.

### 4.15 HzStepper

- Hàng: số lớn vai trò `hz` (vd "432", lẻ thì một chữ số thập phân "136,1"), đơn vị " Hz" `bodyStrong` `textSecondary`; bên phải hai nút tròn 44 nền `surface` viền `border`, chữ "−" và "+" 22 pt.
- Bấm một lần: ±1 Hz (hoặc ±0,1 khi giá trị dưới 100 và tham số có `step` 0,1). Giữ: sau 0,4 giây lặp mỗi 0,08 giây; bước 1 trong giây đầu, 10 từ giây thứ 1, 100 từ giây thứ 2,5 (giá trị dưới 100 thì bước tối đa 10). Rung `select()` mỗi lần đổi, tối đa 15 lần mỗi giây.
- Chạm vào số: `alert` có `TextField` bàn phím `.decimalPad` (iOS 16 hỗ trợ ô nhập trong alert), tiêu đề "Nhập tần số", nút "Xong" và "Hủy". Nhận cả dấu phẩy và dấu chấm thập phân. Giá trị ngoài khoảng thì kẹp và hiện thông báo "Đã chỉnh về khoảng 20–20.000 Hz".
- Tham số: `value: Binding<Double>`, `range`, `fineStep`.
- VoiceOver: phần tử điều chỉnh được, nhãn "Tần số", giá trị "432 héc", tăng giảm 1 Hz.

### 4.16 TimerRing

Đường kính 260 (máy cao dưới 700 pt: 220), nét 8, vòng nền `#FFFFFF14`, vòng tiến độ đầu tròn bắt đầu ở đỉnh, giá trị `progress`. Màu theo loại phiên: ngủ `#8C9BFF → #A78BFA`; tập trung `#2BB09C → #6EE7D8`; nghỉ trong Pomodoro `#F59E0B → #FFB86B`; thiền `#CA8A04 → #E9C46A`; thở `#6EE7D8 → #8C9BFF`. Giữa vòng: giờ còn lại vai trò `timer`; dưới nó `phaseLabel` vai trò `headline`; dòng phụ `caption` (vd "Chu kỳ 2/4"). VoiceOver: một phần tử, nhãn "Tập trung, còn 18 phút 20 giây, chu kỳ 2 trên 4".

### 4.17 BreathingOrb

Thuộc noize-ui-sessions, file `App/Features/Sessions/BreathingOrb.swift`.

- Vòng tròn tối đa 280 (không quá 70% chiều rộng). Lớp ngoài: `RadialGradient` `playing` độ mờ 0,25 → 0. Lớp trong: hình tròn gradient chéo #6EE7D8 → #8C9BFF độ mờ 0,85.
- Tỉ lệ 0,55 là thở ra hết, 1,0 là hít vào đầy. Khi `session.breathPhase` đổi: hít vào → co giãn tới 1,0 trong `pattern.inhale` giây; giữ sau hít → đứng ở 1,0; thở ra → về 0,55 trong `pattern.exhale` giây; giữ sau thở → đứng ở 0,55. Đường cong `.easeInOut`. Thời lượng lấy từ `model.sessionSpec?.breathing?.pattern`.
- Giữa quả cầu: nhãn pha `title2` màu trắng ("Hít vào", "Giữ", "Thở ra", "Giữ"); dưới là số giây còn lại của pha `headline` tabular.
- Giảm chuyển động: quả cầu đứng yên ở 0,8; thay bằng vòng tiến độ mảnh 4 pt quanh quả cầu chạy theo `breathPhaseProgress`.
- VoiceOver: khi đổi pha, đọc thông báo tên pha và số giây.

### 4.18 Sheet và hộp xác nhận

- Sheet chuẩn: `.presentationDetents([.medium, .large])` (sheet chỉnh lớp, chi tiết âm) hoặc `[.large]` (cài đặt, thiết lập phiên, lưu mix); `.presentationDragIndicator(.visible)`. Vì iOS 16.2 chưa có `presentationBackground`, nội dung sheet tự đặt `AppBackground().ignoresSafeArea()` phía sau.
- Đầu sheet: tiêu đề `title2` căn trái cách trên 20; nút "Xong" (`bodyStrong`, `accent`) bên phải. Không dùng thanh điều hướng hệ thống trừ Cài đặt (cần `NavigationStack` để đi vào trang con).
- Xác nhận việc khó hoàn tác: `confirmationDialog` với nút `.destructive`. Nhập một số: `alert` có `TextField`.

### 4.19 SymbolImage

`SymbolImage(name:fallback:)`: dùng `name` nếu `UIImage(systemName: name) != nil`, không thì `fallback`, cuối cùng `"waveform"`. Kết quả kiểm tra lưu vào bộ nhớ đệm tĩnh `[String: String]`. Mọi biểu tượng lấy từ catalog hoặc scenes đều qua view này.

## 5. Điều hướng

- `RootView` = `ZStack`: `AppBackground` → `TabView(selection:)` 5 tab → `MiniPlayerBar` → `FloatingTabBar` (qua `safeAreaInset`) → `ToastHost`.
- Tab (enum `AppTab`, lưu ở `@SceneStorage("ui.tab")`, mặc định `.listen`):

| Tab | Tên hiện | Biểu tượng | View gốc |
|---|---|---|---|
| `.listen` | Nghe | `headphones` | `ListenView` |
| `.library` | Âm thanh | `square.grid.2x2` | `LibraryView` |
| `.frequency` | Tần số | `slider.vertical.3` | `FrequencyView` |
| `.sessions` | Phiên | `timer` | `SessionsView` |
| `.saved` | Đã lưu | `bookmark` | `SavedView` |

- `TabView` giữ sống view của từng tab nên vị trí cuộn được giữ khi đổi tab. Không dựng lại view khi đổi tab.
- Nội dung cuộn của mọi tab có đệm dưới = chiều cao thanh tab + 12, cộng thêm 58 + 12 nếu mini player đang hiện, hoặc chiều cao khay trộn đang mở ở tab Âm thanh.
- Phủ toàn màn hình, gắn ở RootView:
  - `OnboardingView` khi `!model.settings.onboardingDone`, không kéo xuống để đóng được.
  - `SleepScreenView` khi `model.isSleepScreenPresented`.
- Sheet mở từ đâu:

| Sheet hoặc màn | Mở từ |
|---|---|
| `SettingsView` | Nút bánh răng ở tab Nghe |
| `QuickSleepTimerSheet` | Nút hẹn giờ ở tab Nghe |
| `LayerSheet` | LayerChip (Nghe, bảng đầy đủ như ở tab Âm thanh), LayerRow (khay trộn), nút "Chỉnh lớp" ở thẻ âm tần số (Tần số) |
| `SoundDetailSheet` | Giữ lâu ô âm (Âm thanh) |
| `SaveMixSheet` | Nút "Lưu mix" ở tab Đã lưu và ở khay trộn; "Lưu mới" ở hàng ĐANG PHÁT của tab Nghe (khi đang chỉnh một mix đã lưu); vuốt hoặc menu giữ lâu "Đổi tên" một mix đã lưu |
| Sheet thiết lập 4 loại phiên | 4 thẻ ở tab Phiên |
| `SessionRunView` (phủ toàn màn hình) | Nút "Bắt đầu" của sheet thiết lập; băng "Đang chạy" ở tab Phiên |
| `fileImporter` âm thanh | Ô "Nhập âm" (Âm thanh) |
| `fileImporter` JSON, chia sẻ file sao lưu | Cài đặt |

- Mỗi lúc chỉ một sheet. Muốn mở sheet khác từ trong sheet thì đóng sheet hiện tại trước (đặt state về nil, mở sheet mới ở `onDismiss`).
- Bắt đầu phiên khi đang có phiên khác: hỏi "Kết thúc phiên \(title) đang chạy?" (nút "Kết thúc và bắt đầu" kiểu `.destructive`, "Hủy"); đồng ý thì `model.cancelSession()` rồi bắt đầu phiên mới.

## 6. Màn hình

### 6.1 Nghe (`ListenView`, noize-ui-listen)

Từ trên xuống, lề trái phải 20, nội dung không cuộn trên máy cao từ 750 pt; máy thấp hơn thì đặt trong `ScrollView`.

1. Đầu trang, cách vùng an toàn trên 12: dòng ngày `eyebrow` `textSecondary` (3.9); dưới là lời chào `title1`:
   - 05:00–10:59 "Chào buổi sáng"; 11:00–13:59 "Buổi trưa nhẹ nhàng"; 14:00–17:59 "Chào buổi chiều"; 18:00–20:59 "Buổi tối thư thái"; 21:00–04:59 "Chúc ngủ ngon". Cập nhật mỗi phút bằng `TimelineView(.everyMinute)`.
   - Bên phải: nút tròn 40 `gearshape` → mở `SettingsView`.
2. PlayButton (4.2), căn giữa, cách đầu trang 14. `progress` = `model.session?.progress`.
3. Tên mix `title2` căn giữa (`model.mix.title`), cách nút 12. Dòng phụ `body` `textSecondary`:
   - Có phiên ngủ: "Còn \(mm:ss) · nhỏ dần \(n) phút" (số phút nhỏ dần lấy từ cấu hình đã chọn; chưa có thì bỏ vế sau).
   - Có phiên khác: "\(session.title) · \(phaseLabel) · còn \(mm:ss)".
   - Không phiên, đang phát: "Đang phát · \(n) lớp".
   - Không phiên, đang dừng: "Đã dừng · chạm để phát".
   - Mix trống: "Chưa có âm nào · chọn một bộ bên dưới".
4. SectionHeader "ĐANG PHÁT" (ẩn khi mix trống; `ListenLayersHeader`). Khi mix đang chỉnh bắt nguồn từ một mix đã lưu và đã bị sửa (`mix.sourceID == "saved:<id>"` và `mix.isEdited == true`, tức tên có hậu tố "(đã chỉnh)") thì cùng hàng, bên phải, có hai capsule cao 30 (vùng chạm 44, cách nhau 8). Hàng giữ đúng chiều cao của SectionHeader thường (đệm trên 10, dưới 4) để trang không cao thêm và bố cục `ViewThatFits` không đổi:
   - "Lưu thay đổi" (nền `accent`, chữ `onAccent`): `model.overwriteSaved(id:)` ghi đè mix đã lưu, `success()`; toast "Đã lưu thay đổi vào “\(tên)”" do AppModel đặt; nút biến mất vì `isEdited` về `false`. VoiceOver đọc "Lưu thay đổi vào “\(tên)”". Mix đã lưu không còn (bị xóa) thì không có nút này.
   - "Lưu mới" (viền `accent`; VoiceOver "Lưu thành mix mới"): mở `SaveMixSheet(mode: .new)`; lưu xong mix hiện tại trỏ sang mix mới (`sourceID` đổi), hai nút biến mất.
   - Từ Dynamic Type `accessibility1`, hai nút xuống một dòng riêng dưới nhãn, chữ đầy đủ "Lưu thay đổi" và "Lưu thành mix mới".
   Hàng LayerChip cuộn ngang, khoảng cách 10, mỗi lớp một chip theo thứ tự `model.mix.layers`; chạm chip mở `LayerSheet(layerID:)` (6.3) đầy đủ: âm lượng, trái phải, cắt trầm/chói, độ sống, thông số riêng. Cuối hàng là chip "+" 56 × 56 → chuyển sang tab Âm thanh.
5. SectionHeader "BỘ NHANH" với nút phải "Xem tất cả" → tab Đã lưu. Hàng SceneCard gọn cuộn ngang, 12 thẻ đầu theo thứ tự: bộ có `purpose` nằm trong `settings.purposes` (theo đúng thứ tự trong mảng), rồi các bộ còn lại theo thứ tự trong `model.scenes`.
6. Hàng điều khiển cách trên 20: nút tròn 48 `timer` → `QuickSleepTimerSheet`; khi có phiên ngủ, dưới biểu tượng hiện số phút còn lại `caption` (vd "42'"); ở giữa capsule âm lượng cao 48 nền `surface`: `speaker.fill` 18 pt, NoizeSlider (rãnh 6, `value` = `model.mix.masterVolume`, gọi `model.setMasterVolume(_:)`, nấc mỗi 10%), `speaker.wave.3.fill` 18 pt; bên phải nút tròn 48 `moon.zzz` → `model.isSleepScreenPresented = true`.

`QuickSleepTimerSheet` (`.medium`):
- Tiêu đề "Hẹn giờ ngủ". Chip phút: 15, 30, 45, 60, 90, 120 và "8 giờ" (480); chip đang chọn mặc định 45. Phân đoạn nhỏ dần: "10 giây", "1 phút", "3 phút", "5 phút", "10 phút", mặc định theo `settings.defaultFadeOutSeconds`.
- Nút chính "Bắt đầu hẹn giờ" (cao 52, bo 14, nền `accent`, chữ `onAccent`): `model.startSleepTimer(minutes:fadeOutSeconds:)`; nếu chưa phát thì `model.play()`; đóng sheet.
- Đang có phiên ngủ: thay nội dung bằng "Còn \(mm:ss)", nút "Thêm 15 phút" (`model.extendSession(byMinutes: 15)`) và nút "Hủy hẹn giờ" (`model.cancelSession()`).
- Mix trống: nút chính tắt, dòng giải thích "Chọn âm trước ở tab Nghe hoặc Âm thanh".

### 6.2 Âm thanh (`LibraryView`, noize-ui-library)

1. Đầu trang: `eyebrow` "\(số âm) âm · trộn tối đa \(MixState.maxLayers) lớp" (số âm = `catalog.sounds.count + importedSounds.count`); `title1` "Âm thanh"; bên phải pill "Trộn n/8" (`callout`, đệm 8 × 12, bo 14, nền `playing` độ mờ 0,12, viền `playing` độ mờ 0,25, chữ `playing`; khi đủ 8 dùng màu `warning`). Chạm pill → mở rộng khay trộn.
2. Ô tìm kiếm cách trên 14: cao 40, bo `field`, nền `surface`, biểu tượng `magnifyingglass`, chữ gợi ý "Tìm âm, ví dụ: mưa, quạt, chuông". Có chữ thì hiện nút `xmark.circle.fill` để xóa. `.scrollDismissesKeyboard(.immediately)`.
   - So khớp không phân biệt dấu và hoa thường: chuẩn hóa bằng cách thay "đ" → "d", "Đ" → "D", rồi `folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "vi_VN"))`. Khớp khi chuỗi tìm nằm trong tên, mô tả, tên nhóm, hoặc từ mục đích của `tags` ("sleep" → "ngủ", "focus" → "tập trung", "relax" → "thư giãn", "meditate" → "thiền", "mask" → "che ồn", "baby" → "ru bé").
   - Có chữ tìm: bỏ chia nhóm, hiện "\(n) kết quả" rồi một lưới phẳng. Không có kết quả: chữ "Không có âm nào khớp "\(q)"." căn giữa.
3. Hàng FilterChip cách trên 12: "Tất cả", 10 nhóm theo thứ tự trong catalog (dùng `category.name`), "Của bạn". Chọn lưu ở `@SceneStorage("ui.libraryFilter")`.
4. Nội dung cuộn:
   - "Tất cả": mỗi nhóm một SectionHeader (tên nhóm viết hoa) và một lưới 3 cột (`LazyVGrid`, khoảng cách 10); nhóm "Của bạn" ở cuối.
   - Một nhóm: chỉ lưới của nhóm đó.
   - "Của bạn": ô "+ Nhập âm" đứng đầu, rồi các âm trong `model.importedSounds` theo `addedAt` mới nhất trước. Biểu tượng âm nhập `waveform`, màu nhóm `imported`. Giữ lâu ô âm nhập mở `contextMenu`: "Nghe thử", "Đổi tên" (alert có ô nhập → `model.renameImported(id:name:)`), "Xóa" (xác nhận "Xóa "\(tên)"? Âm này cũng bị bỏ khỏi mix." → `model.deleteImported(id:)`).
5. Chạm ô "+ Nhập âm" mở `fileImporter(allowedContentTypes: [.audio], allowsMultipleSelection: false)`. Chọn xong: hiện lớp phủ nhỏ "Đang nhập…" có `ProgressView` trên ô đó, gọi `await model.importSound(from: url)` trong `Task`; xong thì gỡ lớp phủ (thông báo kết quả do AppModel đặt vào `toast`).
6. Khay trộn `MixerTray` (noize-ui-library, `App/Features/Mixer/`):
   - Thanh nổi bo `tray`, cách hai cạnh 14, đáy cách mép trên thanh tab 12. Ẩn khi mix trống.
   - Thu gọn (cao 64): "Đang trộn" `headline`, "\(n)/8 lớp" `body` `textSecondary`, dãy tối đa 4 vòng biểu tượng 24 pt chồng nhau, bên phải nút tròn 34 nền `accent` phát/dừng (`model.togglePlay()`) và `chevron.up`.
   - Mở rộng (cao tối đa 60% chiều cao màn hình, tối thiểu đủ 2 hàng): đầu như trên nhưng `chevron.down`; danh sách LayerRow cuộn được; chân khay hai nút: "Lưu mix" (viền `accent`) → `SaveMixSheet`, "Xóa hết" (chữ `error`) → xác nhận "Bỏ hết các lớp?" → `model.clearMix()`.
   - Kéo đầu khay lên hoặc xuống để mở hoặc thu (ngưỡng 40 pt hoặc vận tốc), chạm đầu khay để đổi; chuyển động `panel`. Trạng thái mở lưu ở `@State`.
7. `SoundDetailSheet` (`.medium`, `.large`): vòng tròn 64 nền màu nhóm độ mờ 0,16 chứa biểu tượng 30 pt; tên `title2`; chip nhóm (tên và màu nhóm); mô tả `body`; nếu `needsHeadphones` thì băng cảnh báo `warning` "Cần tai nghe để nghe nhịp binaural."; nút "Nghe thử" (6 giây, đổi thành "Dừng" và có vòng tiến độ 6 giây; gọi `model.preview(soundID:)`, `model.stopPreview()`); nút chính "Thêm vào mix" hoặc "Bỏ khỏi mix" (`model.toggleLayer(soundID:)`, đóng sheet). Đóng sheet thì gọi `model.stopPreview()`.

### 6.3 Bảng chỉnh lớp (`LayerSheet`, noize-ui-library)

`.presentationDetents([.medium, .large])`. Dùng chung một bảng cho mọi nơi mở (tab Nghe, tab Âm thanh, tab Tần số): không có bản rút gọn riêng ở tab nào. Dữ liệu: lớp lấy lại từ `model.mix.layers` theo `id` mỗi lần vẽ; lớp không còn (bị bỏ) thì tự đóng sheet. Chỉnh một lớp của mix đã lưu hay bộ âm thì mix thành "(đã chỉnh)" (R-F08-7).

1. Đầu: vòng biểu tượng 44 màu nhóm; tên `title2` (`model.displayName(for:)`); dòng phụ tên nhóm (âm nhập: "Âm của bạn · \(m:ss)"); bên phải nút tròn `speaker.slash` (bật tắt `muted`) và `trash` (xác nhận "Bỏ lớp \(tên)?" → `model.removeLayer(id:)`, đóng sheet).
2. GlassCard "Âm lượng": NoizeSlider 0–100%, nấc mỗi 10%, màu nhóm → `model.setLayerVolume(id:volume:)`.
   - (15/12, chủ nhân) Ngay dưới "Âm lượng", với chuông và cồng: GlassCard **"Nhịp lặp"** (engine `bell`: Chuông xoay, Chuông chùa, Cồng) gồm HzStepper đơn vị "giây" (bước 0,5, giữ nút tối đa 5 giây mỗi bước), NoizeSlider thang log theo khoảng của `interval`, giá trị góc phải "≈ N lần/phút" (hoặc "≈ 1 lần/N phút" khi trên 60 giây), chú thích "Thời gian giữa hai lần gõ, mỗi lần lệch nhẹ cho tự nhiên. Mặc định gõ lại khi tiếng ngân vừa tắt." Engine `chimes` (Chuông gió, Chuông tre): GlassCard **"Nhịp chuông"** chứa hàng "Gió", chú thích "Gió càng mạnh, chuông kêu càng dày; gió nhẹ thì thỉnh thoảng mới ngân." Tham số đã đưa lên khối này không lặp lại trong "Thông số riêng".
3. GlassCard "Trái phải": NoizeSlider −1…1, nấc ở 0 (hút về 0 khi trong ±0,05), nhãn hai đầu "Trái", "Phải", giá trị "Giữa", "Trái 30%", "Phải 30%" → `model.updateLayer(id:) { $0.pan = v }`.
4. GlassCard "Tông riêng": "Cắt trầm" thang log 20–2 000 Hz (20 hiện "Tắt") → `lowCutHz`; "Cắt chói" thang log 200–20 000 Hz (20 000 hiện "Tắt") → `highCutHz`; gọi qua `model.updateLayer(id:)`. Cắt trầm luôn nhỏ hơn cắt chói ít nhất nửa quãng tám: kéo vượt thì giữ lại ở giới hạn.
5. GlassCard "Độ sống": NoizeSlider 0–1 (0 hiện "Tắt", còn lại phần trăm) → `animate`; chú thích `caption`: "Âm tự lên xuống nhẹ theo thời gian cho tự nhiên."
6. GlassCard "Thông số riêng" (ẩn với âm nhập và khi không có tham số): mỗi phần tử của `model.catalog.exposedParams(for: sound)` một hàng: nhãn `spec.label`; giá trị hiện tại = `model.catalog.resolvedParams(for: sound, overrides: layer.params)[key]`; điều khiển:
   - Đơn vị "Hz" và `max − min > 100`: HzStepper kèm NoizeSlider thang log bên dưới.
   - Còn lại: NoizeSlider tuyến tính theo `min`, `max`, `step`; đơn vị rỗng thì hiện phần trăm của khoảng; có đơn vị thì hiện số kèm đơn vị ("60 nhịp/phút", "12 người", "1,5 giọt/giây").
   - Đổi giá trị → `model.setLayerParameter(id:key:value:)`, tối đa 30 lần mỗi giây khi kéo.
7. Ghi chú cuối: mô tả âm `caption` `textSecondary`; âm có chữ "(mô phỏng)" trong mô tả giữ nguyên; `needsHeadphones` thì thêm "Cần tai nghe."
8. Nút chữ "Đặt lại lớp này" (`accent`): âm lượng về `defaultVolume`, pan 0, cắt trầm 20, cắt chói 20 000, độ sống 0, xóa `params` → một lần `model.updateLayer(id:)`.

### 6.4 Tần số (`FrequencyView`, noize-ui-library)

1. Đầu trang: `eyebrow` "Áp lên cả mix · \(model.mix.title)"; `title1` "Tần số"; bên phải nút tròn 40 `arrow.counterclockwise` → xác nhận "Đặt lại tần số về phẳng?" → `model.resetEQ()`.
2. NoizeSegmentedControl "Đơn giản" | "Nâng cao", cách trên 14, lưu ở `@AppStorage("ui.frequencyMode")`, mặc định "Đơn giản".
3. Chế độ Đơn giản, GlassCard:
   - Đồ thị nhỏ chỉ đọc cao 100 (EQGraph tắt cử chỉ, không nhãn, không phổ) để thấy hình dạng.
   - "Màu âm": NoizeSlider −1…1 → `model.updateEQ { $0.tilt = v }`; nhãn trái "Trầm ấm", phải "Sáng rõ", nấc giữa "Cân bằng".
   - "Cắt chói": NoizeSlider log 1 000–20 000 → `highCutHz`; 20 000 hiện "Tắt".
4. Chế độ Nâng cao: EQGraph (4.14). Dưới đồ thị, khi có điểm đang chọn: hàng "125 Hz" `headline`, hai nút tròn −/+ (±0,5 dB), giá trị "+4,0 dB" `bodyStrong` tabular, nút "Về 0". Không chọn điểm: hàng hai ô chạm "Cắt trầm: 40 Hz" và "Cắt chói: 10 kHz", chạm mở alert nhập số.
5. Hàng chip preset EQ (cả hai chế độ), cuộn ngang. Chip được chọn khi `model.mix.eq` khớp mọi giá trị của preset (sai số 0,01); không khớp preset nào thì hiện thêm chip "Tùy chỉnh" ở đầu, đang chọn. Chạm preset → `model.updateEQ { $0 = preset }` (giữ nguyên `notch`). Khai báo trong `App/Features/Frequency/EQPresets.swift`:

| Preset | Cắt trầm | Cắt chói | Độ nghiêng | 31 | 63 | 125 | 250 | 500 | 1k | 2k | 4k | 8k | 16k |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Phẳng | 20 | 20 000 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| Ngủ sâu | 20 | 1 200 | −0,3 | 0 | 1 | 1 | 0 | 0 | −2 | −4 | −6 | −8 | −10 |
| Trầm ấm | 40 | 10 000 | −0,2 | 1 | 3 | 4 | 2 | 0 | −2 | −4 | −6 | −8 | −10 |
| Che tiếng nói | 80 | 12 000 | 0 | 0 | 0 | 0 | 2 | 3 | 3 | 2 | 0 | 0 | 0 |
| Bớt ù | 120 | 20 000 | 0 | −12 | −8 | −4 | −1 | 0 | 0 | 0 | 0 | 0 | 0 |
| Sáng rõ | 60 | 20 000 | 0,3 | −3 | −2 | −1 | 0 | 0 | 1 | 2 | 3 | 3 | 2 |
| Tai nghe nhỏ | 30 | 16 000 | 0 | 0 | 0 | 0 | 0 | 0 | −1 | −3 | −4 | −2 | 0 |
| Che ồn xe cộ | 20 | 8 000 | 0 | 2 | 3 | 2 | 1 | 0 | 0 | −1 | −2 | −3 | −4 |

6. SectionHeader "ÂM TẦN SỐ" và chú thích `caption`: "Các âm này là lớp trong mix, tính vào giới hạn 8 lớp."
   - Thẻ "Âm đơn tần": công tắc bật tắt. Lớp tương ứng = lớp đầu tiên có `soundID == "pure_tone"`. Bật: `model.addLayer(soundID: "pure_tone")`, rồi tìm lớp vừa thêm (lớp cuối có `soundID` đó) và `model.setLayerParameter(id:key: "carrierHz", value:)` theo giá trị đang hiện. Tắt: `model.removeLayer(id:)`. Bên dưới: HzStepper 20–20 000 (khi chưa bật vẫn chỉnh được, giữ ở `@State`, mặc định 432); NoizeSlider âm lượng; nút "Chỉnh lớp" mở LayerSheet. Dưới 40 Hz hiện chú thích "Loa điện thoại khó phát âm rất trầm; nên dùng tai nghe."; trên 8 000 Hz hiện chú thích màu `warning` "Âm rất cao, hãy để âm lượng nhỏ."
   - Thẻ "Binaural": băng `warning` "Cần tai nghe". Chip "Delta 2", "Theta 6", "Alpha 10", "Beta 18", "Gamma 40" ứng với `binaural_delta`, `binaural_theta`, `binaural_alpha`, `binaural_beta`, `binaural_gamma`. Lớp binaural hiện có = lớp có âm `engine == "tone"` và `variant == "binaural"`. Chạm chip: chưa có lớp thì thêm; có lớp khác thì `model.replaceLayer(id:with:)` (giữ âm lượng, pan, vị trí). Thanh "Nhịp" 0,5–40 Hz bước 0,1 → `beatHz`; HzStepper "Tần số nền" giới hạn 100–500 Hz → `carrierHz`. Chip đang chọn là chip của lớp hiện có; đã chỉnh "Nhịp" khác giá trị gốc thì không chip nào chọn.
   - Thẻ "Isochronic": công tắc thêm hoặc bỏ `isochronic_alpha`; thanh "Nhịp" 0,5–40 Hz; HzStepper "Tần số nền" 100–1 000 Hz. Chú thích: "Không cần tai nghe."
   - Thẻ "Solfeggio": danh sách 9 hàng 174, 285, 396, 417, 528, 639, 741, 852, 963 Hz, mỗi hàng một công tắc thêm hoặc bỏ âm `solfeggio_<hz>` (`model.toggleLayer(soundID:)`).
   - Chú thích cuối `caption` `textSecondary`: "Nghiên cứu về tác dụng của nhịp binaural và tần số Solfeggio chưa thống nhất. Hãy dùng như âm nền thư giãn."
7. Phổ: `onAppear` gọi `model.setSpectrumVisible(true)`; `onDisappear` và khi `scenePhase != .active` gọi `model.setSpectrumVisible(false)`.
8. Mix trống: đồ thị vẫn hiện, phổ phẳng; chú thích dưới đồ thị "Thêm âm để thấy phổ đang phát."

### 6.5 Phiên (`SessionsView`, noize-ui-sessions)

1. Đầu trang: `eyebrow` "Hẹn giờ cho từng mục đích"; `title1` "Phiên".
2. Khi `model.session != nil`: băng "Đang chạy" (GlassCard viền `accent` 1,5): `session.title` `headline`, "\(phaseLabel) · còn \(mm:ss)" `body`, nút "Mở" → `SessionRunView`.
3. Lưới 2 × 2 thẻ, cao 150, bo `card`, khoảng cách 12, nền gradient chéo, chữ trắng:

| Thẻ | Biểu tượng | Gradient | Dòng phụ | Mở |
|---|---|---|---|---|
| Ngủ | `moon.zzz` | #4F55DE → #8C5CF2 | "Hẹn giờ tắt, nhỏ dần" | `SleepSetupSheet` |
| Tập trung | `timer` | #0D737A → #2BB09C | "Pomodoro 25 / 5" | `PomodoroSetupSheet` |
| Thiền | `sparkles` | #854D0E → #EAB308 | "Chuông đầu, giữa, cuối" | `MeditationSetupSheet` |
| Thở | `wind` | #155E75 → #22D3EE | "4 kiểu thở có hướng dẫn" | `BreathingSetupSheet` |

4. Sheet thiết lập (`.large`), mỗi sheet có nút chính "Bắt đầu" ở chân (cao 52, nền `accent`):
   - `SleepSetupSheet`: chip phút 15, 30, 45, 60, 90, 120, "8 giờ", "Tùy chỉnh" (mở `Picker` kiểu bánh xe: giờ 0–12, phút 0–55 bước 5, tổng tối thiểu 5 phút); phân đoạn nhỏ dần như 6.1; công tắc "Mở Màn hình ngủ khi bắt đầu" (mặc định bật). Bắt đầu: `model.startSleepTimer(minutes:fadeOutSeconds:)`, chưa phát thì `model.play()`, rồi bật `model.isSleepScreenPresented` nếu công tắc bật, không thì mở `SessionRunView`. Mix trống: nút tắt kèm chú thích như 6.1.
   - `PomodoroSetupSheet`: Stepper "Tập trung" 10–90 phút bước 5; "Nghỉ ngắn" 1–30; "Nghỉ dài" 5–60 bước 5; "Nghỉ dài sau" 2–8 chu kỳ; "Số chu kỳ" 1–12; công tắc "Tự chuyển pha"; Picker "Âm khi nghỉ": "Giữ mix hiện tại" (nil) cùng mọi bộ âm có `purpose` là `relax` hoặc `meditate`; Picker "Chuông chuyển pha": Chuông xoay, Chuông chùa, Cồng, Chuông gió. Giá trị mặc định lấy từ `PomodoroConfig()`. Bắt đầu: `model.startPomodoro(config)`, chưa phát thì `model.play()`.
   - `MeditationSetupSheet`: chip phút 5, 10, 15, 20, 30, 45, 60, "Tùy chỉnh" (1–120); phân đoạn "Chuẩn bị" 0, 10, 30, 60 giây; Picker "Chuông giữa" Không, 1, 2, 3, 5, 10, 15 phút; Picker "Loại chuông"; Stepper "Số tiếng chuông đầu" 1–3 và "Số tiếng chuông cuối" 1–5; công tắc "Giữ âm nền khi thiền". Bắt đầu: `model.startMeditation(config)`.
   - `BreathingSetupSheet`: danh sách 4 `BreathingPattern.presets`, mỗi hàng có tên và sơ đồ 4 vạch tỉ lệ theo số giây (hít vào `playing`, giữ `textSecondary`, thở ra `accent`) kèm chữ "4 · 7 · 8"; chip phút 1, 3, 5, 10, 15, 20; công tắc "Âm báo đầu mỗi pha" (`toneCues`), "Rung nhẹ" (`haptics`). Bắt đầu: `model.startBreathing(config)`.
5. `SessionRunView` (phủ toàn màn hình, nền `AppBackground`; thiền dùng nền tối hơn #05070F):
   - Đầu: nút `chevron.down` (thu màn chạy, phiên vẫn chạy) bên trái; `session.title` `headline` giữa.
   - Giữa: TimerRing (4.16) với ngủ, tập trung, thiền; BreathingOrb (4.17) với thở, kèm dòng "Còn \(mm:ss)" phía dưới.
   - Pomodoro: dưới vòng là dãy chấm chu kỳ 8 pt cách 8 (đã xong đặc `playing`, hiện tại viền `playing`, chưa tới `#FFFFFF33`).
   - Chân: nút chính "Tạm dừng" / "Tiếp tục" (`model.pauseSession()`, `model.resumeSession()`); nút phụ "Kết thúc" → xác nhận "Kết thúc phiên?" → `model.cancelSession()` rồi đóng. Pomodoro thêm nút "Bỏ qua pha" (`model.skipSessionPhase()`).
   - Thiền: sau 10 giây không chạm thì ẩn nút và chữ phụ, chỉ còn vòng và giờ (`controlsAutoHide`); chạm hiện lại.
   - Phiên kết thúc tự nhiên (`model.session` thành nil khi màn đang mở và người dùng không bấm Kết thúc): hiện trạng thái hoàn thành: biểu tượng `checkmark.circle` 56 pt `playing`, chữ "Xong phiên" `title2` và câu theo loại ("Bạn đã thiền 15 phút.", "Bạn đã hoàn thành 4 chu kỳ tập trung.", "Bạn đã thở 5 phút."), nút "Đóng"; rung `success()`.
   - Thở: đổi pha thì gọi `NoizeHaptics.breath()` nếu bật rung (âm báo do AppModel lo).

### 6.6 Màn hình ngủ (`SleepScreenView`, noize-ui-listen)

- Nền #000000 tràn màn hình ở mọi giao diện; `.statusBarHidden(true)`; `.persistentSystemOverlays(.hidden)`.
- Vòng tròn mờ đường kính 300 tâm tại 40% chiều cao, viền 1 pt `sleepRed` độ mờ 0,10.
- Đồng hồ "HH:mm" (24 giờ) vai trò `display`, màu `sleepRed` độ mờ 0,58, tâm tại 40% chiều cao, cập nhật bằng `TimelineView(.everyMinute)`.
- Dưới đồng hồ 20 pt: dòng 17 pt `sleepRed` độ mờ 0,42: có phiên ngủ "Còn \(n) phút · \(mix.title)"; không thì "\(mix.title)"; phiên vừa hết "Đã hết giờ hẹn". Dưới nữa 16 pt: vạch tiến độ 150 × 2 nền `sleepRed` độ mờ 0,15, phần đầy độ mờ 0,5 theo `session.progress` (ẩn khi không có phiên).
- Gợi ý đáy, cách đáy 64: "Chạm để hiện điều khiển · vuốt xuống để thoát" 13 pt độ mờ 0,28; tự ẩn sau 5 giây đầu.
- Chạm bất kỳ: hiện hàng điều khiển cách đáy 120 trong 10 giây: nút tròn 64 viền `sleepRed` độ mờ 0,5 phát/dừng; nút "+15 phút" (cùng cách tính như 6.1); nút `chevron.down` "Thoát". Mọi chữ, biểu tượng màu `sleepRed`.
- Vuốt xuống quá 120 pt hoặc bấm "Thoát" → `model.isSleepScreenPresented = false`.
- `onAppear`: `UIApplication.shared.isIdleTimerDisabled = model.settings.keepScreenOnInSleepScreen`. `onDisappear`: đặt lại `false`.
- Không có chuyển động trừ đồng hồ đổi số. Không rung.

### 6.7 Đã lưu (`SavedView`, noize-ui-listen)

1. Đầu trang: `eyebrow` "\(savedMixes.count) mix của bạn · \(scenes.count) gợi ý"; `title1` "Đã lưu"; bên phải nút "Lưu mix" (`plus`, capsule viền `accent`) → `SaveMixSheet`, tắt khi mix trống.
2. SectionHeader "CỦA BẠN" với nút "Sắp xếp" / "Xong" (bật tắt `EditMode`). Danh sách `List` kiểu `.plain`, `.scrollContentBackground(.hidden)`, mỗi hàng nền `surface` bo 16, cao 68:
   - Ô biểu tượng 44 bo 12, nền màu `colorHex` độ mờ 0,2, biểu tượng `symbol` 20 pt màu `colorHex`.
   - Tên `headline`; dòng phụ `caption` `textSecondary`: tóm tắt lớp (3.9) của `saved.mix`; nếu có cắt tần thì thêm " · \(cắt trầm)–\(cắt chói)" (vd "Nâu + Mưa nhẹ · 20 Hz–1,2 kHz").
   - Nút tròn 32 nền `accent`, `play.fill` → `model.applySaved(saved)`. Chạm hàng cũng làm vậy.
   - Vuốt trái: "Xóa" (`.destructive`) → `model.deleteSaved(id:)` ngay, không hỏi; toast hiện `model.undoLabel` kèm nút "Hoàn tác" 5 giây gọi `model.undo()`. Vuốt phải: hai nút, "Sửa" (nền `accent`, `slider.horizontal.3`) và "Đổi tên" (nền xám đặc, `pencil`). Menu giữ lâu có cùng hai mục, thêm "Cập nhật bằng mix hiện tại" (`model.overwriteSaved(id:)`, tắt khi mix trống) và "Xóa".
   - "Sửa" = vào trang chỉnh sửa: `model.applySaved(saved)` (phát luôn như chạm hàng) rồi chuyển sang tab Nghe (đổi `@SceneStorage("ui.tab")` sang `.listen`); ở đó thấy các lớp, chỉnh được mọi thứ như mix thường (6.1, 6.3) và có hàng "Lưu thay đổi" khi đã sửa. Nếu mix này đang là mix hiện tại (kể cả đã chỉnh dở) thì không nạp lại, chỉ chuyển tab, để không mất chỉnh sửa chưa lưu.
   - "Đổi tên" → `SaveMixSheet` ở chế độ đổi tên (tên, biểu tượng, màu).
   - Kéo sắp xếp khi ở chế độ sửa → `model.moveSaved(from:to:)`.
   - Rỗng: biểu tượng `bookmark` 44 pt `textSecondary`, "Chưa có mix nào" `headline`, "Trộn âm bạn thích rồi bấm Lưu mix để dùng lại." `body`, nút "Mở Âm thanh" → tab Âm thanh.
3. SectionHeader "GỢI Ý". Mỗi mục đích một nhóm: tên nhóm `headline` cách trên 16, rồi hàng SceneCard cỡ thường cuộn ngang. Thứ tự nhóm: các mục trong `settings.purposes` trước, rồi sleep, focus, relax, meditate, mask, baby, frequency. Tên nhóm: Ngủ, Tập trung, Thư giãn, Thiền, Che ồn, Ru bé, Tần số.
4. `SaveMixSheet` (`.large`), hai chế độ: lưu mới (tiêu đề "Lưu mix") và đổi tên (tiêu đề "Đổi tên mix").
   - Ô tên (bo `field`, nền `surface`, tối đa 40 ký tự), mặc định `model.mix.title` khi lưu mới, tên cũ khi đổi tên. Tên chỉ có khoảng trắng thì nút Lưu tắt.
   - "Biểu tượng": lưới 6 cột × 4 hàng ô 48 pt bo 12, 24 SF Symbols theo thứ tự: `moon.zzz`, `moon.stars`, `bed.double`, `sparkles`, `leaf`, `drop`, `cloud.rain`, `wind`, `flame`, `sun.max`, `sun.haze`, `cup.and.saucer`, `book`, `headphones`, `music.note`, `bell`, `heart`, `brain.head.profile`, `figure.mind.and.body`, `house`, `car`, `airplane`, `pawprint`, `waveform`. Ô chọn: nền màu đang chọn độ mờ 0,25, viền 2 pt màu đó.
   - "Màu": 12 chấm tròn 32 (3.3) chia 2 hàng; chấm chọn có vòng trắng 2 pt bao ngoài.
   - Xem trước hàng như ở danh sách.
   - "Lưu": lưu mới → `model.saveCurrentMix(name:symbol:colorHex:)`, `success()`; đổi tên → `model.renameSaved(id:name:symbol:colorHex:)`. Đóng sheet.

### 6.8 Cài đặt (`SettingsView`, noize-ui-sessions)

`NavigationStack` + `Form` (`.scrollContentBackground(.hidden)`, nền `AppBackground`, hàng nền `surface`). Tiêu đề "Cài đặt", nút "Xong" bên phải. Mọi thay đổi qua `model.updateSettings { ... }`.

| Nhóm | Mục | Điều khiển và giá trị | Chú thích dưới nhóm |
|---|---|---|---|
| Âm thanh | Giới hạn âm lượng | NoizeSlider 30–100%, nấc 10% → `maxVolume` | "Âm lượng tổng không vượt quá mức này." |
| | To dần khi bắt đầu | Picker 0, 1, 3, 5, 10 giây → `fadeInSeconds` | |
| | Nhỏ dần mặc định khi hẹn giờ | Picker 10 giây, 1, 3, 5, 10 phút → `defaultFadeOutSeconds` | |
| | Phát cùng nhạc của app khác | Toggle → `mixWithOthers` | "Bật để nghe Noize cùng podcast hay nhạc. Khi bật, màn hình khóa có thể không hiện nút điều khiển của Noize." |
| Giao diện | Giao diện | Picker Tối, Sáng, Theo máy → `theme` | |
| | Rung nhẹ khi chạm | Toggle → `haptics` | |
| | Giữ màn hình sáng ở Màn hình ngủ | Toggle → `keepScreenOnInSleepScreen` | "Màn hình sáng tốn pin; nên cắm sạc khi ngủ." |
| Mục đích của bạn | 7 hàng có dấu tích (chọn nhiều) | → `purposes` theo thứ tự chọn | "Bộ nhanh ở tab Nghe xếp theo mục đích bạn chọn." |
| Dữ liệu | Sao lưu ra file | Nút → `try model.exportBackup()` rồi mở bảng chia sẻ hệ thống (`UIActivityViewController` bọc trong `UIViewControllerRepresentable`); lỗi thì `toast` "Không tạo được file sao lưu." | |
| | Khôi phục từ file | Nút → `fileImporter([.json])` → xác nhận "Thay mix đã lưu và cài đặt bằng dữ liệu trong file?" → `try model.importBackup(from:)`; lỗi thì `toast` "File sao lưu không đọc được." | |
| | Âm của bạn | Chữ "\(importedSounds.count) file" | |
| | Xóa toàn bộ dữ liệu | Nút chữ `error` → xác nhận hai bước ("Xóa mọi mix đã lưu, âm nhập và cài đặt?" rồi "Không hoàn tác được. Xóa hẳn?") → `model.resetAllData()` | |
| Sức khỏe | 4 dòng chữ | "Nghe lâu nên để âm lượng vừa phải; tai ù hay đau thì dừng lại." · "Với trẻ nhỏ: đặt điện thoại xa nôi và mở nhỏ." · "Nghiên cứu về binaural và Solfeggio chưa thống nhất." · "Noize không phải thiết bị y tế." | |
| Về Noize | Phiên bản | "1.0.0 (1)" từ `CFBundleShortVersionString` và `CFBundleVersion` | "Mọi âm trong Noize được tạo bằng thuật toán ngay trên máy, không dùng file thu âm, nên không lặp vòng và không cần mạng. Âm bạn nhập chỉ nằm trong máy bạn. Noize không thu thập dữ liệu, không quảng cáo, không cần tài khoản." |
| | Xem lại hướng dẫn | Nút → `model.updateSettings { $0.onboardingDone = false }` (RootView tự mở Lần đầu mở) | |

Tên 7 mục đích: Ngủ (`moon.zzz`), Tập trung (`target`), Giảm căng thẳng, thư giãn (`leaf`), Thiền (`sparkles`), Che ồn (`shield`), Ru bé (`heart`), Tần số và sóng não (`waveform.path.ecg`). Khai báo một lần trong `App/DesignSystem/PurposeUI.swift`: `extension Purpose { var displayName: String; var shortName: String; var symbol: String }` (`shortName` dùng cho tên nhóm ở Đã lưu: Ngủ, Tập trung, Thư giãn, Thiền, Che ồn, Ru bé, Tần số).

### 6.9 Lần đầu mở (`OnboardingView`, noize-ui-sessions)

Phủ toàn màn hình, nền `AppBackground`, 3 bước trong `TabView` kiểu trang (`.tabViewStyle(.page(indexDisplayMode: .never))`) nhưng chỉ chuyển bằng nút. Đầu màn: 3 chấm tiến độ 8 pt; bước 2 và 3 có nút `chevron.left` "Quay lại"; bước 1 có nút chữ "Bỏ qua" bên phải → `model.completeOnboarding(purposes: [], startScene: nil)`.

1. "Bạn dùng Noize để làm gì?" `title1`; dòng phụ "Chọn một hoặc nhiều mục. Đổi lại được trong Cài đặt." `body`. Lưới 2 cột, 7 ô cao 64 bo 18 (biểu tượng và `displayName` của Purpose); ô chọn viền `accent` 1,5 và nền `accent` độ mờ 0,16. Nút "Tiếp tục" tắt khi chưa chọn mục nào.
2. "Chọn bộ âm khởi đầu" `title1`. Danh sách tối đa 6 SceneCard cỡ thường xếp thành lưới 2 cột: lấy 2 bộ đầu của mỗi mục đích đã chọn theo thứ tự trong `model.scenes`. Chạm thẻ: chọn và gọi `model.applyScene(scene)` để nghe ngay. Nút "Tiếp tục" tắt khi chưa chọn.
3. "Vài mẹo nhỏ" `title1`, ba hàng (biểu tượng 28 pt `accent`, tiêu đề `headline`, mô tả `body`):
   - `lock.fill` "Phát cả khi khóa máy" — "Khóa màn hình, Noize vẫn phát. Điều khiển ngay trên màn hình khóa."
   - `timer` "Hẹn giờ ngủ" — "Âm nhỏ dần rồi tắt, không làm bạn giật mình."
   - `square.grid.2x2` "Tự trộn âm" — "Thêm tới 8 lớp và chỉnh Hz cho từng lớp."
   Nút "Bắt đầu" → `model.completeOnboarding(purposes:startScene:)` với mục đích theo thứ tự đã chọn và bộ âm đã chọn.

## 7. Biểu tượng

- Biểu tượng của âm, nhóm âm, bộ âm: lấy `symbol` từ catalog hoặc scenes, qua `SymbolImage` (4.19) với `fallbackSymbol`, cuối cùng `"waveform"`. Âm nhập dùng `waveform`. Ô tiếng ồn màu dùng ô màu (3.3) thay biểu tượng.
- Biểu tượng cố định trong giao diện (đều có từ iOS 16 trở về trước):

| Chỗ dùng | SF Symbol |
|---|---|
| 5 tab | `headphones`, `square.grid.2x2`, `slider.vertical.3`, `timer`, `bookmark` |
| Phát, dừng | `play.fill`, `pause.fill` |
| Cài đặt, hẹn giờ, Màn hình ngủ | `gearshape`, `timer`, `moon.zzz` |
| Âm lượng | `speaker.fill`, `speaker.wave.3.fill`, `speaker.slash.fill` |
| Thêm, bỏ, đóng, xóa | `plus`, `xmark`, `xmark.circle.fill`, `trash` |
| Tìm, đặt lại, sửa, sắp xếp | `magnifyingglass`, `arrow.counterclockwise`, `pencil`, `line.3.horizontal` |
| Nhập, sao lưu | `square.and.arrow.down`, `square.and.arrow.up` |
| Cần tai nghe | `headphones` |
| Mở, thu khay; quay lại; thoát | `chevron.up`, `chevron.down`, `chevron.left` |
| Hoàn thành, thông tin, cảnh báo | `checkmark.circle`, `info.circle`, `exclamationmark.triangle` |
| Khóa máy (mẹo) | `lock.fill` |

## 8. Trợ năng

- VoiceOver: mọi nút có nhãn tiếng Việt; thanh trượt có nhãn, giá trị đã định dạng và hành động điều chỉnh; ô âm và thẻ bộ âm có trait `.isSelected` khi đang dùng; nhãn mục có trait `.isHeader`. Thứ tự đọc theo thứ tự nhìn từ trên xuống. Cột sóng, quầng sáng, nền là trang trí: `.accessibilityHidden(true)`.
- Dynamic Type: cỡ chữ theo 3.4; toàn app tối đa `accessibility2`; lưới ô âm và thanh tab tối đa `xxLarge`. Ở `accessibility1` trở lên, hàng điều khiển tab Nghe xếp thành hai dòng (dùng `ViewThatFits`), lưới ô âm đổi 2 cột.
- Tương phản: chữ nội dung ≥ 4,5:1 với nền ở cả hai giao diện; `textTertiary` chỉ cho chữ gợi ý. Biểu tượng và viền trạng thái ≥ 3:1.
- Vùng chạm ≥ 44 × 44 cho mọi phần tử chạm được, kể cả nút `xmark` nhỏ (dùng `.contentShape` và khung 44).
- Giảm chuyển động, Giảm độ trong suốt: theo 3.6 và 3.7.
- Không truyền đạt thông tin chỉ bằng màu: ô đang phát có viền, cột sóng và giá trị VoiceOver; cảnh báo có biểu tượng kèm chữ.

## 9. Chuỗi giao diện chính

| Chỗ | Chuỗi |
|---|---|
| Tên app trên màn hình chính | Noize |
| Tab | Nghe · Âm thanh · Tần số · Phiên · Đã lưu |
| Tiêu đề tab | Âm thanh · Tần số · Phiên · Đã lưu (tab Nghe dùng lời chào theo giờ) |
| Nhãn mục | ĐANG PHÁT · BỘ NHANH · CỦA BẠN · GỢI Ý · ÂM TẦN SỐ |
| Nút chung | Phát · Tạm dừng · Tiếp tục · Kết thúc · Bắt đầu · Lưu · Lưu mix · Xong · Hủy · Xóa · Sửa · Đặt lại · Nghe thử · Dừng · Thêm vào mix · Bỏ khỏi mix · Xem tất cả · Mở · Đóng · Đổi tên · Lưu thay đổi · Lưu mới |
| Khay trộn | Đang trộn · \(n)/8 lớp · Xóa hết |
| Âm thanh | Tìm âm, ví dụ: mưa, quạt, chuông · Tất cả · Của bạn · Nhập âm · \(n) kết quả · Không có âm nào khớp "\(q)". · Đang nhập… |
| Bảng chỉnh lớp | Âm lượng · Trái phải · Trái · Giữa · Phải · Tông riêng · Cắt trầm · Cắt chói · Tắt · Độ sống · Thông số riêng · Đặt lại lớp này · Cần tai nghe. |
| Tần số | Đơn giản · Nâng cao · Màu âm · Trầm ấm · Cân bằng · Sáng rõ · Tùy chỉnh · Âm đơn tần · Binaural · Isochronic · Solfeggio · Nhịp · Tần số nền · Chỉnh lớp · Về 0 · Nhập tần số |
| Phiên | Hẹn giờ cho từng mục đích · Ngủ · Tập trung · Thiền · Thở · Đang chạy · Bỏ qua pha · Xong phiên |
| Pha | Tập trung · Nghỉ ngắn · Nghỉ dài · Chuẩn bị · Thiền · Hít vào · Giữ · Thở ra (nhãn pha thật lấy từ `session.phaseLabel`) |
| Chuông | Chuông xoay · Chuông chùa · Cồng · Chuông gió |
| Màn hình ngủ | Còn \(n) phút · Đã hết giờ hẹn · Chạm để hiện điều khiển · vuốt xuống để thoát · +15 phút · Thoát |
| Xác nhận | Bỏ lớp \(tên)? · Bỏ hết các lớp? · Đặt lại tần số về phẳng? · Kết thúc phiên? · Kết thúc phiên \(title) đang chạy? |

Thông báo nhỏ (`toast`) do AppModel đặt; giao diện chỉ đặt ba chuỗi: "Đã chỉnh về khoảng 20–20.000 Hz", "Không tạo được file sao lưu.", "File sao lưu không đọc được."

## 10. Tiêu chí nghiệm thu giao diện

Chụp ảnh từng màn trên máy ảo iPhone SE (3rd generation) và iPhone 15 Pro, giao diện tối và sáng, với dữ liệu mẫu `PreviewData` (mix 3 lớp có phiên ngủ; mix trống; 8 lớp; 3 mix đã lưu; 2 âm nhập). noize-qa lưu ảnh vào `build/screenshots/`.

| Mã | Tiêu chí |
|---|---|
| AC-UI-1 | Không chữ nào bị cắt hoặc chồng lên phần tử khác trên cả hai máy, ở cỡ chữ mặc định. |
| AC-UI-2 | Ở Dynamic Type `accessibility1`, mọi màn vẫn đọc được, cuộn được, không phần tử nào chồng lấn; hàng điều khiển tab Nghe xuống hai dòng. |
| AC-UI-3 | Giao diện sáng: mọi chữ nội dung đạt tương phản ≥ 4,5:1 (kiểm bằng Accessibility Inspector). |
| AC-UI-4 | Thanh tab nổi không che nội dung cuối danh sách ở cả 5 tab, kể cả khi mini player hoặc khay trộn đang hiện. |
| AC-UI-5 | Chạm ô âm: ô đổi trạng thái trong 0,1 giây; mix đủ 8 lớp thì ô chưa phát mờ đi và có thông báo khi chạm. |
| AC-UI-6 | Tìm "mua" ra mọi âm có chữ "Mưa"; tìm "dem" ra "Côn trùng đêm"; tìm "ngu" ra các âm có thẻ ngủ. |
| AC-UI-7 | Kéo điểm 125 Hz trên đồ thị đổi `mix.eq.bands[2]` theo bước 0,5 dB, kẹp −18…+6; chạm đúp về 0. |
| AC-UI-8 | Chọn preset EQ thì chip preset sáng; chỉnh tay một dải thì chip "Tùy chỉnh" hiện và sáng. |
| AC-UI-9 | Mini player hiện ở tab Tần số, Phiên, Đã lưu khi mix có lớp; ẩn ở tab Nghe, Âm thanh và khi mix trống. |
| AC-UI-10 | Màn hình ngủ: nền đen, chữ đỏ cam, không thanh trạng thái; điều khiển hiện khi chạm và tự ẩn sau 10 giây; vuốt xuống thì thoát. |
| AC-UI-11 | Bật Giảm chuyển động: không còn quầng thở, cột sóng đứng yên, quả cầu thở không co giãn. |
| AC-UI-12 | VoiceOver đọc đúng nhãn và giá trị của nút Phát, ô âm, mọi thanh trượt, điểm EQ; điều chỉnh được bằng vuốt lên xuống. |
| AC-UI-13 | Mọi biểu tượng hiện được trên iOS 16 (không ô trống); biểu tượng không có thì dùng `fallbackSymbol`. |
| AC-UI-14 | Lần đầu mở hiện khi `onboardingDone == false`, đi đủ 3 bước; sau khi xong, tab Nghe xếp bộ nhanh theo mục đích đã chọn. |
| AC-UI-15 | Đổi tab rồi quay lại giữ nguyên vị trí cuộn và bộ lọc ở tab Âm thanh. |
| AC-UI-16 | Không view nào gọi `engine` trực tiếp (kiểm bằng tìm chuỗi `.engine.` trong `App/Features/` và `App/Shell/`: không có kết quả). |

## 11. Đề xuất sửa hợp đồng — đã chốt

Lead đã đưa vào `App/AppModel.swift` và `Models.swift`. Dùng đúng tên ở cột "Hợp đồng"; không cần cách làm tạm nữa.

| Mã | Nhu cầu | Hợp đồng |
|---|---|---|
| H1 | Thêm lớp kèm tham số, lấy id | `@discardableResult addLayer(soundID:params:) -> UUID?` |
| H2 | Đổi âm của lớp, giữ âm lượng và vị trí | `replaceLayer(id:with:)` |
| H3 | Cấu hình phiên đang chạy | `sessionSpec: TimerSpec?` |
| H4 | Bỏ qua pha Pomodoro | `skipSessionPhase()` |
| H5 | "+15 phút" | `extendSession(byMinutes:)` |
| H6 | Nghe thử chuông | `previewBell(_:)` |
| H7 | Hoàn tác khi xóa | `undoLabel`, `undo()` (hoàn tác một cấp chung, xem ToastHost) |
| H8 | Cập nhật mix đã lưu bằng mix hiện tại | `overwriteSaved(id:)` |
| H9 | Bộ âm đang dùng | `activeSceneID` (tính từ `mix.sourceID`, `mix.isEdited`) |
| H10 | Nhớ lựa chọn hẹn giờ | `settings.lastSleepMinutes`, `settings.lastSleepFadeSeconds` (và `lastPomodoro`, `lastMeditation`, `lastBreathing`) |
| H11 | Quyền truy cập file khi nhập | Ghi trong chú thích `importSound(from:)`: AppModel tự mở quyền và tự đặt toast |
| H12 | Số giây nhỏ dần | `sessionSpec?.fadeOutSeconds` |

Thêm: `isHeadphoneRoute` (cảnh báo binaural khi ra loa), `shouldShowHint(_:)`, `dismissHint(_:)`, `resetHints()` (lời nhắc một lần), `handleScenePhase(_:)` (RootView gọi khi `scenePhase` đổi).
