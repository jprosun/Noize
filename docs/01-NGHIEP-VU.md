# Noize · Nghiệp vụ

Noize là app iOS phát tiếng ồn trắng, âm thiên nhiên và âm tần số được tạo bằng thuật toán ngay trên máy, cho phép trộn tối đa 8 lớp và chỉnh tần số chi tiết. App dành cho một người dùng duy nhất (chủ nhân), chạy cục bộ trên iPhone iOS 16.2, không mạng, không tài khoản. Bốn mục đích chính: tập trung làm việc, giảm căng thẳng, thiền, ngủ; thêm che ồn và ru bé.

Tài liệu này quy định hành vi. Giao diện chi tiết ở `docs/02-GIAO-DIEN.md`, bộ máy âm thanh ở `docs/03-AM-THANH.md`, dữ liệu ở `docs/05-DU-LIEU.md`.

## Quy ước

- **Toast**: thông báo nổi 3 giây phía trên mini player; toast có nút "Hoàn tác" hiện 5 giây. Mỗi lúc chỉ một toast; toast mới thay toast cũ.
- **Hộp xác nhận**: `confirmationDialog` hoặc `alert` của SwiftUI. Nút hủy luôn là "Hủy".
- **Lời nhắc một lần**: thông báo có nút "Không nhắc lại"; khóa lời nhắc lưu trong `settings.dismissedHints` (AppModel: `shouldShowHint(_:)`, `dismissHint(_:)`, `resetHints()`).
- Chuỗi hiển thị viết trong `ngoặc nghiêng code` là khóa trong bảng "Chuỗi văn bản" cuối file. Agent dùng đúng nội dung tiếng Việt trong bảng.
- Phần trăm hiển thị làm tròn tới số nguyên. Hz dưới 1.000 hiển thị số nguyên ("432 Hz"), từ 1.000 trở lên hiển thị kHz một chữ số thập phân ("1,2 kHz"); tham số có bước nhỏ hơn 1 hiển thị một chữ số thập phân ("136,1 Hz"). Dấu thập phân là dấu phẩy, phân cách nghìn là dấu chấm.
- Thời gian còn lại: dưới 1 giờ hiển thị `mm:ss`, từ 1 giờ hiển thị `h:mm:ss`.

### Thứ tự ưu tiên khi xung đột

1. An toàn: giới hạn âm lượng tối đa luôn áp dụng.
2. Hệ thống: cuộc gọi, rút tai nghe, app khác chiếm âm thanh.
3. Phiên đang chạy (hẹn giờ ngủ, Pomodoro, thiền, thở).
4. Thao tác gần nhất của người dùng.

### Phát hay dừng ảnh hưởng phiên thế nào

| Phiên | Người dùng bấm Dừng | Bấm Phát lại | Khóa màn hình | App vào nền |
|---|---|---|---|---|
| Hẹn giờ ngủ | Đếm ngược tạm dừng theo; hủy nhỏ dần đã hẹn | Đếm ngược chạy tiếp; hẹn lại nhỏ dần theo thời gian còn lại | Chạy bình thường | Chạy bình thường |
| Pomodoro | Đếm ngược vẫn chạy; chuông vẫn kêu | Mix phát lại; đếm ngược không đổi | Chạy bình thường, chuông kêu đúng giờ | Chạy bình thường |
| Thiền | Đếm ngược vẫn chạy; chuông vẫn kêu | Mix phát lại | Chạy bình thường, chuông kêu đúng giờ | Chạy bình thường |
| Bài thở | Bài thở vẫn chạy; chỉ mix dừng | Mix phát lại | Bài thở tự tạm dừng | Bài thở tự tạm dừng |

Lý do: hẹn giờ ngủ đo thời gian nghe; Pomodoro và thiền đo thời gian làm việc, thiền; bài thở cần nhìn màn hình.

---

## F01 · Phát, dừng, âm lượng tổng

**Mục tiêu:** một chạm để phát hoặc dừng mix hiện tại, âm vào và ra êm, không có tiếng bụp.

**Luồng chính**
1. Người dùng chạm nút Phát lớn ở tab Nghe, nút trên mini player, hoặc nút trên màn hình khóa.
2. AppModel gọi `engine.play(fadeInSeconds: settings.fadeInSeconds)`.
3. Âm to dần từ im lặng tới mức đặt trong `fadeInSeconds` giây.
4. Chạm lần nữa: âm nhỏ dần trong 0,6 giây rồi dừng.

**Quy tắc**
- R-F01-1: Thời gian to dần lấy từ `settings.fadeInSeconds`, phạm vi 0–10 giây, bước 0,5, mặc định 3. Giá trị 0 nghĩa là vào ngay, engine vẫn ramp 20 ms để chống tiếng bụp.
- R-F01-2: Dừng luôn nhỏ dần 0,6 giây; người dùng không chỉnh được.
- R-F01-3: Mix không có lớp nào thì không phát; hiện toast `toast.emptyMix`.
- R-F01-4: Bỏ lớp cuối cùng khi đang phát: lớp nhỏ dần 1 giây rồi app tự chuyển sang trạng thái Dừng.
- R-F01-5: Âm lượng tổng (`mix.masterVolume`) hiển thị 0–100%, bước 1%, mặc định 70%. Giá trị engine dùng là tích `masterVolume × settings.maxVolume`; engine đổi tích này ra hệ số khuếch đại theo cảm nhận (docs/03).
- R-F01-6: Đổi âm lượng có hiệu lực ngay, làm mượt khoảng 50 ms, không rè, không bước nhảy nghe thấy.
- R-F01-7: Nút âm lượng cứng của iPhone chỉnh âm lượng hệ thống, độc lập với âm lượng tổng của app.
- R-F01-8: Dừng quá 5 phút và không có phiên Pomodoro hay thiền đang chạy: engine dừng hẳn và nhả phiên âm thanh. Lần phát sau, engine khởi động lại trong dưới 0,5 giây.
- R-F01-9: Mở app không bao giờ tự phát, kể cả khi có mix cuối.
- R-F01-10: Đang phát mà áp bộ âm hay mix khác thì không dừng: lớp cũ nhỏ dần 1 giây, lớp mới to dần 1 giây cùng lúc.
- R-F01-11: Trạng thái `isPlaying` của AppModel chỉ đổi theo lệnh của người dùng hoặc sự kiện engine (`.paused`, `.stopped`, `.interruptionBegan`, `.headphonesUnplugged`, `.fadeOutCompleted`).

**Trạng thái**

| Từ | Sự kiện | Tới | Ghi chú |
|---|---|---|---|
| Dừng | Chạm Phát, mix có lớp | Đang phát | To dần `fadeInSeconds` |
| Dừng | Chạm Phát, mix rỗng | Dừng | Toast `toast.emptyMix` |
| Đang phát | Chạm Dừng | Dừng | Nhỏ dần 0,6 giây |
| Đang phát | Gián đoạn (cuộc gọi) | Bị gián đoạn | Xem F14 |
| Bị gián đoạn | Hết gián đoạn, hệ thống cho phát tiếp | Đang phát | To dần 3 giây |
| Bị gián đoạn | Hết gián đoạn, hệ thống không cho phát tiếp | Dừng | |
| Đang phát | Hẹn giờ ngủ hết giờ | Dừng | Xem F09 |
| Đang phát | Bỏ lớp cuối | Dừng | Sau 1 giây |

**Trường hợp biên và lỗi**

| Tình huống | Hành vi | Thông báo |
|---|---|---|
| `engine.play` ném lỗi (không kích hoạt được phiên âm thanh) | Giữ trạng thái Dừng, thử lại một lần sau 1 giây | `toast.playFailed` nếu lần thử lại vẫn lỗi |
| Chạm Phát liên tục nhiều lần | Lệnh sau ghi đè lệnh trước; trạng thái cuối khớp lần chạm cuối | Không |
| Âm lượng tổng 0% mà vẫn phát | Cho phép; vẫn là trạng thái Đang phát | Không |

**Tiêu chí nghiệm thu**
- AC-F01-1: Cho mix có 2 lớp và đang dừng; khi chạm Phát; thì trong 3 giây âm tăng đều từ im lặng tới mức đặt, bước nhảy giữa hai mẫu liền kề không quá 0,01.
- AC-F01-2: Cho đang phát; khi chạm Dừng; thì sau 0,6 giây (±50 ms) đầu ra im lặng và nút chuyển sang biểu tượng Phát.
- AC-F01-3: Cho mix rỗng; khi chạm Phát; thì không có âm, hiện `toast.emptyMix`.
- AC-F01-4: Cho `maxVolume` 0,85 và âm lượng tổng 100%; khi phát tiếng ồn trắng; thì đỉnh đầu ra không vượt −1 dBFS và mức đầu ra bằng mức khi `maxVolume` 1 và âm lượng tổng 85%.
- AC-F01-5: Cho app vừa mở, có mix cuối; thì app ở trạng thái Dừng, không phát âm.

**Hàm AppModel:** `togglePlay()`, `play()`, `pause()`, `setMasterVolume(_:)`, `isPlaying`, `mix.masterVolume`.

---

## F02 · Thư viện âm

**Mục tiêu:** tìm và thêm nhanh một trong 87 âm (cộng âm đã nhập) vào mix, nghe thử trước khi thêm.

**Luồng chính**
1. Người dùng mở tab Âm thanh, thấy nút lọc nhóm và lưới ô âm.
2. Chạm một ô: âm được thêm vào mix (hoặc bỏ ra nếu đã có).
3. Giữ lâu một ô: mở bảng chi tiết có mô tả, nút "Nghe thử", nút "Thêm vào mix" hoặc "Bỏ khỏi mix".
4. Gõ vào ô tìm kiếm để lọc theo tên.

**Quy tắc**
- R-F02-1: Thứ tự nút lọc: "Tất cả", "Của bạn" (chỉ hiện khi có ít nhất 1 âm nhập), rồi 10 nhóm theo thứ tự trong `catalog.categories`.
- R-F02-2: Trong mỗi nhóm, âm xếp theo thứ tự trong `catalog.sounds`. Ở "Tất cả", âm được chia mục theo nhóm, mỗi mục có tiêu đề nhóm.
- R-F02-3: Tìm kiếm không phân biệt hoa thường và dấu: chuẩn hóa bằng `folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "vi_VN"))`, rồi thay "đ" bằng "d". Ví dụ "mua" khớp "Mưa", "dong ho" khớp "Đồng hồ".
- R-F02-4: Tìm trên tên âm, tên nhóm, mô tả và nhãn tiếng Việt của thẻ (sleep "ngủ", focus "tập trung", relax "thư giãn", meditate "thiền", mask "che ồn", baby "ru bé"). Thứ tự kết quả: tên bắt đầu bằng chuỗi tìm, rồi tên chứa chuỗi tìm, rồi các trường khác; cùng hạng giữ thứ tự catalog.
- R-F02-5: Chuỗi tìm dưới 1 ký tự sau khi cắt khoảng trắng thì hiện toàn bộ. Không có kết quả: hiện `empty.search`.
- R-F02-6: Ô đang có trong mix sáng viền màu nhóm và có thanh âm lượng nhỏ; âm `needsHeadphones` có huy hiệu tai nghe.
- R-F02-7: Nghe thử: phát âm đó 6 giây (to dần 0,5 giây, giữ 5 giây, nhỏ dần 0,5 giây) ở âm lượng `defaultVolume × masterVolume × maxVolume`. Mix đang phát bị hạ xuống 30% (khoảng −10 dB) trong lúc nghe thử rồi trả lại trong 0,5 giây.
- R-F02-8: Mỗi lúc chỉ một âm nghe thử; nghe thử âm khác thì dừng âm trước ngay. Đóng bảng chi tiết hoặc rời tab thì gọi `stopPreview()`.
- R-F02-9: Nghe thử khi mix đang dừng: engine tự chạy cho lần nghe thử rồi tự dừng; trạng thái `isPlaying` không đổi.
- R-F02-10: Âm nhập (nhóm "Của bạn") hiện tên người dùng đặt, biểu tượng `waveform.circle`, màu `#94A3B8`.

