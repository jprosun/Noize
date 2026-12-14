# Noize · Quyết định đã chốt

Chốt ngày 13/12/2026. Mọi agent làm theo file này. Muốn đổi một quyết định thì ghi đề xuất vào `docs/CONTRACT-CHANGES.md` để lead duyệt, không tự đổi.

## Quyết định

| # | Chủ đề | Quyết định | Vì sao |
|---|---|---|---|
| D1 | Nền tảng | App iOS gốc: Swift 5.9 trở lên, SwiftUI, AVAudioEngine | Chủ nhân có Mac; phát nền khi khóa máy chắc chắn; web app trên iOS 16.2 bị hạn chế |
| D2 | iOS tối thiểu | iOS 16.0 (máy chủ nhân đang chạy iOS 16.2) | Cấm API chỉ có từ iOS 17; danh sách cấm trong `CLAUDE.md` |
| D3 | Cài đặt | Chạy từ Xcode, cài qua cáp, Apple ID miễn phí, chỉ dùng cá nhân | Không App Store, không TestFlight, không đưa lên mạng; cứ 7 ngày bấm Run lại một lần |
| D4 | Tên | Noize; bundle id dạng `com.<ten>.noize` | Chủ nhân chọn |
| D5 | Nguồn âm | 89 âm tạo bằng thuật toán theo thời gian thực; app không kèm file âm nào | Không vướng bản quyền, không lặp vòng, chỉnh Hz tận gốc, app nhẹ |
| D6 | Âm thu thật | Tính năng "Nhập âm của bạn": thêm file mp3, m4a, wav, aiff, caf từ app Tệp | Thêm âm thật không giới hạn |
| D7 | Trộn | Tối đa 8 lớp cùng lúc; mỗi lớp có âm lượng, pan, cắt tần, độ "sống" và tham số riêng | Kết hợp nhiều loại âm |
| D8 | Tần số | EQ tổng 10 dải, cắt trầm, cắt chói, độ nghiêng; âm đơn tần, binaural, isochronic, Solfeggio | Điểm khác biệt của app |
| D9 | Mục đích dùng | Tập trung, giảm căng thẳng, thiền, ngủ; thêm che ồn và ru bé | Theo nhu cầu chủ nhân |
| D10 | Phiên | Hẹn giờ ngủ, Pomodoro, Thiền có chuông, Bài thở | Mỗi mục đích có công cụ riêng |
| D11 | Giao diện | Tối mặc định theo hướng "Đêm yên" (xem `design/`), có giao diện sáng, 5 tab | Đã duyệt hướng |
| D12 | Dữ liệu | JSON cục bộ trong Application Support; không tài khoản, không mạng, không analytics | Chạy local |
| D13 | Thư viện ngoài | Không dùng thư viện bên thứ ba | Build ổn định, agent ít lỗi |
| D14 | Cách dựng dự án | XcodeGen (`project.yml`) cộng Swift Package nội bộ `NoizeKit` | Nhiều agent làm song song mà không sửa chung `.xcodeproj`; DSP test nhanh bằng `swift test` trên Mac |
| D15 | Ngôn ngữ | Giao diện tiếng Việt; code, tên biến, commit tiếng Anh | |

## Phạm vi theo phiên bản

| ID | Tính năng | Bản |
|---|---|---|
| F01 | Phát, dừng, âm lượng tổng, to dần khi bắt đầu | 1 |
| F02 | Thư viện 87 âm trong 10 nhóm, tìm kiếm, nghe thử | 1 |
| F03 | Trộn tối đa 8 lớp | 1 |
| F04 | Chỉnh riêng từng lớp: cắt trầm, cắt chói, pan, độ "sống", tham số riêng của âm | 1 |
| F05 | Tần số tổng: chế độ Đơn giản (màu âm, cắt chói) và Nâng cao (10 dải, cắt trầm, cắt chói) | 1 |
| F06 | Âm tần số: đơn tần, binaural, isochronic, Solfeggio | 1 |
| F07 | 37 bộ âm có sẵn theo mục đích | 1 |
| F08 | Mix đã lưu, tự nhớ mix cuối | 1 |
| F09 | Hẹn giờ ngủ có nhỏ dần | 1 |
| F10 | Pomodoro | 1 |
| F11 | Thiền: đếm giờ, chuông đầu, chuông giữa, chuông cuối | 1 |
| F12 | Bài thở có hình động, âm báo, rung | 1 |
| F13 | Màn hình ngủ | 1 |
| F14 | Phát nền, màn hình khóa, xử lý cuộc gọi và rút tai nghe | 1 |
| F15 | Nhập âm của bạn | 1 |
| F16 | Cài đặt | 1 |
| F17 | Lần đầu mở | 1 |
| F18 | Sao lưu và khôi phục bằng file JSON | 1 |
| F19 | An toàn: giới hạn âm lượng, cảnh báo, ghi chú sức khỏe | 1 |
| F20 | Dò tần số ù tai và bộ lọc khoét | 2 |
| F21 | Báo thức nhẹ buổi sáng | 2 |
| F22 | Phím tắt Siri bằng App Intents | 2 |
| F23 | Live Activity và widget màn hình khóa | 2 |
| F24 | Hiệu chỉnh theo tai | 2 |
| F25 | Thống kê phút tập trung, phút thiền | 2 |

Bản 1 phải chạy ổn trên iPhone của chủ nhân trước khi bắt đầu Bản 2.
