# noize-ui-library (W2-LIBRARY)

## Đã làm
Ba thư mục `App/Features/Library/`, `Mixer/`, `Frequency/` theo 02, gắn `AppModel` thật (engine còn Mock nên chưa kêu, trạng thái đúng). Không sửa file ngoài ba thư mục (trừ file này và `CONTRACT-CHANGES.md`).

**Library (tab Âm thanh)**: `LibraryView` (đầu trang + pill "Trộn n/8", ô tìm kiếm, hàng chip lọc lưu `@SceneStorage("ui.libraryFilter")`, lưới 3 cột, 2 cột từ Dynamic Type `accessibility1`, nhóm "Của bạn" có ô "+ Nhập âm" dùng `fileImporter` + lớp phủ "Đang nhập…", giới hạn 50 âm), `LibrarySearch` (không phân biệt dấu/hoa thường, xếp hạng R-F02-4), `LibrarySoundTile`/`LibraryImportedTile`, `SoundDetailSheet` (mô tả, cảnh báo tai nghe, nghe thử 6 giây có vòng tiến độ, thêm/bỏ khỏi mix, `stopPreview` khi đóng/rời tab).

**Mixer**: `MixerTray` (thu gọn 64 / mở rộng ≤ 60% màn hình, kéo hoặc chạm đầu khay, "Lưu mix", "Xóa hết" có xác nhận), `LayerSheet` (âm lượng, trái phải, cắt trầm/chói, độ sống, thông số riêng theo `exposedParams`, ghi chú, "Đặt lại lớp này"; tự đóng khi lớp mất; có `init(layerID:)` và `init(layer:)`, tự đặt nền/detent để nơi mở chỉ cần `.sheet { LayerSheet(layerID:) }`), `LayerParameterRow` (HzStepper + thanh log cho Hz, thanh tuyến tính cho còn lại), `CutFilterRules`, `UpdateThrottle` (30 lần/giây), `SoundHint` (lời nhắc một lần: tần số, binaural, âm cao, ru bé), `ContainerMetrics`, `MixerSaveSheetLocal` (bản tạm của SaveMixSheet), `MixerSheetChrome`.

**Frequency (tab Tần số)**: `FrequencyView` (Đơn giản/Nâng cao lưu `@AppStorage("ui.frequencyMode")`, hàng chip mẫu EQ có "Tùy chỉnh", phổ bật/tắt theo tab hiện + `scenePhase`), `EQGraph` (Canvas: lưới, phổ 64 cột, đường đáp ứng, vùng cắt, tay nắm cắt, 10 điểm kéo, nhãn điểm chọn, chạm đúp về 0, VoiceOver bằng `accessibilityChildren`), `EQResponse` (RBJ 48 kHz đúng bảng masterEQ), `EQGraphGeometry`, `EQEdit`, `EQPresets`, `EQBandEditor` (hàng −/+ 0,5 dB, "Về 0", ô Cắt trầm/Cắt chói nhập số), thẻ `PureToneCard`, `BinauralCard`, `IsochronicCard`, `SolfeggioCard`, `ChipFlowLayout`.

## Build và ảnh
- `xcodegen generate` + `xcodebuild -project Noize.xcodeproj -scheme Noize -destination 'generic/platform=iOS Simulator' -derivedDataPath build/noize-ui-library build`: **BUILD SUCCEEDED**, không có cảnh báo ở file của mình (chỉ còn dòng "AppIntents metadata skipped" của Xcode). Không dùng API iOS 17, không force unwrap, `grep '.engine.'` trong ba thư mục: không có.
- Máy ảo riêng: `Noize-library-small` (iPhone SE 3rd gen) và `Noize-library-61` (iPhone 15 Pro), runtime iOS 27.2. Đã chạy trên cả hai: duyệt, tìm "mua", khay trộn mở/đóng, LayerSheet, giữ lâu ô âm → SoundDetailSheet (đang nghe thử), kéo điểm EQ (250 Hz → +4,5 dB, nhãn + hàng chỉnh đúng), đổi Đơn giản/Nâng cao (lưu qua lần mở), lời nhắc `frequencyInfo`, công tắc Âm đơn tần → "Chỉnh lớp".
- Ảnh trong `docs/progress/screens/noize-ui-library/` (JPEG): `61-*` và `se-*`, tối đủ bộ (library, tray, layer-sheet, search/sound-detail, frequency simple/advanced/tones), sáng cho library, "Của bạn", frequency simple/advanced, layer-sheet có thông số riêng. Ảnh sáng chụp từ bản sao tạm ở scratchpad ép `.light` (NoizeApp ép `settings.theme = .dark`; không sửa `NoizeApp.swift` trong worktree).
- Script độc lập (scratchpad, không commit) đã xác nhận: đáp ứng EQ đúng (peaking +6 dB tại 1 kHz, hai highPass −6,02 dB tại fc, tilt +1 = −4/+6 dB), tìm "mua" ra đủ 7 âm có chữ Mưa xếp trước, "dem" ra "Côn trùng đêm", "ngu" ra đủ 37 âm thẻ sleep, AC-F04-3 (cắt trầm 900 → cắt chói 1800).

