# Noize · Đợt 6: góp ý nghe thử lần 2 của chủ nhân (14/12)

Chủ nhân nghe bản đợt 5 (main f084e94) và góp ý thêm. Lead đã làm phần hợp đồng trước khi chia nhóm (mục 2). Luật chung ở mục 4 áp cho mọi nhóm, giữ như đợt 5 (docs/11 mục 3) trừ chỗ ghi khác.

## 1. Góp ý (nguyên ý chủ nhân)

| # | Góp ý | Âm (id) | Ai làm |
|---|---|---|---|
| 1 | Mưa nhẹ nghe như mưa đá, chưa tự nhiên | rain_light | RAIN |
| 2 | Mưa sấm hơi ít sấm, thêm sấm, thêm chút thôi | thunder_distant | lead (catalog) + RAIN (kiểm) |
| 3 | Bỏ đài phun nước | fountain | lead + PRUNE |
| 4 | Bỏ sóng hồ, biển xa | lake_lapping, distant_surf | lead + PRUNE |
| 5 | Giọt nước trong hang chưa tự nhiên; kỳ vọng âm này tốt nhất có thể | cave_drips | CAVE |
| 6 | Thêm mưa tí tách, cơn mưa sắp tạnh, cảm giác lạnh lẽo | rain_ending (mới) | lead (catalog) + RAIN |
| N1 | Mix đã lưu vẫn vào trang chỉnh sửa như thường | tab Nghe, Đã lưu, khay trộn | UI |
| N2 | Các chuông lặp thường xuyên hơn chút; hết độ vang thì lặp tiếp | singing_bowl, temple_bell, gong | BELLS |

## 2. Lead đã làm (main, trước khi chia nhóm)

- `catalog.json`: bỏ `fountain`, `lake_lapping`, `distant_surf`; thêm `rain_ending` "Mưa sắp tạnh" (nhóm rain, biểu tượng `umbrella`, engine dự phòng `rain`/`light`, `intensity` 0,15, `distance` 0,4, âm lượng mặc định 0,55); `thunder_distant.params.interval` 60 → 45 s (khoảng 1,3 tiếng sấm/phút thay vì 1). Catalog còn 87 âm.
- `scenes.json`: bỏ cảnh `relax_lake` "Hồ yên" (dựng trên sóng hồ). Còn 36 cảnh.
- `recordings.json`: bỏ mục `sounds.distant_surf` (file `ocean-gentle`, `ocean-waves` vẫn dùng cho `ocean_waves`).
- Test DSP: bỏ các ca thử của ba âm đã bỏ. Code engine của chúng vẫn còn, nhóm PRUNE gỡ.
- Mix đã lưu, mix gần nhất hay bộ âm có id đã bỏ: app tự bỏ lớp đó và báo (R-F07-9, R-F08-10), không cần chuyển dữ liệu.

## 3. Hướng xử lý từng nhóm

### RAIN (`rain_light`, `rain_ending`, kiểm `thunder_distant`)

- **Mưa nhẹ** = mưa lâm râm hạt nhỏ, dày, đều, mềm. Cảm giác "mưa đá" đến từ tiếng hạt to, cứng, gần, rời rạc (bản `rain-porch-plants` đang làm nền ở mặc định `intensity` 0,3). Chọn bản thu mưa phùn/mưa nhỏ CC0 nghe xa vừa, không có cú gõ cứng gần mic, không gõ lên kim loại hay nhựa; ưu tiên mưa nhiệt đới hoặc mưa trên mái ngói, sân, cây nghe quen với người Việt. Thanh `intensity` đi từ lâm râm đến mưa vừa, `distance` vẫn đổi tiếng.
- **Mưa sắp tạnh** (âm mới) = mưa tí tách thưa dần, hơi lạnh. Gợi ý: nền mưa còn rất mỏng, cộng sự kiện giọt nước rơi từ mái hiên, lá, máng xối (tí tách, nhịp không đều), không khí ẩm lạnh (ít trầm ấm, gió nhẹ hơi lạnh, không gian thoáng); không sấm, không chim (chim làm cảm giác trời đã tạnh, ấm lên). Phải khác rõ `after_rain` "Giọt sau mưa" và khác `rain_light`. `intensity` = còn bao nhiêu mưa (từ gần tạnh đến mưa nhỏ), `distance` đổi tiếng. Lead đã thêm vào catalog; muốn đổi tham số mặc định, tên hay mô tả thì ghi đề xuất.
- **Sấm xa:** mặc định mới 45 s. Kiểm mức có cổng −20 ± 1,5 dBFS và tiếng sấm không dồn dập (khoảng cách tối thiểu giữa hai tiếng sấm, nếu engine có). Không đổi bản thu sấm.