**Trường hợp biên và lỗi**

| Tình huống | Hành vi | Thông báo |
|---|---|---|
| Chạm thêm khi mix đã đủ 8 lớp | Không thêm | `toast.maxLayers` |
| Thêm âm binaural lần đầu | Thêm bình thường | Lời nhắc một lần `hint.binauralHeadphones` |
| Thêm âm nhóm Tần số lần đầu | Thêm bình thường | Lời nhắc một lần `hint.frequencyInfo` |
| Catalog không đọc được (lỗi đóng gói) | Thư viện trống | `error.catalog` (chỉ gặp khi build hỏng) |

**Tiêu chí nghiệm thu**
- AC-F02-1: Cho thư viện; khi chọn "Tất cả"; thì thấy đủ 87 âm chia 10 mục theo đúng thứ tự catalog.
- AC-F02-2: Cho ô tìm kiếm; khi gõ "mua"; thì kết quả đầu tiên là các âm có tên bắt đầu bằng "Mưa".
- AC-F02-3: Cho mix đang phát; khi chạm "Nghe thử" ở "Sấm xa"; thì mix giảm khoảng 10 dB, tiếng sấm phát 6 giây, rồi mix trở lại mức cũ trong 0,5 giây.
- AC-F02-4: Cho "Nâu" đã có trong mix; khi chạm ô "Nâu"; thì lớp Nâu nhỏ dần 1 giây và bị bỏ khỏi mix.

**Hàm AppModel:** `toggleLayer(soundID:)`, `isActive(soundID:)`, `preview(soundID:)`, `stopPreview()`, `catalog`, `importedSounds`, `category(for:)`.

---

## F03 · Trộn lớp

**Mục tiêu:** phát cùng lúc tối đa 8 âm, thêm bớt không làm giật âm.

**Luồng chính**
1. Người dùng thêm âm từ thư viện, bộ âm hoặc mix đã lưu.
2. Khay "Đang trộn n/8" ở tab Âm thanh liệt kê các lớp, mỗi lớp có thanh âm lượng và nút bỏ.
3. Chạm tên một lớp để mở bảng chỉnh lớp (F04).

**Quy tắc**
- R-F03-1: Tối đa `MixState.maxLayers` = 8 lớp.
- R-F03-2: Mỗi `soundID` có mặt tối đa một lần trong mix. Chạm lại ô đã có là bỏ lớp đó.
- R-F03-3: Lớp mới thêm vào cuối danh sách, âm lượng bằng `defaultVolume` của âm (âm nhập: 0,5).
- R-F03-4: Thêm lớp khi đang phát: lớp to dần 1 giây. Bỏ lớp: nhỏ dần 1 giây rồi gỡ.
- R-F03-5: Tối đa 4 lớp là âm nhập trong cùng một mix (giới hạn bộ nhớ). Vượt thì không thêm, hiện `toast.maxImportedLayers`.
- R-F03-6: "Bỏ tất cả" luôn hỏi xác nhận `confirm.clearMix`. Sau khi bỏ, hiện toast có "Hoàn tác" 5 giây.
- R-F03-7: Tiêu đề mix (`mix.title`): áp bộ âm thì bằng tên bộ âm; áp mix đã lưu thì bằng tên mix. Thêm hoặc bỏ lớp sau đó thì thêm hậu tố " (đã chỉnh)" một lần. Đổi âm lượng, tham số lớp hay EQ không đổi tiêu đề. Mix tự tạo từ đầu có tiêu đề "Mix của bạn".
- R-F03-8: Thứ tự lớp chỉ để hiển thị; không ảnh hưởng âm thanh.

**Trường hợp biên và lỗi**

| Tình huống | Hành vi | Thông báo |
|---|---|---|
| Thêm lớp thứ 9 | Không thêm | `toast.maxLayers` |
| Thêm âm nhập thứ 5 vào mix | Không thêm | `toast.maxImportedLayers` |
| Engine không tạo được lớp (lỗi bộ nhớ) | Bỏ lớp đó khỏi mix | `toast.layerFailed` |
| Lớp trỏ tới âm không còn (âm nhập đã xóa) | Bỏ lớp khi áp mix | `toast.missingSound` |

**Tiêu chí nghiệm thu**
- AC-F03-1: Cho mix 8 lớp; khi chạm thêm một âm khác; thì mix vẫn 8 lớp và hiện `toast.maxLayers`.
- AC-F03-2: Cho đang phát 3 lớp; khi bỏ lớp giữa; thì hai lớp còn lại không đổi mức và không có tiếng bụp.
- AC-F03-3: Cho vừa áp bộ "Ngủ sâu"; khi thêm "Quạt trần"; thì tiêu đề thành "Ngủ sâu (đã chỉnh)".
- AC-F03-4: Cho mix 5 lớp; khi chạm "Bỏ tất cả" rồi xác nhận, rồi chạm "Hoàn tác" trong 5 giây; thì mix trở lại đủ 5 lớp với thông số cũ.

**Hàm AppModel:** `addLayer(soundID:)`, `removeLayer(id:)`, `toggleLayer(soundID:)`, `setLayerVolume(id:volume:)`, `clearMix()`, `canAddLayer`, `mix`, `displayName(for:)`. Hoàn tác: `undoLabel`, `undo()`.

---

## F04 · Chỉnh riêng từng lớp

**Mục tiêu:** chỉnh từng lớp cho vừa tai: âm lượng, vị trí trái phải, cắt tần, độ "sống" và tham số riêng của âm.

**Luồng chính**
1. Chạm tên lớp ở khay trộn hoặc thẻ lớp ở tab Nghe: mở bảng chỉnh lớp (sheet nửa màn hình, kéo lên được toàn màn hình).
2. Kéo các thanh; thay đổi nghe ngay.
3. "Đặt lại" đưa lớp về mặc định; "Bỏ khỏi mix" gỡ lớp.

**Quy tắc**
- R-F04-1: Âm lượng 0–100%, bước 1%. Nút loa tắt tiếng tạm (`muted`), không đổi giá trị âm lượng.
- R-F04-2: Pan −100 (trái) đến +100 (phải), bước 1; trong khoảng ±5 tự hút về 0; chạm đúp đưa về 0. Âm `needsHeadphones` (binaural) ẩn thanh pan vì pan làm hỏng hiệu ứng.
- R-F04-3: Cắt trầm 20–2.000 Hz, thang log; 20 hiển thị "Tắt". Cắt chói 200–20.000 Hz, thang log; 20.000 hiển thị "Tắt".
- R-F04-4: Luôn giữ `highCutHz ≥ 2 × lowCutHz`. Kéo cắt trầm lên thì đẩy cắt chói lên theo; khi cắt chói chạm 20.000 thì cắt trầm dừng. Kéo cắt chói xuống thì đẩy cắt trầm xuống; khi cắt trầm chạm 20 thì cắt chói dừng.
- R-F04-5: Độ "sống" (`animate`) 0–100%. 0 là tắt. 100% nghĩa là âm lượng lớp dao động ngẫu nhiên mượt trong khoảng ±6 dB quanh mức đặt, chu kỳ 8–30 giây (chi tiết ở docs/03).
- R-F04-6: Tham số riêng: lấy từ `catalog.exposedParams(for:)` theo `exposedOrder`, bỏ các khóa trong `hiddenParams`. Thanh trượt dùng `min`, `max`, `step` của `ParamSpec`. Đơn vị rỗng hiển thị phần trăm của khoảng (0–100%); đơn vị khác hiển thị số kèm đơn vị.
- R-F04-7: Tham số có đơn vị "Hz" có thêm ô nhập số và nút −/+. Nút −/+ đổi theo `step`; giữ nút quá 0,6 giây thì bước tăng ×10, quá 2 giây thì ×100. Giá trị luôn kẹp trong `min…max`.
- R-F04-8: Mọi thay đổi gọi engine ngay, engine làm mượt (không bước nhảy nghe thấy). Mix được tự lưu theo R-DATA-1.
- R-F04-9: "Đặt lại" đưa lớp về: âm lượng `defaultVolume`, pan 0, không tắt tiếng, cắt trầm 20, cắt chói 20.000, độ sống 0, `params` rỗng (dùng giá trị catalog).
- R-F04-10: Lớp âm nhập không có tham số riêng; vẫn có âm lượng, pan, cắt tần, độ sống.

**Trường hợp biên và lỗi**

| Tình huống | Hành vi | Thông báo |
|---|---|---|
| Nhập số Hz ngoài phạm vi | Kẹp về `min` hoặc `max` | `toast.clamped` kèm giá trị đã kẹp |
| Nhập chữ hoặc để trống | Giữ giá trị cũ | Không |
| Lớp bị bỏ khi bảng đang mở (do áp bộ âm khác) | Đóng bảng | Không |

**Tiêu chí nghiệm thu**
- AC-F04-1: Cho lớp "Mưa nhẹ"; khi mở bảng chỉnh; thì thấy đúng hai tham số riêng theo thứ tự "Độ nặng hạt", "Khoảng cách".
- AC-F04-2: Cho lớp "Âm đơn tần"; khi mở bảng chỉnh; thì chỉ thấy "Tần số" (không có "Nhịp" vì nằm trong `hiddenParams`).
- AC-F04-3: Cho cắt trầm 600 Hz và cắt chói 1.500 Hz; khi kéo cắt trầm lên 900 Hz; thì cắt chói thành 1.800 Hz.
- AC-F04-4: Cho đang phát "Âm đơn tần" 432 Hz; khi giữ nút + 2,5 giây; thì tần số tăng nhanh dần, không có tiếng lách cách, giá trị hiển thị khớp giá trị engine.

**Hàm AppModel:** `updateLayer(id:_:)`, `setLayerVolume(id:volume:)`, `setLayerParameter(id:key:value:)`, `removeLayer(id:)`, `sound(for:)`, `catalog.exposedParams(for:)`.

---

## F05 · Tần số tổng (EQ)

**Mục tiêu:** chỉnh màu âm của cả mix: đơn giản bằng hai thanh, hoặc chi tiết bằng 10 dải và hai mức cắt.

**Luồng chính**
1. Tab Tần số có công tắc "Đơn giản" và "Nâng cao".
2. Đơn giản: thanh "Màu âm" (Trầm ↔ Sáng), thanh "Cắt chói", hàng nút mẫu.
3. Nâng cao: đồ thị có 10 điểm kéo, tay nắm cắt trầm và cắt chói ở hai đầu, phổ thật chạy phía sau, hàng nút mẫu.
4. "Đặt lại" đưa EQ về phẳng.

**Quy tắc**
- R-F05-1: Hai chế độ cùng sửa một `mix.eq`; đổi chế độ không đổi giá trị.
- R-F05-2: Màu âm (`tilt`) từ −1 (Trầm) đến +1 (Sáng), bước 0,05; trong khoảng ±0,05 tự hút về 0. Nhãn: "Cân bằng" khi 0, "Trầm n%" khi âm, "Sáng n%" khi dương (n = |tilt| × 100).
- R-F05-3: 10 dải ở 31,5; 63; 125; 250; 500 Hz; 1; 2; 4; 8; 16 kHz. Mỗi dải −18 đến +6 dB, bước 0,5 dB. Chạm đúp một điểm đưa về 0 dB. Chạm một điểm hiện nhãn "250 Hz · −4 dB".
- R-F05-4: Cắt trầm 20–1.000 Hz (20 = "Tắt"); cắt chói 1.000–20.000 Hz (20.000 = "Tắt"); cả hai thang log. Luôn giữ `highCutHz ≥ 2 × lowCutHz` như R-F04-4.
- R-F05-5: Nút mẫu thay toàn bộ `lowCutHz`, `highCutHz`, `tilt`, `bands`; không đụng `notch`. Nút mẫu sáng khi EQ hiện tại khớp đúng giá trị mẫu.

