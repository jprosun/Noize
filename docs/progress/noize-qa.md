# noize-qa (W3-QA)

Nhánh `wave3/noize-qa`. Chưa commit. Chỉ sửa `scripts/`, `UITests/`, `Packages/NoizeKit/Tests/NoizeToolsTests/`, `docs/QA-REPORT.md`, file này.

## 1. Hiệu chỉnh độ to (xong)

### Đã làm
- `scripts/calibrate-loudness.sh`: chạy test `NoizeToolsTests.CalibrationReport` (Release, qua `tools/swift-test.sh`). Mỗi âm render ở tham số mặc định, seed `fnv1a64(id)`, 48 kHz, 30 s (180 s cho `thunder_distant`, `cave_drips`, `after_rain`, `owl`, `singing_bowl`, `temple_bell`, `gong`), đo `Loudness.kWeightedDb`, đề xuất `gainDb = clamp(round((mục tiêu − L)·2)/2, −12, +12)`. Ghi `build/calibration/report.md`, `report.csv`, `catalog.calibrated.json` (chỉ thay `gainDb`, byte-for-byte còn lại). Không đụng `catalog.json`.
- `scripts/export-auditions.sh [--calibrated]`: ghi `build/auditions/<id>.wav` (30 s, stereo 16 bit, nhân `gainDb` của catalog hoặc của `catalog.calibrated.json` nếu có `--calibrated`) và `index.md`. Đã chạy: 89 file, 489 MB, không file nào có đỉnh vượt −1 dBFS sau gain đề xuất.
- `Packages/NoizeKit/Tests/NoizeToolsTests/`: `ToolsSupport.swift`, `CalibrationReport.swift`, `AuditionExport.swift`, `ToolsSupportTests.swift` (8 test luôn chạy: làm tròn và kẹp gain, mục tiêu theo nhóm, 7 âm thưa, bộ vá catalog thay đúng `gainDb` và hoàn nguyên đúng từng byte, 89 âm render ra số hữu hạn, header WAV).
- Lưu ý: catalog thật có **89 âm**, không phải 94 (AC-F02-1 cũng ghi 89). Đã đo cả 89.

### Lệnh và kết quả
| Lệnh | Kết quả |
|---|---|
| `tools/swift-test.sh noize-qa --filter NoizeToolsTests` | xanh (8 test chạy luôn + 2 test công cụ bị bỏ qua khi không có biến môi trường) |
| `scripts/calibrate-loudness.sh` | xanh, 89/89 âm, ~5 giây chạy (build Release lần đầu vài phút) |
| `scripts/export-auditions.sh --calibrated` | xanh, 89 file, ~11 giây |

### Quyết định tôi đã chọn (lead xem lại)
1. **Mục tiêu −26 chỉ cho nhóm `frequency` (engine `tone`, 16 âm)**, không cho cả 28 âm `isTonal`. Lý do: 04c chỉ đặt RMS −26 cho engine `tone`; chuông, chime, drone, pluck được dựng ở mức −20 RMS (đo được −19…−21), nên mục tiêu −26 buộc gain −8…−11 và gắn cờ |gain|>9. Cột "nếu −26" trong report cho 12 âm đó nếu lead muốn theo cách kia (trừ thêm ~6 dB).
2. **Kẹp theo đỉnh**: gain đề xuất bị giảm sao cho đỉnh sau gain ≤ 0,89 (5 âm: `clock` 12→1,5, `typing` 8,5→2, `heartbeat` 5→3,5, `cat_purr` 0,5→0, `womb` 1→0). Giá trị trong `catalog.calibrated.json` và bảng dưới là giá trị đã kẹp; giá trị theo công thức thuần có trong `report.md`. `clock` và `typing` là âm rất thưa: K-weighted L = −36,5 và −28,5, không thể đạt −20 mà không vỡ đỉnh; chủ nhân nên nghe lại hai âm này.
3. **Độ lệch tuyệt đối**: L (K-weighted, hai kênh cộng) cao hơn RMS dBFS khoảng 2,3 dB với âm phẳng và hơn nữa với âm sáng (trắng +6,1), nên theo công thức thuần gần như mọi âm liên tục cần gain âm: trung vị của 66 âm liên tục là **−2,5 dB**. Áp nguyên bảng thì cả catalog nhỏ đi ~2,5 dB so với hiện nay (tương đối giữa các âm mới là mục đích). Nếu lead không muốn đổi mức tổng, cộng +2,5 vào mọi dòng (kẹp lại theo cột đỉnh) hoặc bù ở `masterGainFull`.