### CAVE (`cave_drips`)

Chủ nhân muốn âm này "tốt nhất có thể". Hiện tại: chỉ có sự kiện cắt từ `cave-echo`, `cave-natural`, không có nền, vang bằng `wet`.
- Tìm bản thu hang thật CC0 tốt nhất có thể (nhiều nguồn, so sánh bằng số đo và nghe phổ): giọt rơi xuống vũng nước ("plink" có cao độ), giọt rơi lên đá ("tick"), vang tự nhiên của hang (đuôi dài, phản xạ sớm), tiếng nền hang rất nhỏ (không khí, nước chảy xa).
- Dựng: nền hang mỏng + kho giọt rời (nhiều giọt khác cao độ, khác độ xa), pan rộng, nhịp không đều nhưng tự nhiên (thỉnh thoảng hai ba giọt liền nhau, có khoảng lặng); không để giọt nào lặp dễ nhận ra trong 10 phút; không có tiếng click, nối mượt.
- Vang: ưu tiên vang thật có sẵn trong bản thu; có thể thêm `space` (HallReverb của đợt 5) ở mức vừa phải. `rate` và `space` phải đổi tiếng rõ.
- Mức −20 ± 1,5 dBFS RMS có cổng ở mặc định (đợt 5 chủ nhân chấp nhận thấp hơn ~9 dB; đợt này đưa về chuẩn nếu được mà không lộ nhiễu).
- Không sửa engine NoizeAudio; cần tính năng engine mới thì ghi đề xuất cho lead.

### BELLS (`singing_bowl`, `temple_bell`, `gong`)

- "Hết độ vang thì lặp lại tiếp": lần gõ sau đến khi tiếng ngân của lần trước gần tắt, không để quãng im lặng dài. Đo thời gian ngân thật của từng chuông ở mặc định (từ lúc gõ đến khi đuôi xuống khoảng −40 dB dưới đỉnh, hay chìm vào nền vang) và đặt khoảng gõ mặc định theo đó, có dao động nhỏ cho tự nhiên. Hiện tại: singing_bowl 18 s, temple_bell 40 s, gong 45 s.
- Cân nhắc làm khoảng gõ bám theo độ ngân (chuông trầm hơn, nhiều `space` hơn thì ngân lâu hơn); thanh "Khoảng gõ" vẫn có tác dụng.
- Không chồng hai tiếng gõ khi lần trước còn to (không dồn dập), giữ mức −20 ± 1,5 dBFS (gõ dày hơn thì RMS tăng: cân lại).
- Được sửa `catalog.json` chỉ ở `params.interval` của ba âm này và mục `engines.bell.params.interval` (min/max/default), ghi lại vào `docs/CONTRACT-CHANGES.md`. Được sửa `BellEngine`/`BellVoice` (NoizeDSP) và engine bản thu NoizeAudio (`Recording*.swift`) nếu cần lịch gõ mới; giữ mọi âm khác giống từng bit (fingerprint).

### UI (mix đã lưu vào trang chỉnh sửa)

