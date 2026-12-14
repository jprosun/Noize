# noize-w6-ui (đợt 6, nhóm UI)

Góp ý N1 của chủ nhân (docs/12 hàng N1): **mix đã lưu vẫn vào trang chỉnh sửa như thường**. Nhánh `wave6/ui`, từ main a9e8736. Chỉ sửa `App/Features/*` và docs; không đụng `AppModel.swift`, `NoizeApp.swift`, `Packages/`. Không cần đề xuất sửa hợp đồng: mọi việc làm bằng `applySaved`, `overwriteSaved`, `renameSaved`, `saveCurrentMix` sẵn có.

## Đã đổi

| Chỗ | Trước | Sau |
|---|---|---|
| Tab Nghe, chạm LayerChip | `LayerSheetLocal` (chỉ âm lượng, tắt tiếng, bỏ lớp) | `LayerSheet(layerID:)` đầy đủ: âm lượng, trái phải, cắt trầm/chói, độ sống, thông số riêng, đặt lại lớp. `LayerSheetLocal.swift` đã xóa |
| Khay trộn (tab Âm thanh), "Lưu mix" | `MixerSaveSheetLocal` (24 biểu tượng giản lược, không xem trước) | `SaveMixSheet(mode: .new)`. `MixerSaveSheetLocal.swift` đã xóa. Đủ 100 mix thì chỉ báo toast `AppText.maxSaved` (như R-F08-4), không mở sheet |
| Tab Đã lưu, vuốt phải / menu giữ lâu "Sửa" | mở sheet đổi tên, biểu tượng, màu | **nạp mix vào trang chỉnh sửa**: `model.applySaved` rồi chuyển sang tab Nghe (khóa `@SceneStorage("ui.tab")`) |
| Tab Đã lưu, mục mới "Đổi tên" | (không có) | mở `SaveMixSheet(mode: .edit)` như "Sửa" cũ; tiêu đề sheet "Đổi tên mix" |
| Tab Nghe, mix đã lưu đã chỉnh | không có chỗ ghi lại, chỉ menu giữ lâu bên Đã lưu | hàng `ListenSaveChangesRow` dưới tên mix: "Lưu thay đổi" (`overwriteSaved`) và "Lưu thành mix mới" (`SaveMixSheet(mode: .new)`) |

File mới: `App/Features/Listen/ListenSaveChangesRow.swift`. Thêm hai thuộc tính vào extension `AppModel` ở `ListenText.swift` (không động `AppModel.swift`): `sourceSavedMix` (mix đã lưu mà mix hiện tại bắt nguồn) và `isEditingSavedMix` (`sourceID` bắt đầu bằng `saved:` và `isEdited == true`).

Quyết định nhỏ:
- "Sửa" khi mix đó **đang là mix hiện tại** (kể cả đã chỉnh dở): chỉ chuyển sang tab Nghe, không nạp lại, để không mất chỉnh sửa chưa lưu. Mix khác thì `applySaved` như chạm hàng (có hoàn tác và phát luôn).
- Hàng lưu chỉ hiện khi `isEdited == true`. Nếu mix đã lưu bị xóa trong lúc đang chỉnh thì mất nút "Lưu thay đổi", còn "Lưu thành mix mới".
- "Lưu thành mix mới" mặc định tên = tên mix cũ (SaveMixSheet lấy `mix.title`, nay không còn hậu tố vì `title` là tên gốc); lưu xong `sourceID` trỏ sang mix mới nên hàng biến mất.
- VoiceOver: "Lưu thay đổi" đọc "Lưu thay đổi vào “tên”"; vùng chạm 44; chữ lớn thì hai nút xếp hai dòng.
- Khay trộn **không** thêm nút "Lưu thay đổi" (docs/01 R-F08-7 cũ ghi ở khay trộn; giờ nằm ở tab Nghe theo yêu cầu). Đã ghi dòng chờ lead ở `docs/CONTRACT-CHANGES.md` để sửa chữ docs/01 F08.

Docs đã cập nhật: `docs/02-GIAO-DIEN.md` mục 5 (bảng sheet), 6.1 (điểm 3b và 4), 6.3, 6.7 (vuốt, menu, tiêu đề sheet), 9 (chuỗi).

## Kiểm

- `xcodegen generate` + `xcodebuild` cho máy ảo (`generic/platform=iOS Simulator`, `-derivedDataPath build/w6-ui`): sạch, không lỗi, không cảnh báo mới (xem commit).
- Không chạy `swift test`: không đụng `Packages/`, không đổi logic có test phủ.
- **Chưa chạy trên máy ảo** (lead dùng máy ảo duy nhất). Chưa chụp ảnh.