## AC
- AC-UI-1, 4, 5, 6, 7, 8, 13, 15, 16 đạt (7: bước 0,5 dB, kẹp −18…+6, chạm đúp về 0 viết theo spec; đã kéo thử, chạm đúp chưa bấm thử bằng tay). AC-UI-2 (Dynamic Type) và AC-UI-12 (VoiceOver) mới viết theo spec, chưa kiểm trên máy: nhãn, giá trị, hành động điều chỉnh đã có cho ô âm, thanh trượt, điểm EQ, tay nắm cắt. AC-UI-3 (tương phản) chưa đo bằng Accessibility Inspector.
- AC-F02, F03 (phần giao diện), F04-1/2/3, F05-1/3 (chọn mẫu, hoàn tác do AppModel), F06-4 (kẹp 60% ở thanh trượt) đạt về giao diện. Nghe thử, âm thật, phổ thật chờ engine thật.

## Việc dở và lưu ý cho lead
1. **Merge**: có file mới nên chạy lại `xcodegen generate`. `MixerSaveSheetLocal.swift` là bản tạm; thay bằng `SaveMixSheet` của noize-ui-listen rồi xóa file (chỗ gọi: `LibraryView.sheetContent`, `case .save`).
2. **Thanh tab**: đã chuyển sang `\.tabContentInset` của Shell (xem "Lượt 2"); `TabBarClearance` đã xóa.
3. **Hai tài liệu lệch nhau** (đã chọn và ghi CONTRACT-CHANGES): bảng mẫu EQ (làm theo 02 + "Tập trung" của 01; hậu quả: áp bộ "Ngủ sâu" thì chip "Tùy chỉnh" sáng vì `scenes.json` theo 01), quy tắc cắt tần (theo 01). Thứ tự chip: theo 02 ("Của bạn" cuối, luôn hiện) thay vì 01 R-F02-1.
4. Giữ lâu ô âm nhập mở `confirmationDialog` (Nghe thử, Đổi tên, Xóa) thay cho `contextMenu`, vì SoundTile đã có `onLongPressGesture` riêng nên `contextMenu` không đáng tin. Chưa chạy được luồng nhập/đổi tên/xóa vì AppModel còn giả (`importSound` chỉ đặt toast).
5. Lời nhắc một lần: "Đã hiểu" chỉ tắt trong lần mở app này, "Không nhắc lại" ghi `dismissHint`. Binaural ra loa ngoài nhắc lại mỗi lần (R-F06-8). `hint.highVolume`, `hint.eqAdvancedActive` ở tab Nghe không thuộc phần mình (`eqAdvancedActive` đã có ở chế độ Đơn giản).
6. Phổ chỉ bật khi tab Tần số hiện, app ở trước và đang ở chế độ Nâng cao (nơi vẽ phổ), hơi chặt hơn spec để tiết kiệm pin.
7. Chưa làm: nhập nhiều file một lần (02 cho một file), hàng "Khoét ù tai" (Bản 2, `FeatureFlags.tinnitus`).

## Đề xuất hợp đồng
Đã ghi 7 dòng vào `docs/CONTRACT-CHANGES.md`: bảng mẫu EQ lệch, quy tắc cắt tần lệch, kẹp 60% lớp tần số ở AppModel, engine hiểu `params` rỗng khi đặt lại lớp, `HzStepper` thêm `step`, ô màu "Trắng" giao diện sáng, vùng an toàn và chip FloatingTabBar.

## Lượt 2 (sau merge; lead cho sửa `App/DesignSystem/`)
Build xanh, không cảnh báo (`xcodebuild ... generic/platform=iOS Simulator`). Không boot máy ảo, không chụp ảnh: chưa kiểm bằng mắt, lead kiểm ở cổng.
1. **Thanh tab**: Library và Frequency dùng `.noizeTabBottomInset()` (`TabBarMetrics`). Frequency: thay `.padding(.bottom, ...)` ở cuối ScrollView (mini player đã nằm trong `tabContentInset`). Library: danh sách `.padding(.bottom, chiều cao khay + 12).noizeTabBottomInset()`; khay trộn là overlay cách đáy vùng an toàn đúng `tabContentInset` (thanh tab + 12), ẩn khi gõ tìm kiếm. Đã xóa `TabBarClearance.swift` (đọc cửa sổ trong `body`); `ContainerMetrics` (đo bằng GeometryReader + PreferenceKey, chỉ để tính 60% chiều cao cho khay) chuyển sang `Mixer/ContainerMetrics.swift`.
2. **`HzStepper`** thêm `step: Double?`: có giá trị thì nút −/+ đổi theo `step`, giữ nút lặp ×10 sau 1 giây, ×100 sau 2,5 giây; không truyền thì chạy y như cũ. `LayerParameterRow` truyền `step` khi `ParamSpec.step ≥ 1` (vd `pitchHz` bước 10); bước 0,1 giữ `fineStep` (R-F06-3: nút −/+ của tần số nền vẫn 1 Hz).
3. **Ô màu "Trắng"**: thêm `NoizeColor.swatchBorder` (trắng mờ ở nền tối, `#1C203359` ở nền sáng); `SoundTile` dùng nó cho viền ô màu tiếng ồn.
