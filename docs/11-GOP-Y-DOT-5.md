# Noize · Đợt 5: sửa theo góp ý nghe thử của chủ nhân (14/12)

Chủ nhân nghe bản có bản thu (main d20d2a3 trở đi) và thấy nhiều âm chưa tự nhiên. Đợt này sửa đúng các điểm dưới, chia 5 nhóm. Luật chung ở mục 3 áp cho mọi nhóm.

## 1. Góp ý (nguyên ý chủ nhân)

| # | Góp ý | Âm (id) | Nhóm |
|---|---|---|---|
| 1 | Toàn bộ âm "Đêm và sinh vật" chưa tự nhiên | crickets, cicadas, night_insects, frogs, birds_morning, birds_forest, owl, cat_purr | NIGHT |
| 2 | Quạt bàn nghe chẳng khác gì gió | fan | HOME |
| 3 | Gió nhẹ mà tiếng mạnh như gió mạnh | wind_soft | HOME |
| 4 | Máy lạnh quá mạnh | ac | HOME |
| 5 | Máy giặt chưa đạt | washer | HOME |
| 6 | Đồng hồ tích tắc không ra tiếng đồng hồ | clock | HOME |
| 7 | Gõ phím cần tiếng thật, dài, không lặp | typing | HOME |
| 8 | Xe chạy đêm: không gian rộng hơn, xe qua lại thưa chứ không liên tục | car_ride | TRAVEL |
| 9 | Toàn bộ "Đi đường và phố" chưa đạt | airplane, car_ride, spaceship, train, city_distant, highway, cafe, library, crowd | TRAVEL |
| 10 | Chuông xoay nghe khó chịu | singing_bowl | BELLS |
| 11 | Mọi chuông cần thêm không gian: càng rộng càng thoải mái | singing_bowl, temple_bell, gong, wind_chimes, bamboo_chimes, chuông của phiên thiền/Pomodoro (BellVoice) | BELLS |
| 12 | Âm nước không rõ tiếng nước, bị tiếng xì xào át | stream, waterfall, fountain, ocean_waves, lake_lapping, distant_surf, cave_drips, after_rain, underwater, aquarium | WATER |

Chủ nhân đã chọn giữ bản thu cho `cave_drips` (mức thấp hơn ~9 dB là chấp nhận).

## 2. Hướng xử lý

- **Ưu tiên bản thu thật CC0** cho âm đời thực (đồ gia dụng, đường phố, quán, sinh vật, nước). Thuật toán chỉ giữ khi không có bản thu CC0 đủ tốt, hoặc âm không có thật (spaceship), hoặc làm lớp phụ để thanh chỉnh còn tác dụng.
- **Mọi thanh chỉnh hiện có vẫn phải làm đổi tiếng** (docs/10 §6), id và tham số trong catalog giữ nguyên.
- **"Xì xào"** = dải nhiễu rộng trên ~4 kHz lấn tiếng nước có cao độ (bọt, róc rách, vỗ). Sửa bằng: chọn bản thu gần nguồn nước, cắt bỏ đoạn nhiều nhiễu (`exclude`), lowpass/tilt mặc định, giảm lớp nhiễu nền trong engine thuật toán, tăng phần bọt/va chạm.
- **Không gian cho chuông**: vang dài, stereo rộng, đuôi vang mượt; không làm đục đòn đánh. Chuông khó chịu thường do: lệch cao độ giữa các lần đánh (biến thiên tốc độ ±3% của oneshot làm lệch ~50 cent), dải 2–5 kHz chói, đánh dồn dập, hai chuông chồng lệch tông.

## 3. Luật chung cho mọi nhóm

