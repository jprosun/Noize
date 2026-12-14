# QA-REPORT (W3-QA, noize-qa)

Ngày 14/12/2026. Bản kiểm: nhánh `wave3/noize-qa` (= main `b82a234`, đã có AppModel nối thật, 5 tab UI, engine thật). Máy ảo `Noize-wiring-17` (iPhone 17, iOS 27.2), build Debug, cài mới. Dùng "Phiên thử nhanh" để thử phiên.
**Báo cáo chưa đủ: hết hạn mức giữa chừng.** Mục "Trạng thái từng AC" ghi rõ cái nào tôi tự kiểm trên máy ảo, cái nào chỉ dựa trên test của agent chủ, cái nào chưa kiểm.

## Tóm tắt lỗi

| ID | Mức | Agent chủ | Tóm tắt |
|---|---|---|---|
| QA-001 | Trung bình | noize-ui-library | Sau khi đóng hộp "Lưu ý" mà ô tìm kiếm đang có chữ, ô tìm lấy lại tiêu điểm, bàn phím bật lại và che thanh tab + mini player: chạm đầu vào tab/Phát rơi vào bàn phím |
| QA-002 | Trung bình | noize-ui-sessions | Màn chạy Thiền nền luôn tối (#05070F) nhưng chữ dùng màu theo giao diện: ở giao diện Sáng đồng hồ, "Đang thiền", "Xong phiên" gần như vô hình; giờ trên thanh trạng thái tối trên nền tối |
| QA-003 | Thấp | noize-ui-library | AC-UI-1: tên lớp trong khay trộn bị cắt ("Chuông x…", "Âm đơn t…", "Binaural…" — không biết binaural nào) |
| QA-004 | Thấp | noize-ui-listen / lead (Shell) | Mini player và dòng "Áp lên cả mix · …" ở tab Tần số hiện tên gốc, không có "(đã chỉnh)" như tab Nghe (AC-F03-3 chỉ đúng ở tab Nghe) |
| QA-005 | Thấp | lead (ToastHost) / noize-ui-sessions | Toast "Đã chuyển sang “Bát hát”. Hoàn tác" đè lên đầu trang bước 3 của Lần đầu mở (nút Quay lại, tiêu đề) |
| QA-006 | Thấp | noize-ui-library, lead | Trợ năng: các phần tử "Dải …" của EQ xếp thành một cột (khung không trùng chỗ điểm vẽ); thanh tab có hai Button lồng cùng nhãn (XCUITest phải dùng `.firstMatch`) |

Cao: 0. Trung bình: 2. Thấp: 4.

### Chi tiết QA-001 (lỗi lead ghi chú "chạm đầu không ăn")
- Bước: tab Âm thanh → chạm ô tìm, gõ "don tan" → chạm ô "Âm đơn tần" → hộp "Lưu ý" → "Đã hiểu".
- Mong đợi: về trạng thái trước khi mở hộp, chạm thanh tab chuyển tab ngay.
- Thực tế: bàn phím hiện lại (ô tìm lấy lại tiêu điểm), thanh tab và mini player bị ẩn theo `keyboardVisible`; chạm vào vùng thanh tab trúng bàn phím.
- Có test tự động: `testSearchFocusIsNotRestoredAfterHintAlert` (dùng `XCTExpectFailure`; khi sửa xong test sẽ báo, gỡ `XCTExpectFailure`).
- Không tái hiện được khi không dùng ô tìm: ở tab Tần số, đóng hộp binaural rồi chạm tab sau ≥1,5 s thì ăn ngay lần đầu. Chạm trong vài mili giây sau "Đã hiểu" thì bị nuốt (iOS bỏ qua cảm ứng lúc hộp đóng), người dùng thật không làm nhanh vậy. Kết luận: nguyên nhân thực của ghi chú là QA-001.

### Chi tiết QA-002
- Bước: Cài đặt → Giao diện Sáng; tab Phiên → Thiền → Bắt đầu.
- Thực tế: nền đen, chữ dùng `textPrimary/textSecondary` của giao diện sáng (tối) nên tương phản ~1,3:1. Sửa: ép `colorScheme = .dark` cho `SessionRunView` khi `kind == .meditation`.

## Hiệu chỉnh độ to và file nghe thử
Chi tiết, bảng `gainDb` đề xuất cho 89 âm: `docs/progress/noize-qa.md`. Catalog thật có **89 âm** (không phải 94).
- Không có âm nào không đo được. 73/89 âm lệch quá ±1 dB so với `gainDb = 0` hiện có (phần lớn do độ lệch hệ thống L − RMS ≈ +2…+6 dB, trung vị đề xuất −2,5 dB).
- 5 âm bị kẹp theo đỉnh: `clock` (+12 → +1,5), `typing`, `heartbeat`, `cat_purr`, `womb`. `clock`/`typing` không thể đạt −20 mà không vỡ đỉnh.
- **Nghe thử bằng tai: chưa làm** (tôi không nghe được; ba agent âm cũng chưa nghe). Đã xuất 89 file `build/auditions/<id>.wav` (30 s) kèm `index.md` và `analysis.csv` (bước nhảy mẫu, DC, lặp, im lặng dài nhất). Chủ nhân/lead cần nghe theo `docs/08` mục 4; ưu tiên: after_rain, gió, rain_tin_roof, aquarium, campfire/fireplace, clock, typing, heartbeat/womb.

## UI test khói
`UITests/NoizeUITests.swift`, chạy bằng `scripts/run-ui-tests.sh <UDID>` (7 test). Lần chạy đầy đủ cuối: 6/7 pass; `testSmokeFlow` fail ở bước kéo EQ do tôi tính sai toạ độ kéo; sau khi sửa, `testSmokeFlow` chạy riêng **pass** (54,8 s: phát, thêm lớp Nâu, kéo dải 125 Hz xuống −4,5 dB, hẹn giờ ngủ 15 phút, lưu mix, thấy mix ở Đã lưu). Chưa chạy lại cả 7 test một lượt sau sửa.

## Trạng thái từng AC
Ký hiệu: **Đạt (tay)** = tôi tự thử trên máy ảo; **Đạt (test)** = chỉ dựa vào test của agent chủ (`docs/progress/*.md`), chưa kiểm lại; **Chưa kiểm** = cần iPhone thật / công cụ khác.

### Bản 1, docs/01
| AC | Trạng thái | Ghi chú |
|---|---|---|
| F01-1 fade-in | Đạt (test) | `testFadeInReachesFullLevelAfterOneSecond` (engine); chưa đo 3 s mặc định |
| F01-2 dừng 0,6 s | Đạt (test) | `testPauseFadesOutThenPausesEngine` |
| F01-3 mix rỗng | Đạt (tay + UI test) | toast "Chưa có âm nào…" |
| F01-4 maxVolume | Đạt (test) | `testMaxVolumeScalesOutputLinearly`, limiter |
| F01-5 mở app ở Dừng | Đạt (tay) | kill + mở lại: mix cuối, trạng thái Dừng |
| F02-1 | Đạt (tay) | "89 âm" |
| F02-2 tìm "mua" | Đạt (test ui-library) | |
| F02-3 nghe thử | Chưa kiểm | cần nghe; test engine dìm −10 dB đạt |
| F02-4 bỏ lớp | Đạt (tay) | chạm ô đã chọn bỏ khỏi mix (chưa đo fade 1 s) |
| F03-1 lớp thứ 9 | Đạt (tay + UI test) | "Tối đa 8 lớp…", ô còn lại mờ (AC-UI-5) |
| F03-2 bỏ lớp giữa | Đạt (test) | `testAddingAndRemovingLayersDoesNotClick` |
| F03-3 "(đã chỉnh)" | Đạt (tay) tab Nghe; **lỗi QA-004** ở mini player/Tần số | |
| F03-4 bỏ tất cả + Hoàn tác | Đạt (tay) | |
| F04-1, F04-2 | Chưa kiểm lại | mở bảng chỉnh Mưa nhẹ (thấy Âm lượng, Trái phải, Tông riêng, Cắt trầm); chưa cuộn tới tham số riêng |
| F04-3 cắt trầm đẩy cắt chói | Đạt (test ui-library) | |
| F04-4 giữ nút + | Chưa kiểm | |
| F05-1 | Chưa kiểm | |
| F05-2 | Đạt (test) | `testHighCutRemovesAtLeast30dBAbove4kHz` |
| F05-3 đặt lại + Hoàn tác | Chưa kiểm tay | |
| F05-4 đỉnh ≤ −1 dBFS | Đạt (test) | `testLimiterKeepsEightLoudLayersAtOrBelowFullScale` |
| F06-1…3 | Đạt (test) | test tone/binaural/isochronic của noize-sound-tonal |
| F06-4 60% | Đạt (test lead-wiring) | thanh trượt kẹp; thấy âm đơn tần 15%, binaural 20% |
| F07-1 thứ tự theo mục đích | Đạt (tay một phần) | tab Nghe/Đã lưu đổi thứ tự theo `purposes` (ui-listen đã chụp); tôi chưa kiểm lại |
| F07-2 áp bộ + phát | Đạt (tay) | toast + Hoàn tác |
| F07-3 Hoàn tác bộ | Đạt (tay) | mix cũ trở lại (vẫn đang phát) |
| F08-1 lưu, mở lại | Đạt (tay một phần) | lưu "QA …" thấy ở Đã lưu, `saved-mixes.json` có; chưa bấm phát lại sau kill |
| F08-2 xóa + Hoàn tác | Đạt (test/ui-listen) | |
| F08-3 kill giữa phát | Đạt (tay) | `last-mix.json` có EQ và âm lượng; mở lại đúng mix, Dừng |
| F09-1 khóa máy | **Chưa kiểm** (iPhone thật) | |
| F09-2 dừng/phát | Đạt (tay, thử nhanh) | đóng băng ở 00:26, phát lại chạy tiếp; hết giờ thì tắt |
| F09-3 nhỏ dần > hẹn | Đạt (test core) | |
| F09-4 thay phiên | Chưa kiểm tay | Pomodoro đã hết lúc thử |
| F10-1 trình tự | Đạt (tay, thử nhanh) | Tập trung 1/2 → Nghỉ ngắn → Tập trung 2/2 → "Xong 2 chu kỳ tập trung."; số tiếng chuông chưa nghe |
| F10-2 đổi bộ nghỉ | Đạt (tay một phần) | mix trả lại sau nghỉ, đủ 4 lớp |
| F10-3 khóa máy | **Chưa kiểm** | |
| F11-1 | Đạt (tay một phần) | chuẩn bị → đang thiền → "Bạn đã thiền 15 phút." (thử nhanh); giờ chuông chưa nghe. **QA-002** ở giao diện Sáng |
| F11-2, F11-3 | Chưa kiểm (F11-3 test core đạt) | |
| F12-1 | Chưa kiểm tay | thử nhanh co cả giây mỗi pha nên phiên 1 phút xong ngay; test core đạt |
| F12-2 | **Chưa kiểm** | |
| F12-3 | Đạt (test core) | |
| F13-1, F13-2 | **Chưa kiểm** (iPhone thật; độ sáng không đo được trên máy ảo) | |
| (F13 giao diện) | Đạt (tay) | nền đen, chữ đỏ cam, không thanh trạng thái, vuốt xuống thoát |
| F14-1…4 | **Chưa kiểm** (iPhone thật) | |
| F15-1…3 | Chưa kiểm | nhập từ Tệp; test core/engine cho phần logic đạt |
| F16-1, F16-2 | F16-2 Đạt (tay) | đổi Sáng ngay trong Cài đặt; F16-1 đạt (test engine) |
| F16-3 xóa dữ liệu | Chưa kiểm tay | |
| F17-1 | Đạt (tay một phần) | onboarding 3 bước, Thiền + Ngủ + "Bát hát" → tab Nghe "Bát hát", Dừng. Thứ tự Đã lưu chưa xem |
| F17-2 | Đạt (tay) | mở lại không hiện onboarding |
| F18-1, F18-2 | Đạt (test core) | chưa thử bảng chia sẻ/Tệp |
| F19-1 | Chưa kiểm | |
| F19-2 | Chưa kiểm | |
| (F19 hộp Lưu ý tần số/binaural) | Đạt (tay) | hiện đúng; loa ngoài có cảnh báo trong thẻ Binaural. Lỗi QA-001 |
| DATA-1 | Đạt (tay một phần) | `last-mix.json` ghi trong 2 s sau chỉnh; mở lại đúng |
| DATA-2 | Đạt (tay) | file rác → `saved-mixes.json.broken`, toast "Không đọc được mix đã lưu…" |

### AC-UI, docs/02
| AC | Trạng thái | Ghi chú |
|---|---|---|
| UI-1 | **Không đạt nhẹ** | QA-003 (tên lớp bị cắt) |
| UI-2 Dynamic Type | Chưa kiểm lại | ui-listen và ui-sessions đã chụp accessibility1 (có lỗi SceneCard đã nêu) |
| UI-3 tương phản sáng | Một phần | giao diện sáng đọc rõ ở Nghe, Âm thanh, Tần số, Phiên, Đã lưu, Cài đặt; **QA-002**; chưa đo bằng Accessibility Inspector |
| UI-4 thanh tab không che | Đạt (tay) | Đã lưu cuộn tới cuối, Âm thanh có khay, Tần số có mini player |
| UI-5 | Đạt (tay + UI test) | |
| UI-6 | Đạt (test ui-library) | |
| UI-7 EQ kéo | Đạt (tay + UI test) | kéo 125 Hz → −4,5 dB (bước 0,5); chạm đúp và kẹp chưa thử |
| UI-8 chip | Chưa kiểm lại | |
| UI-9 mini player | Đạt (tay) | hiện ở Tần số, Phiên, Đã lưu khi có lớp; không ở Nghe; Âm thanh dùng khay |
| UI-10 Màn hình ngủ | Đạt (tay một phần) | nền đen, đỏ cam, không thanh trạng thái, vuốt xuống thoát; tự ẩn 10 s chưa đo |
| UI-11 Giảm chuyển động | **Chưa kiểm** | |
| UI-12 VoiceOver | **Chưa kiểm** | nhãn có đủ trong cây trợ năng (XCUITest đọc được); QA-006 |
| UI-13 biểu tượng iOS 16 | Đạt (phân tích tĩnh) | đối chiếu `name_availability.plist` của SF Symbols: chỉ `cat` (cat_purr) và `fan` (vacuum) là iOS 17, `mountain.2` là 16.1; cả ba có `fallbackSymbol` ≤ 16 và `SymbolImage` tự lùi. Chưa thử trên iOS 16 thật |
| UI-14 Lần đầu mở | Đạt (tay) | 3 bước; xếp bộ theo mục đích đã có ảnh ui-listen |
| UI-15 giữ vị trí cuộn | Chưa kiểm | |
| UI-16 `.engine.` | Đạt | không có kết quả trong `App/Features/` và `App/Shell/`; cũng không có API iOS 17 cấm trong `App/` |

## Việc chỉ kiểm được trên iPhone thật
Khóa máy (hẹn giờ ngủ, chuông Pomodoro/thiền, bài thở), gián đoạn cuộc gọi/Siri, rút tai nghe, Now Playing và nút màn hình khóa, độ sáng Màn hình ngủ, rung, nhập file từ Tệp, hiệu năng CPU/pin/bộ nhớ, và toàn bộ nghe thử bằng tai.

## Việc dở
Chưa chạy: kiểm tay F04/F05 chi tiết, F07-1 sau onboarding, F12-1 với quá trình thật (tắt Phiên thử nhanh), F16-3, F18 qua Tệp, Dynamic Type/Giảm chuyển động, chạy lại cả 7 UI test sau khi sửa. Máy ảo còn đang ở giao diện Sáng và bật Phiên thử nhanh (do tôi đặt khi thử).
