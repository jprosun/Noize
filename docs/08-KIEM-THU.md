# Noize · Kiểm thử

Kiểm thử chia năm tầng, từ nhanh và tự động tới chậm và bằng tai. Agent nào viết code thì viết test cho code đó; noize-qa rà toàn bộ ở Đợt 3; chủ nhân làm tầng cuối trên iPhone.

## 1. Các tầng

| Tầng | Chạy ở đâu | Ai viết | Lệnh hoặc cách chạy |
|---|---|---|---|
| Unit DSP và engine âm | `swift test` trên Mac | noize-dsp, 3 agent âm | `--filter NoizeDSPTests` |
| Logic dữ liệu và phiên | `swift test` trên Mac | noize-core | `--filter NoizeCoreTests` |
| Bộ máy âm thanh (render offline) | `swift test` trên Mac; phần chỉ có trên iOS chạy trên máy ảo | noize-engine | `--filter NoizeAudioTests` |
| Giao diện | Máy ảo iPhone | 4 agent UI, noize-qa | Ảnh chụp, XCUITest khói |
| Thiết bị thật | iPhone của chủ nhân (iOS 16.2) | chủ nhân, theo mục 6 | Thử tay |

Ngưỡng cụ thể của từng test nằm trong tài liệu của module: 03 (engine), 04-DSP (primitive), 04a, 04b, 04c (từng engine âm), 01 (AC nghiệp vụ), 02 (AC-UI).

## 2. Test bắt buộc tối thiểu

| Nhóm | Phải có |
|---|---|
| Hợp đồng (lead) | Factory tạo được cả 26 engine, render ra số hữu hạn; catalog và scenes đọc được, mọi lớp của bộ âm trỏ tới âm có thật; MockAudioEngine chạy |
| Primitive | Độ dốc phổ của trắng, hồng, nâu; đáp ứng biquad; xác định theo seed; EventQueue không mất sự kiện; benchmark Release |
| Engine âm | Mỗi âm: RMS quanh −20 dBFS (tonal −26), đỉnh ≤ −1 dBFS, không NaN, không chu kỳ lặp, đổi tham số không tạo bước nhảy, benchmark |
| Bộ máy âm thanh | Fade đúng ± một khối; thêm và bỏ lớp không bụp; chuông đúng giờ; EQ cắt đúng; 8 lớp nặng trong ngân sách |
| Phiên | Hẹn giờ ngủ, Pomodoro (chuyển pha, đổi bộ âm nghỉ, trả mix), thiền (chuông đầu, giữa, cuối), bài thở (đúng pha, đúng nhịp) với thời gian giả lập |
| Lưu trữ | Ghi rồi đọc lại; file hỏng; sao lưu và khôi phục; giới hạn số lượng |
| Giao diện | Ảnh chụp mọi màn trên iPhone SE (3rd generation) và iPhone 15 Pro, tối và sáng, cỡ chữ mặc định và accessibility1 |
| UI test khói (noize-qa) | Mở app → phát → thêm lớp ở tab Âm thanh → kéo một dải ở tab Tần số → bật hẹn giờ ngủ 15 phút → lưu mix → thấy mix ở Đã lưu |

## 3. Chế độ thử nhanh cho phiên

Thử Pomodoro hay thiền thật mất 30 phút trở lên. Vì vậy:

- Mỗi kiểu phiên của noize-core có tham số khởi tạo `secondsPerMinute: Double = 60`.
- Bản Debug có mục "Phiên thử nhanh" trong Cài đặt (noize-ui-sessions làm nút, lead nối): bật lên thì AppModel tạo phiên với `secondsPerMinute = 1`, tức 25 phút thành 25 giây; lịch fade và chuông gửi cho engine cũng co theo.
- Bản Release không có mục này.

## 4. Hiệu chỉnh độ to và nghe thử

1. `scripts/calibrate-loudness.sh` đo độ to K-weighted 30 giây của mỗi âm ở tham số mặc định, đề xuất `gainDb` để mọi âm cùng mức −20 dB (âm tần số −26 dB). Lead áp vào `catalog.json`.
2. `scripts/export-auditions.sh` xuất `build/auditions/<id>.wav`, 30 giây mỗi âm.
3. Nghe bằng tai nghe tốt ở âm lượng vừa, ghi nhận xét vào `docs/QA-REPORT.md` mục "Nghe thử". Tiêu chí cho mọi âm:
   - Không lách cách, không bụp, không rè khi nghe kỹ.
   - Trong 30 giây không nhận ra đoạn lặp lại y hệt.
   - Không chói tai ở âm lượng vừa; dễ chịu khi để nhỏ hàng giờ.
   - Đúng tính chất mô tả trong catalog (mưa nhẹ phải nhẹ, mái tôn phải nghe ra kim loại).
   - Binaural: đeo tai nghe, tai trái và tai phải khác tần số đúng bằng nhịp ghi trên tên.
