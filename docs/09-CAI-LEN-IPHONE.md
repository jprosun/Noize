# Noize · Cài lên iPhone (iOS 16.2, Apple ID miễn phí)

Cách này cài app thẳng từ Mac lên iPhone của bạn, không qua App Store, không đưa lên mạng. Với Apple ID miễn phí, app chạy được 7 ngày; hết hạn thì cắm máy và bấm Run lại, dữ liệu trong app vẫn còn.

## Cần chuẩn bị

- Mac có Xcode 15 trở lên, đã chạy xong Đợt 3 (Claude Code báo cổng 3 đạt).
- iPhone đang chạy iOS 16.2, cáp USB nối với Mac.
- Apple ID (miễn phí là đủ).

## Các bước

1. **Mã định danh app** đã đặt sẵn là `com.jprosun.noize`. Chỉ khi Xcode báo "Failed to register bundle identifier" mới cần đổi: mở `project.yml`, đổi `com.jprosun` thành tên khác (chữ thường không dấu), rồi chạy `xcodegen generate` trong thư mục dự án. Clone mới từ GitHub cũng phải chạy `xcodegen generate` một lần để tạo `Noize.xcodeproj`.
2. **Mở project.** Mở `Noize.xcodeproj` bằng Xcode.
3. **Thêm Apple ID vào Xcode.** Xcode → Settings → Accounts → nút + → Apple ID → đăng nhập.
4. **Ký app.** Chọn project Noize ở cột trái → target **Noize** → tab **Signing & Capabilities** → bật "Automatically manage signing" → Team: chọn tên bạn kèm "(Personal Team)".
5. **Nối iPhone.** Cắm cáp, mở khóa iPhone, bấm **Tin cậy** khi máy hỏi và nhập mật mã.
6. **Bật Chế độ nhà phát triển trên iPhone** (bắt buộc từ iOS 16). Cài đặt → Quyền riêng tư & Bảo mật → kéo xuống cuối → Chế độ nhà phát triển → bật → iPhone khởi động lại → bấm **Bật** khi được hỏi. Nếu chưa thấy mục này, làm bước 7 một lần rồi quay lại.
7. **Chạy.** Trên thanh trên cùng của Xcode, chọn iPhone của bạn làm nơi chạy → bấm nút Run (▶) hoặc ⌘R. Lần đầu Xcode cần vài phút để chuẩn bị máy.
8. **Tin cậy nhà phát triển trên iPhone.** Lần đầu mở app, iPhone có thể báo "Nhà phát triển không được tin cậy". Vào Cài đặt → Cài đặt chung → Quản lý VPN & thiết bị → chọn Apple ID của bạn → **Tin cậy**. Mở lại Noize.

Muốn app chạy mượt như bản thật (không gắn Xcode): Xcode → Product → Scheme → Edit Scheme → Run → Build Configuration chọn **Release**, rồi Run lại.

## Mỗi 7 ngày

Khi Noize không mở được nữa: cắm iPhone vào Mac, mở Xcode, bấm Run. Mọi mix và cài đặt vẫn giữ nguyên.

Sau lần cắm cáp đầu tiên, có thể chạy không dây: Xcode → Window → Devices and Simulators → chọn iPhone → tích "Connect via network" (Mac và iPhone cùng Wi-Fi).

## Gặp lỗi

| Thông báo hoặc hiện tượng | Cách xử lý |
|---|---|
| "Failed to register bundle identifier" hoặc "No profiles for…" | Mã định danh đã có người dùng; đổi `com.jprosun.noize` thành tên khác ở bước 1 |
| "Developer Mode disabled" | Làm bước 6 |
| "Untrusted Developer" | Làm bước 8 |
| "iPhone is not available" hoặc "Device is locked" | Mở khóa iPhone, giữ màn hình sáng, cắm lại cáp, bấm Tin cậy |
| Xcode báo không hỗ trợ phiên bản iOS của máy | Cập nhật iPhone: Cài đặt → Cài đặt chung → Cập nhật phần mềm, hoặc dùng bản Xcode cũ hơn còn hỗ trợ iOS 16 |
| "Maximum number of apps for free development profiles" | Apple ID miễn phí chỉ cho 3 app tự cài cùng lúc; xóa bớt app tự cài khác |
| App tự thoát ngay khi mở sau 7 ngày | Hết hạn ký miễn phí; bấm Run lại |
| Không có tiếng khi gạt nút im lặng | Báo lỗi cho Claude Code theo mẫu trong `docs/08-KIEM-THU.md` mục 7 (app phải phát được cả khi im lặng) |

## Muốn dùng lâu không phải cài lại

Đăng ký Apple Developer Program (khoảng 99 USD mỗi năm, kiểm giá hiện tại trên trang của Apple). Khi đó app ký được một năm, và mở được các tính năng Bản 2 cần gói trả phí như widget và Live Activity.