### Đề xuất `gainDb` (73 âm lệch quá ±1 dB so với 0 hiện có; 16 âm đã trong ±1 dB)
Mục tiêu −20 dB (âm thường), −26 dB (nhóm Tần số). Cột "lệch" đánh x khi |gainDb đề xuất| > 1.

| id | mục tiêu | L | gainDb đề xuất | lệch >±1 | ghi chú |
|---|---:|---:|---:|:-:|---|
| white | -20 | -13.9 | -6 | x |  |
| pink | -20 | -17.3 | -2.5 | x |  |
| brown | -20 | -20.9 | 1 |  |  |
| grey | -20 | -18.4 | -1.5 | x |  |
| blue | -20 | -13.7 | -6.5 | x |  |
| violet | -20 | -13.6 | -6.5 | x |  |
| green | -20 | -17.4 | -2.5 | x |  |
| deep | -20 | -21.6 | 1.5 | x |  |
| soft | -20 | -19.4 | -0.5 |  |  |
| rain_light | -20 | -15.4 | -4.5 | x |  |
| rain_heavy | -20 | -14.6 | -5.5 | x |  |
| rain_tin_roof | -20 | -14.5 | -5.5 | x |  |
| rain_window | -20 | -14.1 | -6 | x |  |
| rain_leaves | -20 | -14.7 | -5.5 | x |  |
| rain_tent | -20 | -15.7 | -4.5 | x |  |
| thunder_distant | -20 | -19.4 | -0.5 |  | thưa(180s) |
| stream | -20 | -15.7 | -4.5 | x |  |
| waterfall | -20 | -17.0 | -3 | x |  |
| fountain | -20 | -14.5 | -5.5 | x |  |
| ocean_waves | -20 | -17.9 | -2 | x |  |
| lake_lapping | -20 | -20.1 | 0 |  |  |
| distant_surf | -20 | -21.1 | 1 |  |  |
| cave_drips | -20 | -16.5 | -3.5 | x | thưa(180s) |
| after_rain | -20 | -16.6 | -3.5 | x | thưa(180s) |
| underwater | -20 | -20.4 | 0.5 |  |  |
| aquarium | -20 | -15.9 | -4 | x |  |
| wind_soft | -20 | -18.9 | -1 |  |  |
| wind_strong | -20 | -20.6 | 0.5 |  |  |
| wind_forest | -20 | -15.9 | -4 | x |  |
| wind_mountain | -20 | -17.8 | -2 | x |  |
| campfire | -20 | -19.4 | -0.5 |  |  |
| fireplace | -20 | -19.2 | -1 |  |  |
| crickets | -20 | -13.5 | -6.5 | x |  |
| cicadas | -20 | -15.0 | -5 | x |  |
| night_insects | -20 | -13.2 | -7 | x |  |
| frogs | -20 | -17.1 | -3 | x |  |
| birds_morning | -20 | -15.0 | -5 | x |  |
| birds_forest | -20 | -16.4 | -3.5 | x |  |
| owl | -20 | -15.0 | -5 | x | thưa(180s) |
| cat_purr | -20 | -20.6 | 0 |  | đỉnh: kẹp 0.5→0 |
| fan | -20 | -15.9 | -4 | x |  |
| ceiling_fan | -20 | -15.8 | -4 | x |  |
| ac | -20 | -16.5 | -3.5 | x |  |
| fridge | -20 | -19.9 | 0 |  |  |
| vacuum | -20 | -14.4 | -5.5 | x |  |
| hair_dryer | -20 | -14.8 | -5 | x |  |
| washer | -20 | -17.6 | -2.5 | x |  |
| clock | -20 | -36.5 | 1.5 | x | |gain|>9; đỉnh: kẹp 12→1.5 |
| typing | -20 | -28.4 | 2 | x | đỉnh: kẹp 8.5→2 |
| airplane | -20 | -17.5 | -2.5 | x |  |
| car_ride | -20 | -18.4 | -1.5 | x |  |
| spaceship | -20 | -20.2 | 0.5 |  |  |
| train | -20 | -20.6 | 0.5 |  |  |
| city_distant | -20 | -24.1 | 4 | x |  |
| highway | -20 | -23.1 | 3 | x |  |
| cafe | -20 | -15.9 | -4 | x |  |
| library | -20 | -13.7 | -6.5 | x |  |
| crowd | -20 | -17.7 | -2.5 | x |  |
| singing_bowl | -20 | -16.0 | -4 | x | thưa(180s); nếu −26: -10 |
| temple_bell | -20 | -17.9 | -2 | x | thưa(180s); nếu −26: -8 |
| gong | -20 | -15.6 | -4.5 | x | thưa(180s); nếu −26: -10.5 |
| wind_chimes | -20 | -17.9 | -2 | x | nếu −26: -8 |
| bamboo_chimes | -20 | -17.1 | -3 | x | nếu −26: -9 |
| om_drone | -20 | -18.0 | -2 | x | nếu −26: -8 |
| warm_pad | -20 | -17.9 | -2 | x | nếu −26: -8 |
| space_pad | -20 | -15.0 | -5 | x | nếu −26: -11 |
| deep_drone | -20 | -21.7 | 1.5 | x | nếu −26: -4.5 |
| tanpura | -20 | -15.7 | -4.5 | x | nếu −26: -10.5 |
| kalimba | -20 | -16.9 | -3 | x | nếu −26: -9 |
| pure_tone | -26 | -23.7 | -2.5 | x |  |
| binaural_delta | -26 | -23.9 | -2 | x |  |
| binaural_theta | -26 | -23.9 | -2 | x |  |
| binaural_alpha | -26 | -23.9 | -2 | x |  |
| binaural_beta | -26 | -23.9 | -2 | x |  |
| binaural_gamma | -26 | -23.9 | -2 | x |  |
| isochronic_alpha | -26 | -23.9 | -2 | x |  |
| solfeggio_174 | -26 | -24.0 | -2 | x |  |
| solfeggio_285 | -26 | -23.8 | -2 | x |  |
| solfeggio_396 | -26 | -23.7 | -2.5 | x |  |
| solfeggio_417 | -26 | -23.7 | -2.5 | x |  |
| solfeggio_528 | -26 | -23.6 | -2.5 | x |  |
| solfeggio_639 | -26 | -23.5 | -2.5 | x |  |
| solfeggio_741 | -26 | -23.4 | -2.5 | x |  |
| solfeggio_852 | -26 | -23.3 | -2.5 | x |  |
| solfeggio_963 | -26 | -23.1 | -3 | x |  |
| shush | -20 | -12.8 | -7 | x |  |
| heartbeat | -20 | -25.0 | 3.5 | x | đỉnh: kẹp 5→3.5 |
| womb | -20 | -20.8 | 0 |  | đỉnh: kẹp 1→0 |
| music_box | -20 | -20.8 | 0.5 |  | nếu −26: -5.5 |