| Mẫu | Cắt trầm | Cắt chói | Màu âm | 10 dải (dB, 31,5 → 16k) | Hiện ở |
|---|---|---|---|---|---|
| Phẳng | 20 | 20.000 | 0 | 0 0 0 0 0 0 0 0 0 0 | Cả hai |
| Ngủ sâu | 20 | 1.200 | −0,3 | 0 0 0 0 0 0 0 0 0 0 | Cả hai |
| Tập trung | 80 | 6.000 | 0 | 0 0 0 0 0 0 0 0 0 0 | Cả hai |
| Che tiếng nói | 20 | 20.000 | 0 | 0 0 0 2 3 3 2 0 0 0 | Cả hai |
| Bớt ù | 120 | 20.000 | 0 | 0 0 0 0 0 0 0 0 0 0 | Cả hai |
| Trầm ấm | 40 | 10.000 | −0,3 | 1 3 4 2 0 −2 −4 −6 −8 −10 | Nâng cao |
| Sáng | 60 | 20.000 | 0,5 | 0 0 0 0 0 0 0 0 0 0 | Nâng cao |

- R-F05-6: "Đặt lại" đưa về mẫu Phẳng (giữ `notch`), hiện toast `toast.eqReset` có "Hoàn tác" 5 giây.
- R-F05-7: Ở chế độ Đơn giản, nếu có dải khác 0 thì hiện dòng `hint.eqAdvancedActive` dưới các thanh.
- R-F05-8: Phổ chỉ được tính khi tab Tần số hoặc tab Nghe đang hiện (`setSpectrumVisible`). Tắt màn hình hoặc rời tab thì tắt phổ để tiết kiệm pin.
- R-F05-9: Tổng tăng tối đa của EQ là +6 dB nên app không tự hạ âm lượng; bộ chặn đỉnh của engine giữ đầu ra không vượt −1 dBFS.
- R-F05-10: Áp bộ âm có `eq` thì EQ của mix lấy theo bộ âm; bộ âm không có `eq` thì EQ về Phẳng.

**Trường hợp biên và lỗi**

| Tình huống | Hành vi | Thông báo |
|---|---|---|
| Kéo cắt chói xuống sát cắt trầm | Đẩy cắt trầm theo R-F05-4 | Không |
| Kéo điểm ra ngoài −18…+6 dB | Kẹp tại biên | Không |
| Phổ không có dữ liệu (mix dừng) | Vẽ đường phổ phẳng ở −90 dB, không lỗi | Không |

**Tiêu chí nghiệm thu**
- AC-F05-1: Cho mẫu Tập trung; khi mở chế độ Nâng cao; thì tay nắm cắt trầm ở 80 Hz, cắt chói ở 6 kHz, nút "Tập trung" sáng.
- AC-F05-2: Cho tiếng ồn hồng đang phát; khi đặt cắt chói 1.200 Hz; thì phổ đo được trên 2,4 kHz thấp hơn ít nhất 20 dB so với lúc phẳng.
- AC-F05-3: Cho EQ "Trầm ấm"; khi chạm "Đặt lại" rồi "Hoàn tác" trong 5 giây; thì EQ trở lại "Trầm ấm" đúng từng giá trị.
- AC-F05-4: Cho mọi dải +6 dB và 8 lớp ở 100%; khi phát; thì đỉnh đầu ra không vượt −1 dBFS.

**Hàm AppModel:** `updateEQ(_:)`, `resetEQ()`, `setSpectrumVisible(_:)`, `spectrum`, `mix.eq`. Hoàn tác: `undoLabel`, `undo()`.

---

## F06 · Âm tần số

**Mục tiêu:** tạo âm đơn tần chính xác từng Hz, nhịp binaural, nhịp isochronic và các tần số Solfeggio để thiền, thư giãn, tập trung.

**Luồng chính**
1. Tab Tần số có mục "Âm tần số": thẻ "Âm đơn tần", thẻ "Binaural" (5 mẫu Delta, Theta, Alpha, Beta, Gamma), thẻ "Isochronic", danh sách "Solfeggio" (9 tần số).
2. Chạm một mục: thêm âm đó vào mix như một lớp (theo F03).
3. Lớp tần số trong mix hiện ngay trong mục này với số Hz lớn, nút −/+ và thanh âm lượng.

**Quy tắc**
- R-F06-1: Âm tần số là các âm nhóm `frequency` trong catalog (16 âm, engine `tone`). Chúng tuân theo mọi quy tắc lớp của F03, F04.
- R-F06-2: Âm lượng lớp tần số kẹp tối đa 60%; thanh trượt chỉ đi tới 60%.
- R-F06-3: Âm đơn tần và Solfeggio: chỉnh `carrierHz` 20–20.000 Hz, bước 0,1 Hz qua ô nhập, bước 1 Hz qua nút −/+ (R-F04-7).
- R-F06-4: Binaural: hai tai nghe `carrierHz` và `carrierHz + beatHz`; `beatHz` 0,5–40 Hz. Nếu `carrierHz` lớn hơn 1.500 Hz thì hiện dòng `hint.binauralCarrier`.
- R-F06-5: Isochronic: âm bật tắt `beatHz` lần mỗi giây; nghe được qua loa.
- R-F06-6: Lần đầu đặt `carrierHz` trên 8.000 Hz (bất kỳ lớp tần số nào): hiện lời nhắc một lần `hint.highFrequency`.
- R-F06-7: Lần đầu thêm âm nhóm Tần số: hiện lời nhắc một lần `hint.frequencyInfo` (nói rõ chưa có bằng chứng khoa học vững chắc).
- R-F06-8: Lần đầu thêm âm binaural: hiện lời nhắc một lần `hint.binauralHeadphones`. Nếu đang ra loa ngoài (`model.isHeadphoneRoute == false`, cập nhật theo sự kiện `routeChanged(headphones:)`) thì nhắc lại mỗi lần thêm binaural khi ra loa, trừ khi đã chọn "Không nhắc lại".

**Trường hợp biên và lỗi**

| Tình huống | Hành vi | Thông báo |
|---|---|---|
| Hai lớp binaural cùng lúc | Cho phép (mỗi âm một lần theo R-F03-2) | Không |
| `beatHz` lớn hơn nửa `carrierHz` | Kẹp `beatHz` xuống `carrierHz / 2` | `toast.clamped` |

**Tiêu chí nghiệm thu**
- AC-F06-1: Cho lớp "Âm đơn tần"; khi đặt 528 Hz; thì phổ đầu ra có đỉnh duy nhất ở 528 Hz ±0,5 Hz.
- AC-F06-2: Cho "Binaural Alpha 10 Hz"; khi phát; thì kênh trái 200 Hz, kênh phải 210 Hz (±0,1 Hz).
- AC-F06-3: Cho "Isochronic Alpha 10 Hz"; khi phát; thì đường bao biên độ có chu kỳ 100 ms ±1 ms.
- AC-F06-4: Cho lớp tần số; khi kéo âm lượng; thì không vượt quá 60%.

**Hàm AppModel:** `addLayer(soundID:)`, `setLayerParameter(id:key:value:)`, `setLayerVolume(id:volume:)`.

---

## F07 · Bộ âm có sẵn

**Mục tiêu:** một chạm có ngay một mix hợp mục đích (37 bộ trong 7 mục đích).

**Luồng chính**
1. Tab Nghe có hàng "Bộ nhanh" cuộn ngang; tab Đã lưu có mục "Gợi ý theo mục đích".
2. Chạm một bộ: mix được thay bằng bộ đó và bắt đầu phát.
3. Nếu bộ có gợi ý hẹn giờ, thẻ đang phát hiện nút gợi ý (ví dụ "Hẹn giờ 60 phút").

**Quy tắc**
- R-F07-1: Tên mục đích: sleep "Ngủ", focus "Tập trung", relax "Thư giãn", meditate "Thiền", mask "Che ồn", baby "Ru bé", frequency "Tần số".
- R-F07-2: Thứ tự mục đích: các mục chủ nhân chọn ở lần đầu (`settings.purposes`, theo thứ tự đã chọn) lên trước; các mục còn lại theo thứ tự mặc định ở R-F07-1. Trong mục, bộ âm theo thứ tự trong `scenes.json`.
- R-F07-3: Hàng "Bộ nhanh" ở tab Nghe hiện tối đa 8 bộ: 2 bộ đầu của mỗi mục đích theo thứ tự R-F07-2.
- R-F07-4: Áp bộ âm: thay lớp, EQ, tiêu đề; giữ âm lượng tổng; lớp mang `params`, `pan`, `lowCutHz`, `highCutHz`, `animate` của bộ nếu có. Lưu `settings.lastSceneID`.
- R-F07-5: Áp bộ âm khi đang phát: chuyển chéo theo R-F01-10. Khi đang dừng: bắt đầu phát (`autoplay` mặc định true).
- R-F07-6: Áp bộ âm không bao giờ tự bắt đầu phiên. Gợi ý hẹn giờ của bộ (`timer`) hiện thành nút; chạm thì bắt đầu phiên tương ứng (F09, F10, F11) theo R-SES-1.
- R-F07-7: Sau khi áp, hiện toast `toast.sceneApplied` có "Hoàn tác" 5 giây để trở lại mix trước.
- R-F07-8: `note` của bộ (ví dụ "Binaural cần tai nghe.") hiện dưới tên bộ trong thẻ chi tiết.
- R-F07-9: Áp bộ âm có lớp mà âm không còn trong catalog: bỏ lớp đó, áp phần còn lại, hiện `toast.missingSound`.

**Tiêu chí nghiệm thu**
- AC-F07-1: Cho `settings.purposes` = [meditate, focus]; khi mở tab Đã lưu; thì mục "Thiền" đứng đầu, "Tập trung" thứ hai, rồi Ngủ, Thư giãn, Che ồn, Ru bé, Tần số.
- AC-F07-2: Cho đang dừng; khi chạm "Mưa mái tôn"; thì mix có 3 lớp đúng âm lượng trong scenes.json, EQ cắt chói 6.000 Hz, và bắt đầu phát.
- AC-F07-3: Cho vừa áp "Thác nước" thay cho mix cũ 4 lớp; khi chạm "Hoàn tác"; thì mix cũ trở lại đủ 4 lớp, EQ và tiêu đề cũ.

**Hàm AppModel:** `scenes`, `applyScene(_:autoplay:)`, `settings.purposes`, các hàm bắt đầu phiên ở F09–F11.

---

## F08 · Mix đã lưu và mix cuối

**Mục tiêu:** giữ lại mix mình thích để mở lại bằng một chạm; app luôn nhớ mix đang dùng.

**Luồng chính**
1. Ở khay trộn hoặc tab Đã lưu, chạm "Lưu mix hiện tại".
2. Nhập tên, chọn biểu tượng và màu, chạm "Lưu".
3. Tab Đã lưu hiện danh sách; chạm một mix để phát; vuốt phải để "Sửa" (nạp mix vào tab Nghe, chỉnh mọi lớp như mix thường) hoặc "Đổi tên"; vuốt trái để xóa; "Sắp xếp" để kéo đổi thứ tự.