## Lead kiểm trên máy ảo (từng bước chạm)

Chuẩn bị: mở app với `-noizeSkipOnboarding -noizeScenario saved` (3 mix: Ngủ sâu, Tập trung, Che ồn quán cà phê) hoặc tự lưu 1–2 mix.

1. **Sửa = vào trang chỉnh sửa.** Tab **Đã lưu** → vuốt phải hàng "Ngủ sâu" → chạm **Sửa**. Kỳ vọng: nhảy sang tab **Nghe**, tên "Ngủ sâu", hàng "ĐANG PHÁT" có 3 chip (Nâu, Mưa nhẹ, Quạt), mix đang phát; chưa có hàng lưu (chưa chỉnh).
2. **Bảng lớp đầy đủ ở tab Nghe.** Chạm chip "Mưa nhẹ". Kỳ vọng: sheet có Âm lượng, Trái phải, Tông riêng (Cắt trầm, Cắt chói), Độ sống, Thông số riêng, "Đặt lại lớp này", nút tắt tiếng và thùng rác (giống mở từ tab Âm thanh). Kéo thanh Âm lượng xuống ~30%, bấm **Xong**.
3. **Hàng lưu hiện.** Kỳ vọng: tên thành "Ngủ sâu (đã chỉnh)", dưới dòng phụ có hai capsule **Lưu thay đổi** (nền accent) và **Lưu thành mix mới** (viền).
4. **Lưu thay đổi.** Chạm **Lưu thay đổi**. Kỳ vọng: toast "Đã lưu thay đổi vào “Ngủ sâu”", hậu tố "(đã chỉnh)" và hàng lưu biến mất. Sang tab **Đã lưu**, chạm hàng "Ngủ sâu" để nạp lại: lớp Mưa nhẹ vẫn ở 30%.
5. **Lưu thành mix mới.** Ở tab Nghe chỉnh lại một lớp (vd chạm chip Quạt, kéo Trái phải), chạm **Lưu thành mix mới**. Kỳ vọng: sheet "Lưu mix" (có xem trước, 24 biểu tượng), tên gợi ý "Ngủ sâu", đổi thành "Ngủ sâu 2" → **Lưu**. Kỳ vọng: toast "Đã lưu “Ngủ sâu 2”", hàng lưu biến mất, tab Đã lưu có 4 mix, mix "Ngủ sâu" gốc không đổi.
6. **Sửa khi đang chỉnh dở không mất việc.** Ở tab Nghe với mix "Ngủ sâu 2", chỉnh một lớp (hàng lưu hiện). Sang **Đã lưu**, vuốt phải "Ngủ sâu 2" → **Sửa**. Kỳ vọng: về tab Nghe, **giữ nguyên** chỉnh sửa (vẫn "(đã chỉnh)", hàng lưu còn).
7. **Đổi tên riêng.** Tab Đã lưu → vuốt phải một hàng → **Đổi tên** (nút xám): sheet tiêu đề "Đổi tên mix", sửa tên/biểu tượng/màu → **Lưu**; mix hiện tại (nếu là mix đó) không bị nạp lại. Giữ lâu một hàng: menu có Sửa, Đổi tên, Cập nhật bằng mix hiện tại, Xóa.
8. **Khay trộn dùng SaveMixSheet.** Tab **Âm thanh** (mix có lớp) → mở rộng khay → **Lưu mix**. Kỳ vọng: cùng sheet "Lưu mix" như bước 5 (có "Xem trước"); lưu được. (Thử đủ 100 mix không cần thiết.)
9. **Phụ.** Bật chữ lớn (Dynamic Type accessibility1–2): hai capsule ở bước 3 xếp hai dòng, không bị cắt. Giao diện sáng: chữ "Lưu thành mix mới" đọc rõ. Mix không bắt nguồn từ mix đã lưu (chọn bộ âm hoặc mix trống): không có hàng lưu.

## Chưa chắc / để lead cân nhắc

- Hàng lưu thêm ~44 pt chiều cao ở tab Nghe: máy thấp (SE) rơi xuống bậc `ScrollView` của `ViewThatFits`; máy cao vẫn đủ chỗ. Cần lead xem trên máy ảo SE nếu có.
- "Sửa" nạp rồi **tự phát** (cùng hành vi chạm hàng). Nếu chủ nhân muốn vào chỉnh mà không phát thì đổi thành `applySaved(saved, autoplay: false)` ở `SavedView.edit(_:)` (một dòng).
- Mix đã lưu có lớp thiếu âm: `applySaved` bỏ lớp thiếu và hiện toast; "Lưu thay đổi" sau đó ghi đè bản đã bỏ lớp thiếu. Hành vi cũ của `overwriteSaved`, không đổi.
