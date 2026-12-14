# Noize — hướng dẫn cho Claude Code

Noize là app iOS gốc phát tiếng ồn màu và âm thiên nhiên (**bản thu thật CC0** cho âm có bản thu, **thuật toán theo thời gian thực** cho phần còn lại), chỉnh tần số (Hz) chi tiết, trộn tối đa 8 lớp, có hẹn giờ ngủ, Pomodoro, thiền có chuông và bài thở. App chỉ dùng cá nhân: build từ Xcode, cài thẳng lên iPhone của chủ nhân (iOS 16.2), không App Store, không mạng.

## Bắt đầu

- Phiên chính là **lead**. Làm theo đợt: `/noize-dot 0`, rồi `1`, `2`, `3`. Chi tiết: `docs/07-KE-HOACH-AGENT.md`.
- Mọi quyết định đã chốt nằm ở `docs/00-QUYET-DINH.md`. Không tự đổi; muốn đổi thì ghi `docs/CONTRACT-CHANGES.md`.
- Chủ nhân giao tiếp bằng tiếng Việt. Báo cáo cho chủ nhân ngắn gọn, bằng tiếng Việt.

## Bản đồ tài liệu

| File | Nội dung | Ai đọc chính |
|---|---|---|
| `docs/00-QUYET-DINH.md` | Quyết định D1–D15, phạm vi F01–F25 | Tất cả |
| `docs/01-NGHIEP-VU.md` | Nghiệp vụ, quy tắc, trường hợp biên, tiêu chí nghiệm thu AC | core, UI, engine, qa, lead |
| `docs/02-GIAO-DIEN.md` | Token, component, từng màn hình, AC-UI | 4 agent UI, qa |
| `docs/03-AM-THANH.md` | Bộ máy AVAudioEngine, session, hẹn giờ, chuông | engine, dsp |
| `docs/04-DSP-NEN-TANG.md` | API DSP bắt buộc, thuật toán primitive, hiệu chỉnh độ to | dsp, 3 agent âm, qa |
| `docs/04a-AM-THIEN-NHIEN.md` | Công thức 9 engine thiên nhiên | noize-sound-nature |
| `docs/04b-AM-SINH-VAT-VA-MAY.md` | Công thức 12 engine sinh vật, máy móc, phố | noize-sound-life |
| `docs/04c-AM-THIEN-VA-NHAC.md` | Công thức 5 engine thiền, nhạc, tần số và BellVoice | noize-sound-tonal |
| `docs/05-DU-LIEU.md` | Model, file JSON, kiểm catalog, giới hạn | core, lead |
| `docs/06-KIEN-TRUC.md` | Module, thư mục và chủ sở hữu, luồng, đồ thị âm, lệnh build | Tất cả |
| `docs/07-KE-HOACH-AGENT.md` | Đội agent, đợt, thẻ việc, luật phối hợp | lead, tất cả |
| `docs/08-KIEM-THU.md` | Chiến lược test, nghe thử, checklist trên iPhone | qa, lead |
| `docs/10-BAN-THU.md` | Bản thu đóng gói, `recordings.json`, engine bản thu, ánh xạ tham số | engine, noize-sound-recorded, qa, lead |
| `docs/11-GOP-Y-DOT-5.md` | Góp ý nghe thử của chủ nhân, 5 nhóm sửa, luật chung đợt 5 | 5 nhóm đợt 5, lead |
| `docs/12-GOP-Y-DOT-6.md` | Góp ý nghe thử lần 2, nhóm RAIN, CAVE, BELLS, UI, PRUNE, luật đợt 6 | 5 nhóm đợt 6, lead |
| `docs/09-CAI-LEN-IPHONE.md` | Cài lên iPhone iOS 16.2 bằng Apple ID miễn phí | lead, chủ nhân |
| `design/` | Mockup hướng giao diện, icon gốc | UI |

## Ràng buộc cứng