**Quy tắc**
- R-F08-1: Tên 1–40 ký tự sau khi cắt khoảng trắng hai đầu; gợi ý sẵn bằng `mix.title` (bỏ hậu tố " (đã chỉnh)"). Cho phép trùng tên.
- R-F08-2: Biểu tượng chọn từ 24 SF Symbols: `moon.zzz`, `moon.stars`, `bed.double`, `cloud.rain`, `drop`, `flame`, `leaf`, `wind`, `sun.max`, `sparkles`, `heart`, `brain.head.profile`, `book`, `cup.and.saucer`, `music.note`, `headphones`, `waveform`, `bell`, `figure.mind.and.body`, `house`, `car`, `airplane`, `tram`, `star`. Biểu tượng nào không có trên máy thì dùng `waveform`.
- R-F08-3: Màu chọn từ 8 mã: `#8C9BFF`, `#6EE7D8`, `#A78BFA`, `#60A5FA`, `#4ADE80`, `#FACC15`, `#FB923C`, `#F472B6`. Mặc định `#8C9BFF`.
- R-F08-4: Tối đa 100 mix đã lưu. Đủ 100 thì nút Lưu mờ và hiện `toast.maxSaved`.
- R-F08-5: Mix đã lưu chứa toàn bộ `MixState`: lớp, âm lượng tổng, EQ, tiêu đề.
- R-F08-6: Áp mix đã lưu giống áp bộ âm (R-F07-4, R-F07-5, R-F07-7), tiêu đề bằng tên mix.
- R-F08-7: Nếu mix hiện tại bắt nguồn từ một mix đã lưu và đã bị sửa, tab Nghe có nút "Lưu thay đổi" ghi đè mix đó (`mix.sourceID`, `mix.isEdited`, `overwriteSaved(id:)`), kèm "Lưu mới" (lưu thành mix mới) cùng hàng nhãn "ĐANG PHÁT" (đợt 6).
- R-F08-8: Xóa: không hỏi; hiện toast `toast.savedDeleted` có "Hoàn tác" 5 giây.
- R-F08-9: Đổi thứ tự bằng kéo thả; `sortIndex` đánh lại 0…n−1 theo thứ tự mới; danh sách luôn hiện theo `sortIndex`.
- R-F08-10: Mix đã lưu có lớp trỏ tới âm nhập đã xóa vẫn được giữ; thẻ ghi "Thiếu n âm"; khi áp thì bỏ các lớp thiếu và hiện `toast.missingSound`.
- R-F08-11: Mix cuối (`last-mix.json`) tự lưu theo R-DATA-1 và nạp lại khi mở app (không tự phát).

**Trường hợp biên và lỗi**

| Tình huống | Hành vi | Thông báo |
|---|---|---|
| Lưu khi mix rỗng | Nút Lưu mờ | `toast.emptyMixSave` khi chạm |
| Tên toàn khoảng trắng | Nút Lưu mờ | Không |
| Ghi file lỗi (hết dung lượng) | Giữ trong bộ nhớ, thử ghi lại ở lần thay đổi sau | `toast.saveFailed` |

**Tiêu chí nghiệm thu**
- AC-F08-1: Cho mix 3 lớp có EQ "Ngủ sâu"; khi lưu tên "Đêm mưa", đóng hẳn app rồi mở lại và chạm "Đêm mưa"; thì mix phát lại đúng 3 lớp, đúng âm lượng, đúng EQ.
- AC-F08-2: Cho xóa một mix; khi chạm "Hoàn tác" trong 5 giây; thì mix trở lại đúng vị trí cũ.
- AC-F08-3: Cho đang phát mix bất kỳ; khi buộc tắt app (vuốt khỏi đa nhiệm) rồi mở lại; thì tab Nghe hiện đúng mix đó ở trạng thái Dừng.

**Hàm AppModel:** `saveCurrentMix(name:symbol:colorHex:)`, `renameSaved(id:name:symbol:colorHex:)`, `deleteSaved(id:)`, `moveSaved(from:to:)`, `applySaved(_:autoplay:)`, `savedMixes`.

---

## Phiên: quy tắc chung (F09–F12)

- R-SES-1: Mỗi lúc chỉ một phiên. Bắt đầu phiên mới khi đang có phiên thì hỏi `confirm.replaceSession`. Đồng ý: hủy phiên cũ (`cancelSession()`) rồi bắt đầu phiên mới. Hủy: giữ phiên cũ.
- R-SES-2: Phiên không được khôi phục sau khi app bị đóng hẳn hoặc bị hệ thống tắt. Mở lại app thì không có phiên.
- R-SES-3: AppModel gọi `tick(now:)` của phiên 4 lần mỗi giây khi có phiên. Khi app ở nền mà engine vẫn chạy, nhịp `tick` có thể thưa hơn; mọi việc cần đúng giờ (nhỏ dần, chuông) phải được lên lịch trước trên engine qua `SessionEvent.scheduleFadeOut` và `.scheduleBell`.
- R-SES-4: Chuyển đổi `SessionEvent` thành hành động:

| Sự kiện | AppModel làm |
|---|---|
| `scheduleFadeOut(after, duration)` | `engine.scheduleFadeOut(afterSeconds:durationSeconds:)` |
| `cancelFadeOut` | `engine.cancelScheduledFadeOut()` |
| `scheduleBell(kind, strikes, after)` | `engine.scheduleBell(_:strikes:afterSeconds:)` |
| `cancelBells` | `engine.cancelScheduledBells()` |
| `switchToScene(id)` | Nhớ mix hiện tại vào `previousMix`; áp bộ âm `id` không đổi tiêu đề thành "(đã chỉnh)" và không hiện toast hoàn tác |
| `restorePreviousMix` | Áp lại `previousMix` (chuyển chéo 1 giây) |
| `phaseChanged(label)` | Cập nhật `session`; rung nhẹ nếu `settings.haptics` |
| `breathCue(phase)` | `engine.playCue(...)` nếu bật âm báo; rung nếu bật rung |
| `finished` | `session = nil`; hiện toast kết thúc của loại phiên |

- R-SES-5: Trong phiên Pomodoro và thiền, engine không được dừng hẳn kể cả khi mix dừng: engine phát im lặng để chuông vẫn kêu đúng giờ khi khóa máy (R-F01-8 không áp dụng).
- R-SES-6: "Kết thúc phiên" (hủy) luôn hỏi `confirm.endSession`, trừ bài thở (hủy ngay).

---

## F09 · Hẹn giờ ngủ

**Mục tiêu:** âm tự nhỏ dần và tắt sau một khoảng thời gian, kể cả khi đã khóa máy.

**Luồng chính**
1. Ở tab Phiên chạm "Ngủ", hoặc chạm nút đồng hồ ở tab Nghe: mở bảng hẹn giờ.
2. Chọn thời lượng (15, 30, 45, 60, 90, 120 phút, 8 giờ, hoặc "Tùy chọn") và thời gian nhỏ dần.
3. Chạm "Bắt đầu": nếu đang dừng thì bắt đầu phát; màn hình ngủ (F13) mở ra.
4. Vòng quanh nút Phát và màn hình ngủ cho thấy thời gian còn lại.
5. Hết giờ: âm nhỏ dần rồi dừng; phiên kết thúc.

**Quy tắc**
- R-F09-1: Thời lượng 5–720 phút. "Tùy chọn" là bánh xe giờ (0–12) và phút (0–55, bước 5). Mặc định 60 phút.
- R-F09-2: Thời gian nhỏ dần chọn trong: 10 giây, 30 giây, 1, 2, 3, 5, 10 phút. Mặc định `settings.defaultFadeOutSeconds` (60 giây). Gợi ý của bộ âm có thể dùng giá trị khác trong khoảng 10–600 giây (ví dụ 90 giây); bảng hẹn giờ hiện thêm giá trị đó thành một lựa chọn. Nếu thời gian nhỏ dần lớn hơn thời lượng thì nhỏ dần bắt đầu ngay và kéo dài bằng thời lượng.
- R-F09-3: Đếm ngược chỉ chạy khi mix đang phát. Bấm Dừng: phiên tạm dừng (`pause`), hủy nhỏ dần đã hẹn. Bấm Phát lại: phiên tiếp tục (`resume`), hẹn lại nhỏ dần theo thời gian còn lại.
- R-F09-4: Nhỏ dần do engine chạy theo đồng hồ mẫu, đúng giờ kể cả khi khóa máy (sai số dưới 2 giây sau 8 giờ).
- R-F09-5: Kết thúc bình thường: engine gửi `.fadeOutCompleted`; AppModel đặt `isPlaying = false`, `session = nil`, cho phép máy tự khóa lại (tắt giữ màn hình sáng), không hiện toast.
- R-F09-6: Dự phòng: nếu đã quá giờ kết thúc 3 giây mà chưa có `.fadeOutCompleted` (ví dụ engine vừa khởi động lại), AppModel gọi `engine.pause(fadeOutSeconds: 2)` và kết thúc phiên.
- R-F09-7: Đổi mix, áp bộ âm, chỉnh EQ trong lúc hẹn giờ không ảnh hưởng hẹn giờ.
- R-F09-8: Màn hình ngủ có nút "+15 phút" cộng thêm vào thời gian còn lại (tối đa 720 phút tổng), hẹn lại nhỏ dần (`extendSession(byMinutes:)`).
- R-F09-9: Áp bộ âm có `timer.kind == sleep` không tự hẹn giờ; chỉ hiện nút gợi ý (R-F07-6).
- R-F09-10: Phiên đang ở pha nhỏ dần mà người dùng chạm Phát (vì âm đang nhỏ): hủy nhỏ dần, âm trở lại mức đầy trong 1 giây, đếm ngược tiếp tục với thời gian còn lại; nếu thời gian còn lại nhỏ hơn thời gian nhỏ dần thì nhỏ dần bắt đầu lại ngay với thời gian còn lại.

**Trạng thái**

| Từ | Sự kiện | Tới |
|---|---|---|
| Không có | Bắt đầu | Đang đếm |
| Đang đếm | Người dùng bấm Dừng | Tạm dừng |
| Tạm dừng | Người dùng bấm Phát | Đang đếm |
| Đang đếm | Tới mốc nhỏ dần | Đang nhỏ dần |
| Đang nhỏ dần | `.fadeOutCompleted` | Không có (kết thúc) |
| Bất kỳ | Kết thúc phiên (hủy) | Không có; âm giữ nguyên mức hiện tại |
| Đang đếm | Gián đoạn hệ thống (cuộc gọi) | Tạm dừng |

**Trường hợp biên và lỗi**

| Tình huống | Hành vi | Thông báo |
|---|---|---|
| Bắt đầu khi mix rỗng | Không bắt đầu | `toast.emptyMix` |
| Hủy phiên khi đang nhỏ dần | Hủy nhỏ dần, âm trở lại mức đầy trong 1 giây | Không |
| Rút tai nghe khi đang đếm | Engine dừng (F14), phiên tạm dừng | `toast.headphonesUnplugged` |

**Tiêu chí nghiệm thu**
- AC-F09-1: Cho hẹn 15 phút, nhỏ dần 1 phút, khóa máy ngay; thì phút thứ 14 âm bắt đầu nhỏ dần, phút 15 im lặng hoàn toàn, màn hình khóa không còn hiện đang phát (thử trên iPhone thật).
- AC-F09-2: Cho hẹn 30 phút, bấm Dừng ở phút 10 trong 5 phút, rồi Phát lại; thì thời gian còn lại hiển thị 20:00 và âm tắt vào phút 35 tính từ lúc bắt đầu.
- AC-F09-3: Cho hẹn 5 phút với nhỏ dần 10 phút; khi bắt đầu; thì âm nhỏ dần ngay từ đầu và tắt sau 5 phút.
- AC-F09-4: Cho đang hẹn giờ; khi bắt đầu Pomodoro; thì hiện `confirm.replaceSession`.