## 2. UI test khói (xong, 1 test chạy riêng pass; chưa chạy lại cả bộ sau lần sửa cuối)

- `UITests/NoizeUITests.swift` (7 test): `testAppLaunches`, `testTabBarHasFiveTabsAndSwitches`, `testSmokeFlow` (mở → thêm Nâu ở Âm thanh → phát → Tần số/Nâng cao kéo dải 125 Hz → hẹn giờ ngủ 15 phút → lưu mix → thấy ở Đã lưu), `testPlayOnEmptyMixShowsToast` (AC-F01-3), `testNinthLayerIsBlockedWithToast` (AC-F03-1, UI-5), `testSavedTabListsSavedMixes`, `testSearchFocusIsNotRestoredAfterHintAlert` (QA-001, `XCTExpectFailure`).
- `scripts/run-ui-tests.sh <UDID> [args]` (`FRESH_INSTALL=1` gỡ app trước). Dùng móc Debug `-noizeSkipOnboarding -noizeScenario empty|saved|eight`; không sửa `App/`, không sửa `project.yml`.
- Lệnh: `scripts/run-ui-tests.sh 137D859A-0635-4785-8C85-A4DD4B2D3D91` (build đã `xcodegen generate` trong worktree).

| Lần chạy | Kết quả |
|---|---|
| 1 | 2/7 pass: lỗi test, `app.buttons["Âm thanh"]` trả nhiều phần tử (Button lồng nhau) → đã đổi sang tìm theo nhãn + `.firstMatch` |
| 2 (cả bộ) | 6/7 pass; `testSmokeFlow` fail ở bước kéo EQ (toạ độ kéo sai: khung các phần tử "Dải …" là một cột xếp chồng, không trùng điểm vẽ) |
| 3, 4 (`testSmokeFlow` riêng) | lần 4 **pass** sau khi tính toạ độ từ hình học `EQGraphGeometry` |