1. **iOS tối thiểu 16.0.** Cấm API chỉ có từ iOS 17: `@Observable`, SwiftData, `.sensoryFeedback`, `ContentUnavailableView`, `.symbolEffect`, `.scrollTargetBehavior`, `.containerRelativeFrame`, `.scrollPosition(id:)`, `.inspector`, `onChange(of:initial:_:)` hai tham số, macro `#Preview`, TipKit, widget tương tác. Dùng `ObservableObject` + `@Published`, `NavigationStack`, `PreviewProvider`.
2. **Không thư viện bên thứ ba.** Không gọi mạng, không analytics, không tài khoản.
3. **File âm chỉ ở một chỗ.** Bản thu đóng gói (CC0) chỉ nằm trong `Packages/NoizeKit/Sources/NoizeAudio/Resources/Recordings/`, khai báo trong `recordings.json` và ghi nguồn trong `CREDITS.md` cùng thư mục. Âm có bản thu phát từ bản thu, giữ nguyên id và thanh chỉnh; âm còn lại tạo bằng thuật toán trong `NoizeDSP`. Xem `docs/10-BAN-THU.md`.
4. **Luật thời gian thực** trong mọi đường render: xem `docs/06-KIEN-TRUC.md`.
5. **Sở hữu file và hợp đồng:** xem `docs/07-KE-HOACH-AGENT.md` mục 5. Hợp đồng gồm mọi thư mục `Contracts/`, `Packages/NoizeKit/Sources/NoizeCore/Resources/`, `App/AppModel.swift`, `App/NoizeApp.swift`, `project.yml`, `Package.swift`.
6. **Ngôn ngữ:** chuỗi hiện cho người dùng là tiếng Việt có dấu; code, tên biến, commit, log tiếng Anh.
7. **Nói thật về hiệu quả sức khỏe:** binaural, isochronic, Solfeggio, âm cho ù tai chỉ mô tả trung lập; không hứa chữa bệnh.

## Lệnh

```bash
brew install xcodegen                                   # một lần
xcodegen generate                                       # chỉ lead
tools/swift-test.sh <agent> --filter <Target>Tests             # = swift test --scratch-path .build/<agent> + cờ plugin Swift Testing
tools/swift-test.sh <agent>-release -c release --filter Benchmark
swift build --package-path Packages/NoizeKit --scratch-path .build/<agent>   # chỉ biên dịch
xcrun simctl list devices available
xcodebuild -project Noize.xcodeproj -scheme Noize \
  -destination 'platform=iOS Simulator,name=iPhone 15 Pro' \
  -derivedDataPath build/<agent> build
NOIZE_AUDITIONS=1 tools/swift-test.sh <agent> --filter testExportAuditions   # xuất file nghe thử
```

Tên máy ảo có thể khác tùy bản Xcode; chọn tên có trong `xcrun simctl list devices available`.

Luôn chạy test qua `tools/swift-test.sh` thay vì gọi thẳng `swift test`: trên Command Line Tools, macro của Swift Testing đôi khi không nạp được ở lần build tăng dần, script thêm cờ nạp plugin. Các lệnh `xcodebuild`, `xcrun simctl` cần Xcode đầy đủ; nếu `xcodebuild -version` báo lỗi mà có `/Applications/Xcode.app` thì thêm `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` trước lệnh.

## Quy ước code

- `struct` cho model và primitive; `final class` cho đối tượng có định danh; access control chặt (`private` mặc định).
- Không force unwrap trong code app (được dùng trong test).
- Log bằng `Logger(subsystem: "noize", category: "<module>")`; tuyệt đối không log trong render.
- Một kiểu chính mỗi file, tên file trùng tên kiểu.
- Kiểu public trong NoizeKit có chú thích tài liệu một hai câu.
- Không để cảnh báo biên dịch mới.
- Test trong NoizeKit viết bằng **Swift Testing** (`import Testing`, `@Suite struct`, `@Test func testXxx()`, `#expect`, `try #require`), KHÔNG dùng XCTest: máy chưa có Xcode nên chỉ có Swift Testing. Tên test mô tả hành vi, ví dụ `testPinkNoiseSlopeIsMinus3dBPerOctave`. Benchmark đo bằng `ContinuousClock`, đặt trong `@Suite(.serialized)`, tên có chữ `Benchmark`. UI test (XCUITest) vẫn là XCTest vì chạy trong Xcode.

## Định nghĩa xong của Bản 1

Mọi tiêu chí AC mức Bản 1 trong `docs/01-NGHIEP-VU.md` và AC-UI trong `docs/02-GIAO-DIEN.md` đạt trên máy ảo; checklist thiết bị trong `docs/08-KIEM-THU.md` mục 6 đạt trên iPhone của chủ nhân.