**Hàm AppModel:** `startSleepTimer(minutes:fadeOutSeconds:)`, `pauseSession()`, `resumeSession()`, `cancelSession()`, `session`. Máy trạng thái: `SleepSession` (noize-core).

---

## F10 · Pomodoro

**Mục tiêu:** chia thời gian làm việc thành các chu kỳ tập trung và nghỉ, có chuông báo và tự đổi âm khi nghỉ.

**Luồng chính**
1. Tab Phiên chạm "Tập trung": mở bảng cấu hình Pomodoro (giá trị lần trước, lần đầu là mặc định).
2. Chạm "Bắt đầu": chuông 1 tiếng; pha "Tập trung" bắt đầu; mix phát nếu có lớp.
3. Hết pha tập trung: chuông 2 tiếng; chuyển sang "Nghỉ ngắn" hoặc "Nghỉ dài"; nếu có bộ âm nghỉ thì chuyển sang bộ đó.
4. Hết pha nghỉ: chuông 1 tiếng; trả lại mix lúc tập trung; pha tập trung kế tiếp.
5. Hết pha tập trung cuối cùng: chuông 3 tiếng; phiên kết thúc; mix giữ nguyên.

**Quy tắc**
- R-F10-1: Phạm vi (phút, bước 1): tập trung 1–90 (nút nhanh 15, 25, 45, 50, 60, 90), nghỉ ngắn 1–30, nghỉ dài 1–60; số chu kỳ trước nghỉ dài 2–8; tổng chu kỳ 1–12. Mặc định 25, 5, 15, 4, 4.
- R-F10-2: Trình tự với tổng N chu kỳ và K chu kỳ trước nghỉ dài: T1, N1, T2, N2, … TN. Sau chu kỳ tập trung thứ i (i < N): nghỉ dài nếu i chia hết cho K, ngược lại nghỉ ngắn. Không có nghỉ sau chu kỳ cuối.
- R-F10-3: Chuông dùng `config.chime` (mặc định `chime`): bắt đầu pha tập trung 1 tiếng, bắt đầu pha nghỉ 2 tiếng, kết thúc phiên 3 tiếng. Chuông của mốc kế tiếp luôn được lên lịch trước trên engine ngay khi pha hiện tại bắt đầu.
- R-F10-4: Bộ âm nghỉ: `breakSceneID` (mặc định `relax_waterfall`; chọn được mọi bộ âm hoặc "Giữ nguyên mix"). Đầu pha nghỉ: `switchToScene`; cuối pha nghỉ: `restorePreviousMix`. Sửa mix trong lúc nghỉ không được giữ lại; mix tập trung được trả về đúng như lúc bắt đầu nghỉ.
- R-F10-5: `autoStartNext` = false: hết pha thì phiên tạm dừng với nhãn "Sẵn sàng: {pha kế}" và nút "Bắt đầu"; chuông của pha kế chỉ kêu khi chạm "Bắt đầu". Mix vẫn phát như cũ trong lúc chờ.
- R-F10-6: Pomodoro không phụ thuộc phát/dừng: bấm Dừng chỉ dừng mix, đếm ngược và chuông vẫn chạy (R-SES-5).
- R-F10-7: Tạm dừng phiên: đóng băng đếm ngược, hủy chuông đã hẹn; tiếp tục: hẹn lại chuông theo thời gian còn lại.
- R-F10-8: Nút "Bỏ qua" chuyển ngay sang pha kế, chuông của pha kế kêu ngay (`skipSessionPhase()`, `SessionMachine.skipPhase(at:)`).
- R-F10-9: Hiển thị: nhãn pha, thời gian còn lại, "Chu kỳ i/N", vòng tiến độ của pha hiện tại.
- R-F10-10: Cấu hình lần cuối được nhớ (`settings.lastPomodoro`); lần đầu dùng giá trị mặc định.

**Trường hợp biên và lỗi**

| Tình huống | Hành vi | Thông báo |
|---|---|---|
| Bộ âm nghỉ không còn | Giữ nguyên mix khi nghỉ | Không |
| Mix rỗng khi bắt đầu | Vẫn chạy, chỉ có chuông | Không |
| Cuộc gọi lúc chuyển pha | Chuông bị hệ thống chặn; phiên vẫn chuyển pha đúng giờ | Không |

**Tiêu chí nghiệm thu**
- AC-F10-1: Cho cấu hình 1 phút tập trung, 1 phút nghỉ ngắn, 2 chu kỳ, nghỉ dài sau 4; khi chạy hết; thì trình tự là T1 (1 phút), nghỉ ngắn (1 phút), T2 (1 phút), kết thúc; chuông lần lượt 1, 2, 1, 3 tiếng.
- AC-F10-2: Cho đang tập trung với mix "Thư viện"; khi sang pha nghỉ; thì mix chuyển chéo sang "Thác nước"; hết nghỉ thì về đúng "Thư viện" với âm lượng từng lớp như cũ.
- AC-F10-3: Cho Pomodoro đang chạy, khóa máy; thì chuông vẫn kêu đúng mốc (sai số dưới 1 giây), kể cả khi mix đã bị dừng trước đó.

**Hàm AppModel:** `startPomodoro(_:)`, `pauseSession()`, `resumeSession()`, `cancelSession()`, `session` (`cycle`, `totalCycles`, `phaseLabel`). Máy trạng thái: `PomodoroSession`.

---

## F11 · Thiền

**Mục tiêu:** đếm giờ thiền với chuông bắt đầu, chuông giữa và chuông kết thúc, có hoặc không có âm nền.

**Luồng chính**
1. Tab Phiên chạm "Thiền": chọn thời lượng, thời gian chuẩn bị, chuông giữa, loại chuông, giữ âm nền.
2. Chạm "Bắt đầu": đếm ngược chuẩn bị (màn hình hiện "Chuẩn bị" và số giây).
3. Hết chuẩn bị: chuông bắt đầu; đếm ngược thời gian thiền.
4. Mỗi mốc chuông giữa: chuông 1 tiếng.
5. Hết giờ: chuông kết thúc; hiện "Đã xong {n} phút".

**Quy tắc**
- R-F11-1: Thời lượng 1–120 phút; nút nhanh 5, 10, 15, 20, 30, 45, 60. Chuẩn bị: 0, 5, 10, 15, 30, 60 giây. Chuông giữa: Tắt hoặc mỗi 1, 2, 3, 5, 10, 15, 20, 30 phút, phải nhỏ hơn thời lượng. Chuông: Chuông xoay, Chuông chùa, Cồng, Chime. Số tiếng bắt đầu 1–3 (mặc định 1), kết thúc 1–5 (mặc định 3).
- R-F11-2: Mốc thời gian tính từ lúc bấm Bắt đầu (t = 0): chuông bắt đầu ở t = chuẩn bị; chuông giữa ở t = chuẩn bị + k × khoảng (k ≥ 1) và nhỏ hơn mốc kết thúc; chuông kết thúc ở t = chuẩn bị + thời lượng.
- R-F11-3: Khi bắt đầu, mọi chuông được lên lịch trước trên engine (`scheduleBell`). Các tiếng trong một lần gõ cách nhau 5 giây (engine lo).
- R-F11-4: `keepMixPlaying` = true và mix có lớp: bắt đầu phát mix (nếu đang dừng) ngay khi bấm Bắt đầu. = false: dừng mix; engine vẫn chạy im lặng để chuông kêu (R-SES-5).
- R-F11-5: Kết thúc: mix giữ nguyên trạng thái (không tự dừng). Hiện toast `toast.meditationDone`.
- R-F11-6: Thiền không phụ thuộc phát/dừng (R-F10-6). Tạm dừng phiên: đóng băng đếm ngược, hủy chuông đã hẹn; tiếp tục: hẹn lại chuông còn lại theo thời gian còn lại.
- R-F11-7: Khóa máy trong lúc thiền: chuông vẫn kêu đúng giờ. Máy được tự khóa bình thường (không giữ màn hình sáng).
- R-F11-8: Cấu hình lần cuối được nhớ (`settings.lastMeditation`).

**Tiêu chí nghiệm thu**
- AC-F11-1: Cho 15 phút, chuẩn bị 10 giây, chuông giữa 5 phút; thì chuông kêu ở 0:10, 5:10, 10:10 (1 tiếng) và 15:10 (3 tiếng cách nhau 5 giây).
- AC-F11-2: Cho `keepMixPlaying` = false và khóa máy; thì chuông kết thúc vẫn kêu đúng giờ (sai số dưới 1 giây).
- AC-F11-3: Cho đang thiền; khi tạm dừng 2 phút rồi tiếp tục; thì chuông kết thúc lùi đúng 2 phút.

**Hàm AppModel:** `startMeditation(_:)`, `pauseSession()`, `resumeSession()`, `cancelSession()`, `session`. Máy trạng thái: `MeditationSession`.

---

## F12 · Bài thở

**Mục tiêu:** hướng dẫn nhịp thở bằng hình tròn co giãn, âm báo nhẹ và rung, để giảm căng thẳng nhanh.

**Luồng chính**
1. Tab Phiên chạm "Thở": chọn mẫu, thời lượng, bật tắt âm báo và rung.
2. Chạm "Bắt đầu": màn hình bài thở toàn màn hình; hình tròn to ra khi hít, đứng yên khi giữ, nhỏ lại khi thở ra.
3. Đầu mỗi pha: chữ "Hít vào", "Giữ", "Thở ra", "Giữ" cùng số giây đếm ngược trong pha; âm báo và rung nếu bật.
4. Hết thời lượng: hoàn thành nốt chu kỳ đang dở rồi kết thúc.

**Quy tắc**
- R-F12-1: Mẫu có sẵn trong `BreathingPattern.presets`: Thở hộp 4-4-4-4, Thư giãn 4-7-8, Cân bằng 5,5-5,5, Dịu nhẹ 4-6. Thêm mẫu "Tùy chỉnh" (id `custom`): hít 2–10 giây, giữ 0–10, thở ra 2–12, giữ 0–10, bước 0,5.
- R-F12-2: Pha có thời gian 0 thì bỏ qua (không hiện, không báo).
- R-F12-3: Thời lượng 1–30 phút; nút nhanh 1, 3, 5, 10, 15. Mặc định 5.
- R-F12-4: Kết thúc khi đã đủ thời lượng và vừa hết một chu kỳ (không cắt giữa nhịp thở).
- R-F12-5: Âm báo (`toneCues`): hít vào `breatheIn`, thở ra `breatheOut`, giữ `hold`; âm báo đi qua BellNode, không qua EQ, không phụ thuộc mix đang phát hay dừng.
- R-F12-6: Rung (`haptics` của cấu hình và `settings.haptics` cùng bật): hít vào `UIImpactFeedbackGenerator(style: .soft)`, thở ra `.light`, giữ `.rigid` cường độ 0,5.
- R-F12-7: Hình tròn: đường kính từ 55% tới 100% kích thước tối đa; hít vào ease-in-out đúng thời gian pha; thở ra ngược lại. Bật "Giảm chuyển động" thì không co giãn, chỉ đổi độ sáng và chữ.
- R-F12-8: Trong bài thở giữ màn hình sáng (`isIdleTimerDisabled = true`), trả lại khi kết thúc hoặc thoát.
- R-F12-9: App vào nền hoặc khóa máy: bài thở tự tạm dừng; quay lại app thấy nút "Tiếp tục" (`handleScenePhase(_:)`). Mix vẫn phát bình thường ở nền.
- R-F12-10: Bài thở không phụ thuộc phát/dừng mix. Hủy bài thở không hỏi xác nhận.