Ảnh chụp của lần chạy nằm trong `build/noize-qa-uitests.xcresult` (`xcrun xcresulttool export attachments`).

### Đề xuất `accessibilityIdentifier` (lead thêm vào view; UI test hiện tìm theo nhãn tiếng Việt nên chưa cần)

Mục đích: test không vỡ khi sửa câu chữ, và tránh trùng Button lồng nhau (thanh tab có hai Button cùng nhãn; `app.buttons["Nghe"]` trả nhiều phần tử, test phải dùng `.firstMatch`).

| Identifier | Gắn vào | File |
|---|---|---|
| `tab.listen`, `tab.library`, `tab.frequency`, `tab.sessions`, `tab.saved` | nút trong `FloatingTabBar` (`"tab.\(tab.rawValue)"`) | `App/Shell/FloatingTabBar.swift` |
| `play.button` | `PlayButton` của tab Nghe | `App/DesignSystem/Components/PlayButton.swift` |
| `miniplayer.toggle`, `miniplayer.open` | hai nút của `MiniPlayerBar` | `App/Shell/MiniPlayerBar.swift` |
| `tray.header`, `tray.toggle`, `tray.save`, `tray.clear` | khay trộn | `App/Features/Mixer/MixerTray.swift` |
| `library.search` | ô tìm | `App/Features/Library/LibraryView.swift` |
| `sound.<id>` (vd `sound.brown`) | `SoundTile` của âm catalog | `LibrarySoundTile` |
| `listen.timer`, `listen.sleepScreen`, `listen.volume` | hàng điều khiển tab Nghe | `ListenControlRow.swift` |
| `sleepTimer.minutes.<n>`, `sleepTimer.fade.<s>`, `sleepTimer.start` | `QuickSleepTimerSheet` | `QuickSleepTimerSheet.swift` |
| `eq.graph`, `eq.band.<0…9>`, `eq.mode.simple`, `eq.mode.advanced` | đồ thị EQ (thay cho nhãn "Dải 125 Hz") và nút chế độ | `EQGraph.swift`, `FrequencyView.swift` |
| `save.name`, `save.confirm`, `save.cancel` | `SaveMixSheet` | `SaveMixSheet.swift` |
| `saved.row.<id>` | thẻ mix đã lưu | `SavedView.swift` |
| `hint.ok`, `hint.dismiss` | hộp "Lưu ý" (nếu chuyển sang view riêng) | `SoundHint.swift` |
| `toast.text`, `toast.undo` | `ToastHost` | `ToastHost.swift` |
| `settings.fastSessions` | công tắc Phiên thử nhanh (Debug) | `SettingsView.swift` |

Ghi chú test: dữ liệu app nằm trong container máy ảo và còn lại giữa các lần chạy; các móc `-noizeSkipOnboarding` đặt lại `purposes = []`, và mỗi lần chạy kịch bản `saved` thêm 3 mix (nên Đã lưu có mix trùng tên sau nhiều lần chạy; không phải lỗi app).

## 3. QA-REPORT
Xem `docs/QA-REPORT.md`: 0 lỗi Cao, 2 Trung bình (QA-001 bàn phím bật lại sau hộp Lưu ý, QA-002 màn Thiền không đọc được ở giao diện Sáng), 4 Thấp. Trạng thái từng AC (Đạt tay / Đạt test / Chưa kiểm). Nghe thử bằng tai: chưa làm.

## 4. Việc dở / cần lead
- Áp bảng `gainDb` (mục 1) vào `catalog.json` sau khi quyết 3 điểm: mục tiêu −26 chỉ cho nhóm Tần số, kẹp theo đỉnh, và có dịch cả catalog −2,5 dB hay không. Nghe `build/auditions/*.wav` (chạy `scripts/export-auditions.sh --calibrated`).
- Giao QA-001…QA-006 cho agent chủ (W3-FIX); thêm `accessibilityIdentifier` theo bảng ở trên nếu muốn.
- Chưa kiểm: xem cuối `docs/QA-REPORT.md`. Máy ảo `Noize-wiring-17` đang ở giao diện Sáng, bật Phiên thử nhanh, có dữ liệu test.
- Đề xuất hợp đồng: không có.