4. Âm nào không đạt thì ghi lỗi cho agent âm chủ, kèm mô tả cụ thể ("mưa nhẹ có tiếng tích tích đều mỗi giây").

## 5. Hiệu năng

| Chỉ số | Mục tiêu | Đo bằng |
|---|---|---|
| Render 60 giây một âm (Mac, Release) | < 0,15 giây | Benchmark trong test |
| Render 8 lớp nặng, 60 giây (Mac, Release) | < 0,8 giây | Test hiệu năng của noize-engine |
| CPU của app trên iPhone, 2 lớp, màn hình tắt | ≤ 8% | Xcode → Debug Navigator → CPU |
| CPU của app trên iPhone, 8 lớp nặng | ≤ 20% | Như trên |
| Bộ nhớ khi chưa nhập âm | ≤ 150 MB | Xcode → Memory |
| Năng lượng khi phát nền | "Low" | Xcode → Energy Impact |
| Mở app lạnh | < 2 giây | Bấm giờ |

## 6. Checklist trên iPhone của chủ nhân (iOS 16.2)

Làm sau khi cài theo `docs/09-CAI-LEN-IPHONE.md`. Mỗi dòng ghi Đạt hoặc Không đạt; không đạt thì ghi lại theo mẫu ở mục 7.

| # | Thử | Đạt khi |
|---|---|---|
| 1 | Mở Noize từ icon | Mở trong 2 giây, thấy tab Nghe |
| 2 | Chọn bộ "Ngủ sâu", bấm Phát | Âm to dần trong khoảng 3 giây, không bụp |
| 3 | Khóa máy 10 phút | Vẫn phát liên tục |
| 4 | Gạt nút im lặng bên hông máy | Vẫn phát |
| 5 | Mở màn hình khóa và Trung tâm điều khiển | Thấy tên mix; nút Phát, Dừng hoạt động |
| 6 | Hẹn giờ ngủ 15 phút, nhỏ dần 1 phút, khóa máy | Tắt đúng giờ (lệch dưới 5 giây), nhỏ dần êm |
| 7 | Nhờ người gọi tới khi đang phát | Tạm dừng; cúp máy thì xử lý đúng như mô tả trong 01 |
| 8 | Cắm tai nghe rồi rút ra | Tạm dừng khi rút |
| 9 | Phát Binaural Alpha bằng loa ngoài, rồi bằng tai nghe | Loa ngoài có nhắc cần tai nghe; tai nghe nghe rõ hai bên khác nhau |
| 10 | Thêm 8 lớp bất kỳ, phát 30 phút | Không rè, không đứt; lớp thứ 9 bị chặn kèm thông báo |
| 11 | Tab Tần số, kéo các dải khi đang phát | Nghe thay đổi ngay, không rè, không giật âm lượng |
| 12 | Thiền 10 phút, chuông giữa mỗi 5 phút, khóa máy | Chuông đầu, giữa, cuối đúng giờ |
| 13 | Bài thở 4-7-8 trong 3 phút | Hình động, âm báo, rung khớp từng pha |
| 14 | Pomodoro bật "Phiên thử nhanh" (bản Debug) | Chuyển pha có chuông, đổi bộ âm nghỉ rồi trả lại mix |
| 15 | Nhập một file mp3 từ app Tệp | Phát được, chỗ nối vòng lặp không bụp |
| 16 | Lưu mix, vuốt tắt hẳn app, mở lại | Mix cuối và mix đã lưu còn nguyên |
| 17 | Sao lưu ra file, xóa dữ liệu, khôi phục | Mọi mix đã lưu trở lại |
| 18 | Phát qua đêm khi đang sạc, không hẹn giờ | Sáng vẫn phát, app không lỗi |
| 19 | Phát 1 giờ, màn hình tắt, không sạc | Ghi lại % pin hao (tham khảo; mong dưới 5% mỗi giờ) |
| 20 | Chế độ nguồn điện thấp | Vẫn phát bình thường |
| 21 | Màn hình ngủ | Nền đen, chữ đỏ cam mờ, nút tự ẩn, vuốt xuống thoát |
| 22 | Đổi sang giao diện sáng trong Cài đặt | Mọi màn đọc rõ |

## 7. Mẫu báo lỗi gửi lại cho Claude Code

```
Lỗi: <một dòng>
Bước: 1) ... 2) ... 3) ...
Mong đợi: ...
Thực tế: ...
Lúc nào: <giờ>, <đang khóa máy hay không, tai nghe hay loa>
Ảnh hoặc quay màn hình: <đính kèm nếu có>
```

Gửi nguyên văn cho Claude Code trong thư mục dự án; lead sẽ giao cho đúng agent chủ.
