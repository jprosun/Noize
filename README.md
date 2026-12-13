# Noize · Gói bàn giao cho Claude Code

Gói này chứa toàn bộ đặc tả, khung code và đội agent để Claude Code xây app **Noize** trên máy Mac của bạn rồi cài lên iPhone.

## Noize là gì

- App iOS gốc (SwiftUI) phát tiếng ồn màu và âm thiên nhiên, dùng để tập trung, giảm căng thẳng, thiền và ngủ.
- **89 âm** trong 10 nhóm, tạo bằng thuật toán ngay trong app: không cần mạng, không lặp vòng, không vướng bản quyền. Muốn âm thu thật thì dùng tính năng **Nhập âm của bạn** trong app.
- Trộn tối đa **8 lớp**, chỉnh Hz: EQ 10 dải, cắt trầm, cắt chói, âm đơn tần chính xác từng Hz, binaural, isochronic.
- **37 bộ âm có sẵn**, hẹn giờ ngủ, Pomodoro, thiền có chuông, bài thở, màn hình ngủ, phát khi khóa máy.
- Chạy được trên iOS 16 trở lên; dữ liệu chỉ nằm trên máy.

## Bạn cần

- Máy Mac có **Xcode 15 trở lên** (tải từ App Store) và **Homebrew**.
- **Claude Code** đã cài và đăng nhập.
- iPhone và cáp nối với Mac; một Apple ID (miễn phí là đủ).

## Cách dùng

1. Giải nén, đặt thư mục `Noize` ở chỗ bạn muốn, ví dụ `~/Projects/Noize`.
2. Mở Terminal trong thư mục đó, chạy:
   ```bash
   brew install xcodegen
   claude
   ```
3. Trong Claude Code, gõ lần lượt, đợi mỗi đợt xong và báo cáo rồi mới gõ đợt sau:
   ```
   /noize-dot 0
   /noize-dot 1
   /noize-dot 2
   /noize-dot 3
   ```
   Đợt 1 có 4 agent làm song song, đợt 2 có 7 agent. Chạy nhiều agent cùng lúc tốn nhiều lượt dùng của gói Claude; nếu hết lượt giữa chừng, đợi rồi gõ lại đúng đợt đó, lead sẽ tiếp tục từ chỗ dở.
4. Sau đợt 3, làm theo `docs/09-CAI-LEN-IPHONE.md` để cài lên iPhone, rồi thử theo `docs/08-KIEM-THU.md` mục 6.

Nếu không dùng được lệnh `/noize-dot`, gõ thẳng: "Đọc CLAUDE.md và docs/07-KE-HOACH-AGENT.md, rồi làm Đợt 0."

## Trong gói có gì

```
Noize/
├── README.md                  bạn đang đọc
├── CLAUDE.md                  luật dự án cho Claude Code
├── project.yml                cấu hình tạo project Xcode (XcodeGen)
├── .claude/agents/            11 agent: dsp, core, engine, ui-system, 3 agent âm, 3 agent màn hình, qa
├── .claude/commands/          lệnh /noize-dot
├── App/                       app SwiftUI: AppModel (cầu nối), khung chờ
├── Packages/NoizeKit/         thư viện nội bộ: NoizeDSP (tạo âm), NoizeCore (dữ liệu, phiên), NoizeAudio (phát)
│   └── .../Resources/         catalog.json (89 âm), scenes.json (37 bộ âm)
├── docs/                      00 quyết định … 09 cài lên iPhone
└── design/                    mockup hướng giao diện, icon gốc
```

## Lưu ý

- Các file code "hợp đồng" trong gói được soạn khi chưa có Xcode để biên dịch thử. Đợt 0, lead sẽ biên dịch và sửa lỗi cú pháp nếu có.
- Âm tạo bằng thuật toán nghe giống thật ở mức tốt cho nền (mưa, sóng, gió, quạt...), còn chim và tiếng người là mô phỏng. Sau khi có app, bạn nghe thử và góp ý từng âm; agent âm sẽ chỉnh công thức.
- Với Apple ID miễn phí, app hết hạn sau 7 ngày: cắm máy và bấm Run lại trong Xcode, dữ liệu vẫn giữ.
