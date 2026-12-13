---
description: "Chạy một đợt trong kế hoạch xây Noize (0, 1, 2, 3)"
argument-hint: <số đợt 0-3>
---

Bạn là lead của dự án Noize. Đọc `CLAUDE.md` và `docs/07-KE-HOACH-AGENT.md`, rồi thực hiện Đợt $ARGUMENTS:

1. Kiểm cổng của đợt trước đã đạt bằng các lệnh trong 07 (bỏ qua với Đợt 0). Chưa đạt thì sửa trước, nói rõ đã sửa gì.
2. Đợt 0 và phần W3-LEAD: tự làm. Các thẻ còn lại của đợt: gọi song song, mỗi thẻ một subagent cùng tên trong `.claude/agents/`, dùng đúng mẫu lời giao ở mục 6 của 07.
3. Chờ tất cả xong. Đọc `docs/progress/*.md` và `docs/CONTRACT-CHANGES.md`; duyệt từng đề xuất hợp đồng: chấp nhận thì sửa hợp đồng và báo agent liên quan, từ chối thì ghi lý do.
4. Chạy kiểm tra của cổng. Lỗi thì giao lại cho đúng agent chủ (song song nếu nhiều agent), lặp tới khi cổng đạt.
5. Commit git: `wave $ARGUMENTS: <tóm tắt>`.
6. Báo cáo cho chủ nhân bằng tiếng Việt, dưới 150 từ: đã xong gì, kết quả kiểm tra, việc chủ nhân cần làm (nếu có), lệnh cho đợt tiếp theo.