**Tiêu chí nghiệm thu**
- AC-F12-1: Cho mẫu 4-7-8 trong 1 phút; thì có 4 chu kỳ (mỗi chu kỳ 19 giây; chu kỳ thứ 4 kết thúc ở giây 76) và phiên kết thúc ở giây 76.
- AC-F12-2: Cho đang thở, bấm nút nguồn khóa máy; khi mở lại app; thì bài thở đang tạm dừng ở đúng pha, có nút "Tiếp tục".
- AC-F12-3: Cho tắt âm báo; thì suốt bài thở không có âm báo, mix vẫn phát nếu đang phát.

**Hàm AppModel:** `startBreathing(_:)`, `pauseSession()`, `resumeSession()`, `cancelSession()`, `session` (`breathPhase`, `breathPhaseProgress`). Máy trạng thái: `BreathingSession`.

---

## F13 · Màn hình ngủ

**Mục tiêu:** màn hình đen, chữ đỏ cam mờ, không chói mắt khi nằm ngủ.

**Luồng chính**
1. Chạm nút trăng ở tab Nghe, hoặc tự mở sau khi bắt đầu hẹn giờ ngủ.
2. Màn hình đen, giữa là đồng hồ; dưới là "Còn {thời gian}" nếu có hẹn giờ.
3. Chạm bất kỳ: hiện nút Phát/Dừng, "+15 phút" (nếu có hẹn giờ), "Thoát"; tự ẩn sau 10 giây.
4. Vuốt xuống hoặc chạm "Thoát" để quay lại.

**Quy tắc**
- R-F13-1: Nền `#000000`; chữ `#FF6B4A` độ mờ 55% (đồng hồ), 40% (dòng phụ). Đồng hồ 24 giờ `HH:mm`, cập nhật mỗi phút.
- R-F13-2: Ẩn thanh trạng thái và thanh vuốt home (`persistentSystemOverlays(.hidden)` có từ iOS 16).
- R-F13-3: Giữ màn hình sáng nếu `settings.keepScreenOnInSleepScreen`; nếu tắt thì máy tự khóa theo cài đặt hệ thống.
- R-F13-4: Khi mở, giảm độ sáng màn hình xuống `min(độ sáng hiện tại, 0,2)`; khi thoát hoặc app vào nền, trả lại độ sáng cũ.
- R-F13-5: Chống lưu ảnh trên màn OLED: mỗi 60 giây dời đồng hồ ngẫu nhiên tối đa 8 điểm theo mỗi chiều.
- R-F13-6: Hẹn giờ ngủ kết thúc khi đang mở màn hình ngủ: dòng phụ đổi thành "Đã tắt lúc {HH:mm}", trả lại chế độ tự khóa của máy.
- R-F13-7: Không có hẹn giờ: chỉ hiện đồng hồ và tên mix.

**Tiêu chí nghiệm thu**
- AC-F13-1: Cho mở màn hình ngủ với giữ sáng bật; thì sau 30 phút màn hình vẫn sáng, không thấy thanh trạng thái.
- AC-F13-2: Cho độ sáng 0,7; khi mở rồi thoát màn hình ngủ; thì độ sáng là 0,2 trong lúc mở và trở về 0,7 khi thoát.

**Hàm AppModel:** `isSleepScreenPresented`, `session`, `togglePlay()`, gia hạn: `extendSession(byMinutes:)`.

---

## F14 · Phát nền, màn hình khóa, gián đoạn

**Mục tiêu:** âm chạy suốt đêm khi khóa máy, điều khiển được từ màn hình khóa, xử lý đúng cuộc gọi và tai nghe.

**Quy tắc**
- R-F14-1: Phiên âm thanh dạng `.playback`: phát khi khóa máy, khi mở app khác, khi gạt nút im lặng.
- R-F14-2: Màn hình khóa và Trung tâm điều khiển hiện: tiêu đề `mix.title`, nghệ sĩ "Noize", ảnh icon app. Có hẹn giờ ngủ thì hiện thanh tiến độ (thời lượng = tổng hẹn giờ, đã qua = thời gian đã chạy); không có thì hiện dạng phát trực tiếp.
- R-F14-3: Lệnh từ xa: phát, dừng, phát/dừng. Không có bỏ qua, tua, tốc độ.
- R-F14-4: Gián đoạn bắt đầu (cuộc gọi, FaceTime, báo thức của máy): engine dừng; AppModel đặt `isPlaying = false`, nhớ "đang phát trước gián đoạn".
- R-F14-5: Gián đoạn kết thúc với `shouldResume = true` và trước đó đang phát: phát lại, to dần 3 giây. `shouldResume = false`: giữ Dừng, hiện `toast.interrupted` khi người dùng mở app.
- R-F14-6: Tai nghe hoặc loa Bluetooth bị ngắt: engine tự dừng, gửi `.headphonesUnplugged`; hiện `toast.headphonesUnplugged`. Cắm lại không tự phát.
- R-F14-7: Kết nối thiết bị mới (AirPods) khi đang phát: phát tiếp qua thiết bị mới, gián đoạn dưới 300 ms.
- R-F14-8: `settings.mixWithOthers` = false (mặc định): app khác bắt đầu phát nhạc thì Noize bị gián đoạn và dừng; không tự phát lại; hiện `toast.otherAudio` khi mở app. = true: Noize phát chồng cùng app khác, và khi Noize bắt đầu phát không làm app khác dừng.
- R-F14-9: Dịch vụ âm thanh hệ thống khởi động lại (`.mediaServicesReset`): engine tự dựng lại; nếu trước đó đang phát thì phát tiếp.
- R-F14-10: Phát liên tục tối thiểu 12 giờ không rè, không ngắt, không tăng bộ nhớ quá 10 MB so với giờ đầu.
- R-F14-11: Chế độ nguồn điện thấp không làm dừng phát.

**Trường hợp biên và lỗi**

| Tình huống | Hành vi | Thông báo |
|---|---|---|
| Siri được gọi khi đang phát | Gián đoạn ngắn rồi phát tiếp theo R-F14-5 | Không |
| Ghi âm hoặc quay video bằng app khác | Như R-F14-8 | `toast.otherAudio` |
| Kích hoạt phiên âm thanh thất bại | Không phát | `toast.playFailed` |

**Tiêu chí nghiệm thu**
- AC-F14-1: Cho đang phát, khóa máy; khi chờ 60 phút; thì âm vẫn phát liên tục.
- AC-F14-2: Cho đang phát qua tai nghe có dây hoặc Bluetooth; khi rút hoặc tắt tai nghe; thì âm dừng ngay, không phát ra loa.
- AC-F14-3: Cho đang phát; khi có cuộc gọi đến rồi từ chối; thì âm tự phát lại trong 3 giây.
- AC-F14-4: Cho đang phát, khóa máy; khi chạm Dừng trên màn hình khóa; thì âm dừng và app mở lên thấy trạng thái Dừng.

**Hàm AppModel:** xử lý `engine.events`; `isPlaying`; `settings.mixWithOthers` qua `updateSettings(_:)`.

---

## F15 · Nhập âm của bạn

**Mục tiêu:** thêm file âm thu thật (mp3, m4a, wav, aiff, caf) để trộn như âm có sẵn.

**Luồng chính**
1. Tab Âm thanh, nhóm "Của bạn" hoặc menu: chạm "Nhập âm".
2. Bảng chọn file của iOS mở; chọn một hoặc nhiều file (tối đa 10 một lần).
3. App chép file vào `Application Support/Noize/Imported/<uuid>.<đuôi>`, đọc thời lượng, kiểm tra, đặt tên mặc định bằng tên file bỏ đuôi.
4. Âm mới hiện ở nhóm "Của bạn"; chạm để thêm vào mix.

**Quy tắc**
- R-F15-1: Định dạng: mp3, m4a (AAC hoặc ALAC), wav, aiff, caf. Kiểm tra bằng cách mở được bằng `AVAudioFile`, không chỉ dựa vào đuôi file.
- R-F15-2: Dung lượng tối đa 200 MB mỗi file. Thời lượng từ 4 giây (đủ cho đoạn trộn chồng 2 giây) đến 60 phút.
- R-F15-3: Engine đọc dần file từ đĩa (docs/03 mục 16), nên cả file được dùng làm vòng lặp và bộ nhớ không tăng theo độ dài file. File dài hơn 60 phút: không nhập, hiện `toast.importTooLong`.
- R-F15-4: Tối đa 50 âm nhập. Đủ 50 thì nút "Nhập âm" mờ và hiện `toast.maxImported`.
- R-F15-5: Tên mặc định: tên file bỏ đuôi, cắt còn 40 ký tự. Trùng tên âm nhập khác thì thêm " (2)", " (3)"…
- R-F15-6: Âm nhập phát lặp vô hạn, chỗ nối được trộn chồng (docs/03); dùng được mọi điều khiển lớp trừ tham số riêng (R-F04-10).
- R-F15-7: Đổi tên: 1–40 ký tự. Xóa: hỏi `confirm.deleteImported`; xóa file trên đĩa, bỏ lớp đó khỏi mix hiện tại; mix đã lưu có âm này giữ nguyên lớp nhưng bị đánh dấu thiếu (R-F08-10).
- R-F15-8: Mở app: âm nhập nào mất file trên đĩa thì xóa khỏi danh sách, không báo.
- R-F15-9: Chép file chạy nền, không chặn giao diện; trong lúc chép hiện ô âm mờ với vòng xoay.
- R-F15-10: Âm nhập không nằm trong bản sao lưu (F18).

**Trường hợp biên và lỗi**

| Tình huống | Hành vi | Thông báo |
|---|---|---|
| File không mở được hoặc hỏng | Bỏ qua file đó, xóa bản đã chép | `toast.importUnsupported` |
| File lớn hơn 200 MB | Bỏ qua | `toast.importTooLarge` |
| File ngắn hơn 4 giây | Bỏ qua | `toast.importTooShort` |
| File dài hơn 60 phút | Bỏ qua | `toast.importTooLong` |
| Hết dung lượng máy khi chép | Hủy, xóa phần đã chép | `toast.importNoSpace` |
| Chọn nhiều file, vài file lỗi | Nhập file tốt, báo một toast tổng | `toast.importPartial` |
| Không có quyền đọc file (iCloud chưa tải) | Bỏ qua | `toast.importUnsupported` |

**Tiêu chí nghiệm thu**
- AC-F15-1: Cho file "mưa rừng.m4a" dài 4 phút; khi nhập; thì nhóm "Của bạn" có âm "mưa rừng", thêm vào mix phát lặp không có khoảng lặng hay tiếng bụp ở chỗ nối.
- AC-F15-2: Cho file 45 phút; khi nhập và phát; thì nhập thành công, vòng lặp dài đủ 45 phút, bộ nhớ app tăng dưới 10 MB so với trước khi phát.
- AC-F15-3: Cho file văn bản đổi đuôi thành .mp3; khi nhập; thì hiện `toast.importUnsupported`, thư mục Imported không có file thừa.

**Hàm AppModel:** `importSound(from:)`, `renameImported(id:name:)`, `deleteImported(id:)`, `importedSounds`.

---

## F16 · Cài đặt

**Mục tiêu:** chỉnh hành vi chung của app ở một chỗ.

**Quy tắc**
- R-F16-1: Danh sách và phạm vi:

| Mục | Trường | Phạm vi | Mặc định |
|---|---|---|---|
| Giao diện | `theme` | Tối, Sáng, Theo máy | Tối |
| Âm lượng tối đa | `maxVolume` | 30–100%, bước 5% | 85% |
| To dần khi phát | `fadeInSeconds` | 0–10 giây, bước 0,5 | 3 giây |
| Nhỏ dần mặc định của hẹn giờ ngủ | `defaultFadeOutSeconds` | 10 giây, 30 giây, 1, 2, 3, 5, 10 phút | 1 phút |
| Phát cùng nhạc khác | `mixWithOthers` | Bật, tắt | Tắt |
| Giữ màn hình sáng ở màn hình ngủ | `keepScreenOnInSleepScreen` | Bật, tắt | Bật |
| Rung phản hồi | `haptics` | Bật, tắt | Bật |
| Mục đích dùng | `purposes` | Chọn và kéo thứ tự 7 mục | Theo lần đầu mở |

- R-F16-2: Đổi `maxVolume` có hiệu lực ngay (`engine.setMaxVolume`).
- R-F16-3: "Hiện lại các lời nhắc": xóa mọi khóa lời nhắc đã tắt (`resetHints()`).
- R-F16-4: "Sao lưu" và "Khôi phục" theo F18.
- R-F16-5: "Xóa toàn bộ dữ liệu": hỏi hai lần (`confirm.resetAll1`, `confirm.resetAll2`); xóa cài đặt, mix đã lưu, mix cuối, âm nhập (cả file); dừng phát; quay về màn hình lần đầu mở.
- R-F16-6: Mục "Giới thiệu": phiên bản (`CFBundleShortVersionString` và số build), dòng "Mọi âm được tạo bằng thuật toán ngay trên máy; không có dữ liệu nào rời khỏi iPhone.", mục "Lưu ý sức khỏe" (nội dung các lời nhắc an toàn của F19).
- R-F16-7: Mọi thay đổi cài đặt lưu file ngay (R-DATA-2).

**Tiêu chí nghiệm thu**
- AC-F16-1: Cho `maxVolume` 50%; khi phát ở âm lượng tổng 100%; thì mức đầu ra bằng mức ở `maxVolume` 100% với âm lượng tổng 50% (cùng ánh xạ của engine).
- AC-F16-2: Cho chọn Giao diện Sáng; thì toàn app đổi sang sáng ngay, trừ màn hình ngủ luôn đen.
- AC-F16-3: Cho xóa toàn bộ dữ liệu; khi mở lại app; thì hiện màn hình lần đầu mở, thư mục Imported trống.

**Hàm AppModel:** `settings`, `updateSettings(_:)`, `resetAllData()`, `exportBackup()`, `importBackup(from:)`.

---

## F17 · Lần đầu mở

**Mục tiêu:** trong 30 giây, app biết chủ nhân dùng để làm gì và có sẵn một bộ âm hợp.

**Luồng chính**
1. Màn 1 "Chào bạn": tên Noize, ba dòng giới thiệu, nút "Bắt đầu".
2. Màn 2 "Bạn dùng Noize để làm gì?": chọn nhiều trong 6 mục: Tập trung, Giảm căng thẳng (relax), Thiền, Ngủ, Che ồn, Ru bé. Thứ tự chạm là thứ tự ưu tiên.
3. Màn 3 "Chọn bộ âm để bắt đầu": hiện 2 bộ đầu của mỗi mục đã chọn; chọn một.
4. Chạm "Xong": `completeOnboarding(purposes:startScene:)`; vào tab Nghe với bộ âm đã nạp, chưa phát.

**Quy tắc**
- R-F17-1: Hiện khi `settings.onboardingDone == false`.
- R-F17-2: Mỗi màn có nút "Bỏ qua". Bỏ qua: `purposes` rỗng, nạp bộ `sleep_deep`, đặt `onboardingDone = true`.
- R-F17-3: Màn 2 phải chọn ít nhất 1 mục thì nút "Tiếp" mới bật.
- R-F17-4: Mục "Tần số" không có ở màn 2; nó luôn đứng cuối thứ tự mục đích.
- R-F17-5: Không hỏi quyền nào (app không cần micro, thông báo hay vị trí ở Bản 1).

**Tiêu chí nghiệm thu**
- AC-F17-1: Cho cài mới; khi chọn Thiền rồi Ngủ, chọn "Bát hát", chạm Xong; thì tab Nghe hiện "Bát hát" ở trạng thái Dừng, tab Đã lưu xếp Thiền trước Ngủ.
- AC-F17-2: Cho đã xong lần đầu; khi mở lại app; thì không thấy màn lần đầu nữa.

**Hàm AppModel:** `completeOnboarding(purposes:startScene:)`, `settings.onboardingDone`.

---

## F18 · Sao lưu và khôi phục

**Mục tiêu:** cất cài đặt và mix đã lưu ra một file JSON để giữ hoặc chuyển sang máy khác.

**Luồng chính**
1. Cài đặt → "Sao lưu": app tạo file `Noize-sao-luu-YYYYMMDD.json` (ngày theo giờ máy) và mở bảng chia sẻ của iOS để lưu vào Tệp hoặc gửi đi.
2. Cài đặt → "Khôi phục": chọn file JSON; app đọc, kiểm tra, hỏi xác nhận, rồi thay thế.

**Quy tắc**
- R-F18-1: File sao lưu là `BackupFile` (docs/05): cài đặt, mix đã lưu, mix cuối. Không có âm nhập.
- R-F18-2: Khôi phục là thay thế toàn bộ cài đặt, mix đã lưu, mix cuối. Hỏi `confirm.restore` có ngày xuất file.
- R-F18-3: Không đụng âm đã nhập. Lớp trong bản sao lưu trỏ tới âm nhập không có trên máy thì giữ nguyên và bị đánh dấu thiếu (R-F08-10).
- R-F18-4: Khôi phục khi đang phát: dừng phát trước, áp mix cuối của bản sao lưu ở trạng thái Dừng.
- R-F18-5: `schemaVersion` của file lớn hơn bản app hiểu: từ chối, hiện `toast.restoreTooNew`.
- R-F18-6: Khôi phục giữ `onboardingDone = true` dù file ghi gì.

**Trường hợp biên và lỗi**

| Tình huống | Hành vi | Thông báo |
|---|---|---|
| File không phải JSON hoặc sai cấu trúc | Không đổi gì | `toast.restoreInvalid` |
| File từ bản app mới hơn | Không đổi gì | `toast.restoreTooNew` |
| Ghi file lỗi giữa chừng | Ghi nguyên tử nên dữ liệu cũ còn nguyên | `toast.saveFailed` |

**Tiêu chí nghiệm thu**
- AC-F18-1: Cho 5 mix đã lưu; khi sao lưu, xóa toàn bộ dữ liệu, rồi khôi phục từ file đó; thì có lại đủ 5 mix và cài đặt như cũ.
- AC-F18-2: Cho file JSON hỏng; khi khôi phục; thì không có gì thay đổi và hiện `toast.restoreInvalid`.

**Hàm AppModel:** `exportBackup()`, `importBackup(from:)`.

---

## F19 · An toàn

**Mục tiêu:** bảo vệ tai và nói rõ giới hạn của các âm tần số.

**Quy tắc**
- R-F19-1: Âm lượng tổng mặc định 70%; giới hạn tối đa `maxVolume` mặc định 85% (F16).
- R-F19-2: Lần đầu kéo âm lượng tổng vượt 80%: hiện lời nhắc một lần `hint.highVolume`.
- R-F19-3: Lời nhắc âm cao (`hint.highFrequency`), binaural (`hint.binauralHeadphones`), tần số (`hint.frequencyInfo`) theo F06.
- R-F19-4: Lần đầu áp bộ âm mục Ru bé hoặc thêm âm nhóm Ru bé: lời nhắc một lần `hint.babyDistance`.
- R-F19-5: Phát luôn to dần (F01), chuyển bộ âm luôn chuyển chéo; không có âm nào bật lên ở mức đầy ngay.
- R-F19-6: Không có hình ảnh nhấp nháy nhanh hơn 3 lần mỗi giây ở bất kỳ màn nào (kể cả isochronic).
- R-F19-7: App không đưa ra lời hứa chữa bệnh. Mô tả âm tần số chỉ nói âm đó là gì.

**Tiêu chí nghiệm thu**
- AC-F19-1: Cho cài mới; khi kéo âm lượng tổng từ 70% lên 85%; thì hiện `hint.highVolume` đúng một lần; chọn "Không nhắc lại" thì lần sau không hiện.
- AC-F19-2: Cho cài mới; khi chạm bộ "Bụng mẹ"; thì hiện `hint.babyDistance`.

---

## Quy tắc chung về dữ liệu

- R-DATA-1: Mix cuối tự lưu vào `last-mix.json` 2 giây sau thay đổi cuối cùng (debounce), và lưu ngay khi app vào nền.
- R-DATA-2: Cài đặt lưu ngay khi đổi; mix đã lưu và danh sách âm nhập lưu ngay sau mỗi thao tác thêm, sửa, xóa, đổi thứ tự.
- R-DATA-3: File đọc lỗi (JSON hỏng): đổi tên thành `<tên>.broken` (ghi đè bản `.broken` cũ), dùng giá trị mặc định cho phần đó, hiện `toast.dataBroken` một lần khi mở app. File chưa có thì dùng mặc định, không báo.
- R-DATA-4: Hệ thống tắt app khi ở nền: lần mở sau nạp mix cuối, settings, mix đã lưu; không có phiên, không tự phát (R-SES-2, R-F01-9).
- R-DATA-5: Dữ liệu không bao giờ rời máy; không có mã gửi mạng.

**Tiêu chí nghiệm thu**
- AC-DATA-1: Cho sửa âm lượng một lớp rồi buộc tắt app sau 3 giây; khi mở lại; thì âm lượng lớp đúng giá trị mới.
- AC-DATA-2: Cho `saved-mixes.json` bị ghi rác; khi mở app; thì danh sách mix trống, có file `saved-mixes.json.broken`, hiện `toast.dataBroken` một lần, app không treo.

---

## F20–F25 · Bản 2 (tóm tắt)

**F20 · Dò tần số ù tai và bộ lọc khoét.** Mục tiêu: giảm khó chịu do ù tai bằng tiếng ồn bị khoét quanh tần số ù. Quy tắc chính: màn dò phát âm đơn tần 250–12.000 Hz, người dùng kéo tới khi giống tiếng ù nhất, rồi so hai lựa chọn gần (±1/6 quãng tám) ba lần để tinh chỉnh; lưu `settings.tinnitusHz`; bật khoét dùng `eq.notch` (`frequencyHz = tinnitusHz`, độ rộng ½ hoặc 1 quãng tám) qua `notchEQ`. Ràng buộc: ghi rõ không thay cho khám; ù tai kéo dài nên đi khám tai mũi họng; âm lượng dò tối đa 40%.

**F21 · Báo thức nhẹ.** Mục tiêu: đánh thức bằng âm to dần. Quy tắc chính: chọn giờ báo thức; nếu app còn đang phát lúc đó (hẹn giờ ngủ "Không tắt"), chuyển chéo sang âm báo thức to dần 60 giây; dự phòng bằng thông báo cục bộ có âm ≤ 30 giây. Ràng buộc: iOS không cho app tự phát âm khi đã bị treo; app nên có hướng dẫn giữ phát cả đêm.

**F22 · Phím tắt Siri (App Intents, có từ iOS 16).** Mục tiêu: "Phát Ngủ sâu", "Bắt đầu hẹn giờ 30 phút", "Dừng Noize" bằng giọng nói hoặc app Phím tắt. Quy tắc chính: intent mở app ở nền và gọi AppModel. Ràng buộc: kiểm tra có chạy được với Apple ID miễn phí.