1. **Chỉ CC0.** Nguồn: freesound.org (lọc `license:"Creative Commons 0"`, kiểm lại dòng giấy phép trên trang từng âm), hoặc kho GitHub ghi rõ CC0. Không dùng nguồn không rõ giấy phép (Facebook, YouTube, Pixabay, kho "royalty free" có điều khoản riêng): repo GitHub của chủ nhân đang public.
2. **Tải về an toàn.** Bản preview HQ của Freesound (`cdn.freesound.org/previews/.../*-hq.mp3`) tải được không cần đăng nhập. Tải vào thư mục tạm riêng của session, kiểm bằng `afinfo` (định dạng, độ dài, kênh), nghe số đo bằng công cụ phân tích, rồi mới chép vào thư mục data. Không chạy file tải về.
3. **Thư mục data duy nhất:** `Packages/NoizeKit/Sources/NoizeAudio/Resources/Recordings/`. Tên file mới có tiền tố nhóm: `home-…`, `travel-…`, `night-…`, `water-…`, `bell-…` (chữ thường, gạch nối, `.mp3`). Ghi nguồn từng file vào `CREDITS.md` (URL trang Freesound, tác giả, CC0).
4. **Ngân sách dung lượng bản thu mới:** HOME ≤ 22 MB, TRAVEL ≤ 20 MB, NIGHT ≤ 12 MB, WATER ≤ 12 MB, BELLS ≤ 8 MB. Bản thu 30–180 s là đủ vì engine cắt đoạn và ghép ngẫu nhiên. Bản thu thay thế bản cũ thì xóa file cũ (và dòng CREDITS) nếu không còn âm nào dùng.
5. **recordings.json:** chỉ sửa mục `sounds` của âm thuộc nhóm mình và mục `recordings` của file mình thêm hoặc file chỉ nhóm mình dùng. Lead ghép các nhóm bằng script (gộp theo khóa).
6. **Không đổi** `catalog.json`, `scenes.json`, các thư mục `Contracts/`, `project.yml`, `Package.swift`. Cần đổi thì ghi đề xuất vào `docs/CONTRACT-CHANGES.md`.
7. **Engine NoizeAudio** (Recording*.swift): chỉ nhóm BELLS được sửa. Nhóm khác cần tính năng mới của engine thì ghi đề xuất cho lead.
8. **Engine thuật toán NoizeDSP:** chỉ sửa engine của âm thuộc nhóm mình. Sửa primitive dùng chung thì phải giữ đầu ra của mọi âm ngoài nhóm giống từng bit (chạy golden test). Golden/test của âm trong nhóm được cập nhật có lý do.
9. **Kiểm tra** (docs/10 §4, §6): mức −20 ± 1,5 dBFS ở tham số mặc định (âm thưa dùng RMS có cổng), đỉnh ≤ −1 dBFS, mọi thanh chỉnh đổi tiếng, không lặp 10 phút, chỗ nối mượt, benchmark 8 lớp < 0,8 s. Dùng `scripts/audit-recordings.sh`, `scripts/analyze-recordings.sh` và test sẵn có.
10. **Máy:** không xuất WAV nghe thử, không chạy Debug full suite, không bật máy ảo (lead lo nghe thử trên 1 máy ảo duy nhất). Test Release có `--filter`; cuối cùng chạy toàn gói Release một lần. Xong việc xóa `.build/` và `build/` trong worktree của mình.
11. **Báo cáo:** ghi `docs/progress/noize-w5-<nhóm>.md` (mỗi âm: trước → sau, nguồn, số đo, điều chưa chắc cần chủ nhân nghe). Commit lên nhánh của mình, lead merge.

## 4. Nhóm và chủ sở hữu

| Nhóm | Nhánh / worktree | Âm | Model |
|---|---|---|---|
| HOME | `wave5/home` | fan, ac, washer, clock, typing, wind_soft; thêm ceiling_fan, fridge, vacuum, hair_dryer (chủ nhân quyết chuyển cả nhóm Trong nhà sang bản thu) | Sonnet |
| TRAVEL | `wave5/travel` | airplane, car_ride, spaceship, train, city_distant, highway, cafe, library, crowd | Sonnet |
| NIGHT | `wave5/night` | crickets, cicadas, night_insects, frogs, birds_morning, birds_forest, owl, cat_purr | Sonnet |
| WATER | `wave5/water` | stream, waterfall, fountain, ocean_waves, lake_lapping, distant_surf, cave_drips, after_rain, underwater, aquarium | Opus |
| BELLS | `wave5/bells` | singing_bowl, temple_bell, gong, wind_chimes, bamboo_chimes, BellVoice | Opus |