Hiện trạng (còn sót từ đợt 3): tab Nghe mở `LayerSheetLocal` (chỉ âm lượng, tắt tiếng, bỏ lớp) thay vì `LayerSheet` đầy đủ (tham số, pan, cắt tần số, độ sống) như tab Âm thanh; khay trộn dùng `MixerSaveSheetLocal` thay vì `SaveMixSheet`; ở tab Đã lưu, "Sửa" chỉ đổi tên, biểu tượng, màu, không mở được các lớp; sửa xong một mix đã lưu thì chỉ ghi lại được qua menu giữ lâu "Cập nhật bằng mix hiện tại".
- Tab Nghe: lớp mở `LayerSheet(layerID:)` đầy đủ; xóa `LayerSheetLocal.swift`.
- Khay trộn: dùng `SaveMixSheet`; xóa `MixerSaveSheetLocal.swift`.
- Tab Đã lưu: vuốt/menu "Sửa" = nạp mix vào trang chỉnh sửa (tab Nghe, thấy các lớp, chỉnh được mọi thứ như mix thường); đổi tên, biểu tượng, màu thành mục riêng "Đổi tên".
- Khi mix đang chỉnh là mix đã lưu và đã có thay đổi (`sourceID` = `saved:<id>`, `isEdited`): tab Nghe có nút "Lưu thay đổi" (gọi `overwriteSaved`) và vẫn lưu được thành mix mới.
- Theo docs/02 mục 6.1, 6.3, 6.7; iOS 16; chuỗi tiếng Việt; VoiceOver. Không sửa `AppModel.swift`, `NoizeApp.swift` (hợp đồng): cần thì ghi đề xuất. Build bằng `xcodebuild` cho máy ảo (không bật máy ảo; lead nghe thử và kiểm trên máy ảo).

### PRUNE (gỡ code chết)

Gỡ code engine của ba âm đã bỏ: `FountainEngine.swift`, `LakeEngine.swift`, nhánh `fountain` trong `WaterEngine`, biến thể `lake`, `distant_surf` trong `WavesEngine`, phần chỉ chúng dùng trong `AlgoKit` (giữ phần `after_rain` dùng), mục trong `engines.water.variants` và `engines.waves.variants` của catalog (được phép sửa đúng hai danh sách đó), `WaterHissReport`, phần tài liệu trong `docs/04a`. Mọi âm còn lại phải giống từng bit trước và sau (fingerprint), không còn cảnh báo biên dịch mới.

## 4. Luật chung

Như docs/11 mục 3, với các điểm khác:
- **Ngân sách bản thu mới:** RAIN ≤ 12 MB, CAVE ≤ 10 MB, BELLS ≤ 4 MB, UI và PRUNE 0. File thay thế thì xóa file cũ (và dòng CREDITS) nếu không còn âm nào dùng.
- **Tiền tố tên file:** `rain-…`, `cave-…`, `bell-…`.
- **recordings.json:** chỉ sửa mục của âm nhóm mình. `RecordingAnalyzer.swift`, `CREDITS.md`: chỉ thêm khối của nhóm mình (lead gộp theo kiểu union).
- **Không đổi** `scenes.json`, `Contracts/`, `project.yml`, `Package.swift`; `catalog.json` chỉ đúng chỗ ghi ở mục 3.
- **Không đụng** `App/` (trừ nhóm UI).
- **Máy:** không xuất WAV, không chạy Debug full suite, không bật máy ảo. Test Release có `--filter`; cuối cùng chạy toàn gói Release một lần. Xong việc xóa `.build/`, `build/` trong worktree.
- **Báo cáo:** `docs/progress/noize-w6-<nhóm>.md` (mỗi âm: trước → sau, nguồn, số đo, điều chưa chắc cần chủ nhân nghe). Commit lên nhánh của mình (`wave6/<nhóm>`), lead merge. Commit message bằng tiếng Anh, không thêm dòng ghi công nào.

## 5. Nhóm và chủ sở hữu

| Nhóm | Nhánh / worktree | Âm / phạm vi | Model |
|---|---|---|---|
| RAIN | `wave6/rain` | rain_light, rain_ending, kiểm thunder_distant | Opus |
| CAVE | `wave6/cave` | cave_drips | Opus |
| BELLS | `wave6/bells` | singing_bowl, temple_bell, gong (lịch gõ) | Sonnet |
| UI | `wave6/ui` | tab Nghe, Đã lưu, khay trộn (mục 3 UI) | Sonnet |
| PRUNE | `wave6/prune` | gỡ code fountain, lake_lapping, distant_surf | Sonnet |
| lead | `main` | catalog, scenes, merge, nghe thử trên máy ảo | |