**F23 · Live Activity và widget màn hình khóa.** Mục tiêu: xem thời gian còn lại của phiên trên màn hình khóa, Dynamic Island và widget. Ràng buộc: widget cần App Groups để đọc dữ liệu app; tài khoản Apple ID miễn phí có thể không dùng được App Groups, nên có thể cần gói Apple Developer trả phí. Live Activity cần iOS 16.1 trở lên.

**F24 · Hiệu chỉnh theo tai.** Mục tiêu: bù đường nghe riêng của chủ nhân. Quy tắc chính: phát dải nhiễu hẹp ở 10 tần số EQ, người dùng kéo tới mức vừa nghe thấy; app tạo đường bù (tối đa ±6 dB mỗi dải) áp thêm vào EQ, bật tắt được. Ràng buộc: làm trong phòng yên tĩnh, đeo tai nghe.

**F25 · Thống kê.** Mục tiêu: xem số phút tập trung, phút thiền theo ngày, tuần. Quy tắc chính: ghi khi phiên Pomodoro, thiền kết thúc hoặc bị hủy (tính phần đã chạy); lưu cục bộ trong `stats.json`. Ràng buộc: không gửi đi đâu.

---

## Chuỗi văn bản

| Khóa | Nội dung |
|---|---|
| `toast.emptyMix` | Chưa có âm nào. Chọn một âm trong tab Âm thanh hoặc một bộ âm. |
| `toast.playFailed` | Không phát được âm thanh. Thử lại sau vài giây. |
| `toast.maxLayers` | Tối đa 8 lớp. Bỏ bớt một lớp để thêm âm mới. |
| `toast.maxImportedLayers` | Mỗi mix có tối đa 4 âm của bạn. |
| `toast.layerFailed` | Không thêm được âm này. Thử bỏ bớt lớp khác. |
| `toast.missingSound` | Có âm không còn trên máy nên đã được bỏ qua. |
| `toast.clamped` | Đã đưa về giới hạn cho phép: {giá trị}. |
| `toast.eqReset` | Đã đặt lại tần số. · Hoàn tác |
| `toast.sceneApplied` | Đã chuyển sang “{tên}”. · Hoàn tác |
| `toast.mixCleared` | Đã bỏ tất cả âm. · Hoàn tác |
| `toast.saved` | Đã lưu “{tên}” |
| `toast.savedUpdated` | Đã lưu thay đổi vào “{tên}” |
| `toast.savedDeleted` | Đã xóa “{tên}”. · Hoàn tác |
| `toast.maxSaved` | Đã đủ 100 mix. Xóa bớt để lưu mix mới. |
| `toast.emptyMixSave` | Mix đang trống, chưa có gì để lưu. |
| `toast.saveFailed` | Không lưu được. Máy có thể đã hết dung lượng. |
| `toast.headphonesUnplugged` | Đã tạm dừng vì tai nghe bị ngắt. |
| `toast.interrupted` | Âm đã dừng do cuộc gọi hoặc ứng dụng khác. |
| `toast.otherAudio` | Noize đã dừng vì ứng dụng khác đang phát. Bật “Phát cùng nhạc khác” trong Cài đặt để phát song song. |
| `toast.pomodoroDone` | Xong {n} chu kỳ tập trung. |
| `toast.meditationDone` | Đã xong {n} phút thiền. |
| `toast.breathingDone` | Đã xong bài thở. |
| `toast.maxImported` | Đã đủ 50 âm của bạn. Xóa bớt để nhập thêm. |
| `toast.importUnsupported` | Không đọc được file này. Hãy dùng mp3, m4a, wav, aiff hoặc caf. |
| `toast.importTooLarge` | File lớn hơn 200 MB nên không nhập được. |
| `toast.importTooShort` | File ngắn hơn 4 giây nên không nhập được. |
| `toast.importTooLong` | File dài hơn 60 phút nên không nhập được. |
| `toast.importNoSpace` | iPhone đã hết dung lượng, chưa nhập được file. |
| `toast.importPartial` | Đã nhập {a} file, bỏ qua {b} file không hợp lệ. |
| `toast.importDone` | Đã thêm “{tên}” vào Của bạn. |
| `toast.restoreDone` | Đã khôi phục từ bản sao lưu. |
| `toast.restoreInvalid` | File này không phải bản sao lưu của Noize. |
| `toast.restoreTooNew` | Bản sao lưu được tạo từ phiên bản Noize mới hơn. Hãy cập nhật app. |
| `toast.dataBroken` | Không đọc được {phần dữ liệu}. Đã dùng mặc định; bản lỗi được giữ lại để kiểm tra. |
| `confirm.clearMix` | Bỏ tất cả âm khỏi mix? · Nút: Bỏ tất cả |
| `confirm.replaceSession` | Đang có phiên “{tên phiên}”. Kết thúc phiên đó để bắt đầu phiên mới? · Nút: Kết thúc và bắt đầu |
| `confirm.endSession` | Kết thúc phiên “{tên phiên}”? · Nút: Kết thúc |
| `confirm.deleteImported` | Xóa “{tên}” khỏi máy? Mix đã lưu có âm này sẽ bị thiếu âm. · Nút: Xóa |
| `confirm.restore` | Thay toàn bộ cài đặt và mix đã lưu bằng bản sao lưu ngày {dd/MM/yyyy}? Âm bạn đã nhập vẫn giữ nguyên. · Nút: Khôi phục |
| `confirm.resetAll1` | Xóa toàn bộ dữ liệu của Noize? · Nút: Tiếp tục |
| `confirm.resetAll2` | Thao tác này xóa cả mix đã lưu và âm bạn đã nhập, không hoàn tác được. · Nút: Xóa hết |
| `hint.highVolume` | Nghe lâu ở âm lượng lớn có thể hại tai. Khi đeo tai nghe, nên giữ dưới 60%. · Nút: Đã hiểu, Không nhắc lại |
| `hint.highFrequency` | Âm trên 8.000 Hz nghe gắt và dễ mỏi tai. Hãy để âm lượng thật nhỏ. · Nút: Đã hiểu, Không nhắc lại |
| `hint.binauralHeadphones` | Binaural cần tai nghe: mỗi tai nghe một tần số khác nhau. Ra loa ngoài sẽ không có hiệu ứng. · Nút: Đã hiểu, Không nhắc lại |
| `hint.binauralCarrier` | Binaural nghe rõ nhất khi tần số nền dưới 1.500 Hz. |
| `hint.frequencyInfo` | Âm tần số, binaural và Solfeggio được nhiều người dùng để thư giãn, nhưng chưa có bằng chứng khoa học vững chắc về tác dụng. Noize không phải thiết bị y tế. · Nút: Đã hiểu, Không nhắc lại |
| `hint.babyDistance` | Khi ru bé, đặt điện thoại cách nôi khoảng 2 m và để âm lượng nhỏ. · Nút: Đã hiểu, Không nhắc lại |
| `hint.eqAdvancedActive` | Đang có chỉnh 10 dải ở chế độ Nâng cao. |
| `empty.search` | Không có âm nào khớp “{chuỗi}”. |
| `empty.saved` | Chưa có mix nào. Chỉnh mix theo ý rồi chạm “Lưu mix hiện tại”. |
| `empty.imported` | Thêm file âm thu thật từ app Tệp: mp3, m4a, wav, aiff, caf. |
| `error.catalog` | Không đọc được thư viện âm. Hãy cài lại app. |
| `button.play` | Phát |
| `button.pause` | Dừng |
| `button.undo` | Hoàn tác |
| `button.saveMix` | Lưu mix hiện tại |
| `button.saveChanges` | Lưu thay đổi vào “{tên}” |
| `button.import` | Nhập âm |
| `button.preview` | Nghe thử |
| `button.addToMix` | Thêm vào mix |
| `button.removeFromMix` | Bỏ khỏi mix |
| `button.resetLayer` | Đặt lại |
| `button.start` | Bắt đầu |
| `button.resume` | Tiếp tục |
| `button.skipPhase` | Bỏ qua |
| `button.endSession` | Kết thúc |
| `button.extend15` | +15 phút |
| `button.exit` | Thoát |
| `label.phaseFocus` | Tập trung |
| `label.phaseShortBreak` | Nghỉ ngắn |
| `label.phaseLongBreak` | Nghỉ dài |
| `label.phaseReady` | Sẵn sàng: {pha kế} |
| `label.prepare` | Chuẩn bị |
| `label.meditating` | Đang thiền |
| `label.inhale` | Hít vào |
| `label.hold` | Giữ |
| `label.exhale` | Thở ra |
| `label.cycle` | Chu kỳ {i}/{n} |
| `label.remaining` | Còn {thời gian} |
| `label.stoppedAt` | Đã tắt lúc {HH:mm} |
| `label.edited` | (đã chỉnh) |
| `label.missingSounds` | Thiếu {n} âm |

Tên phiên hiển thị: sleep "Hẹn giờ ngủ", pomodoro "Pomodoro", meditation "Thiền", breathing tên mẫu thở. Tên phần dữ liệu trong `toast.dataBroken`: settings "cài đặt", savedMixes "mix đã lưu", lastMix "mix gần nhất", importedSounds "danh sách âm của bạn".

---

## Đề xuất sửa hợp đồng — đã chốt

Lead đã đưa các đề xuất dưới đây vào hợp đồng (Models.swift, Sessions.swift, Store.swift, AudioContracts.swift, AppModel.swift). Tên trong cột "Hợp đồng" là tên thật để dùng.

| # | Đề xuất | Hợp đồng |
|---|---|---|
| H1 | Lời nhắc "Không nhắc lại" | `AppSettings.dismissedHints`; AppModel `shouldShowHint(_:)`, `dismissHint(_:)`, `resetHints()`. Khóa: `highVolume`, `highFrequency`, `binauralHeadphones`, `frequencyInfo`, `babyDistance` |
| H2 | Nguồn của mix, "(đã chỉnh)" | `MixState.sourceID` ("scene:<id>" hoặc "saved:<UUID>"), `MixState.isEdited`; AppModel `activeSceneID` |
| H3 | Hoàn tác một cấp | AppModel `undoLabel`, `undo()` (áp bộ âm, áp mix đã lưu, bỏ tất cả, đặt lại tần số, xóa mix đã lưu) |
| H4 | Ghi đè mix đã lưu | AppModel `overwriteSaved(id:)` |
| H5 | Gia hạn hẹn giờ ngủ | AppModel `extendSession(byMinutes:)` |
| H6 | Bỏ qua pha Pomodoro | AppModel `skipSessionPhase()`; `SessionMachine.skipPhase(at:)` |
| H7 | Nhớ cấu hình phiên | `AppSettings.lastSleepMinutes`, `lastSleepFadeSeconds`, `lastPomodoro`, `lastMeditation`, `lastBreathing` |
| H8 | App vào nền, về trước | AppModel `handleScenePhase(_:)` |
| A1 | Biết đang ra tai nghe | `AudioEngineControlling.isHeadphoneRoute`, `EngineEvent.routeChanged(headphones:)`; AppModel `isHeadphoneRoute` |
| A2 | App khác chiếm âm thanh | `EngineEvent.otherAudioTookOver` |
| A3 | Bộ nhớ âm nhập | Engine đọc dần từ đĩa; nhận file 4 giây đến 60 phút; R-F15-2, R-F15-3 đã sửa |
| A4 | Nghe thử hạ mix | Ghi trong chú thích `preview` của AudioContracts: hạ 10 dB, tự chạy và tự dừng khi mix đang dừng |
| A5 | Tiến độ màn hình khóa | `AudioEngineControlling.setNowPlayingProgress(elapsedSeconds:totalSeconds:)` |

Thêm từ đặc tả giao diện: AppModel `addLayer(soundID:params:) -> UUID?`, `replaceLayer(id:with:)`, `sessionSpec`, `previewBell(_:)`.
