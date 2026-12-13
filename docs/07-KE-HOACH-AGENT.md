# Noize · Kế hoạch chia việc cho đội agent

Phiên Claude Code chính đóng vai **lead**: điều phối, giữ hợp đồng, nối module, commit. Lead giao việc cho 11 subagent trong `.claude/agents/`, chạy song song theo **đợt**. Hết mỗi đợt có một **cổng kiểm tra**; chưa qua cổng thì chưa sang đợt sau.

## 1. Cách chạy

1. Mở Terminal trong thư mục dự án, chạy `claude`.
2. Gõ `/noize-dot 0`. Xong thì lần lượt `/noize-dot 1`, `/noize-dot 2`, `/noize-dot 3`.
3. Mỗi đợt, lead gọi các subagent cùng lúc bằng công cụ Task (mỗi thẻ việc một subagent), chờ tất cả xong, rồi chạy kiểm tra của cổng.
4. Sau cổng 3, chủ nhân cài lên iPhone theo `docs/09-CAI-LEN-IPHONE.md` và thử theo `docs/08-KIEM-THU.md` mục 6.

## 2. Đội agent

| Agent | Vai trò | Sở hữu | Đọc | Đợt |
|---|---|---|---|---|
| lead (phiên chính) | Điều phối, hợp đồng, nối AppModel, commit | Gốc dự án, `App/NoizeApp.swift`, `App/AppModel.swift`, mọi thư mục `Contracts/`, `Resources/`, `project.yml`, `Package.swift`, `docs/` | Tất cả | 0, cổng, 3 |
| noize-dsp | Nền tảng DSP, LayerChain, EventQueue, công cụ phân tích | `NoizeDSP/Primitives/`, `Chain/`, `Analysis/`; test primitives và chain | 04-DSP-NEN-TANG, 03 (phần Chain) | 1 |
| noize-core | Kiểm catalog, lưu trữ, bốn máy trạng thái phiên, sao lưu, quản lý file âm nhập | `NoizeCore/Catalog/`, `Persistence/`, `Sessions/`, `Tests/NoizeCoreTests/` | 01, 05 | 1 |
| noize-engine | Bộ máy AVAudioEngine | `NoizeAudio/Engine/`, `Tests/NoizeAudioTests/` | 03, 06 | 1, 2 |
| noize-ui-system | Design system, khung app, dữ liệu mẫu | `App/DesignSystem/`, `App/Shell/`, `App/Preview/` | 02 | 1 |
| noize-sound-nature | 9 engine thiên nhiên | 9 file engine (06), `NatureEngineTests.swift` | 04a, 04-DSP | 2 |
| noize-sound-life | 12 engine sinh vật, máy móc, phố | 12 file engine (06), `LifeEngineTests.swift` | 04b, 04-DSP | 2 |
| noize-sound-tonal | 5 engine thiền, nhạc, tần số và BellVoice | 5 file engine + `BellVoice.swift`, `TonalEngineTests.swift` | 04c, 04-DSP | 2 |
| noize-ui-listen | Tab Nghe, Màn hình ngủ, tab Đã lưu | `App/Features/Listen/`, `SleepScreen/`, `Saved/` | 02, 01 | 2 |
| noize-ui-library | Tab Âm thanh, khay trộn, bảng chỉnh lớp, tab Tần số | `App/Features/Library/`, `Mixer/`, `Frequency/` | 02, 01 | 2 |
| noize-ui-sessions | Tab Phiên, Cài đặt, Lần đầu mở | `App/Features/Sessions/`, `Settings/`, `Onboarding/` | 02, 01 | 2 |
| noize-qa | Script hiệu chỉnh và nghe thử, UI test, đo hiệu năng, báo cáo lỗi | `scripts/`, `UITests/`, `Tests/NoizeToolsTests/`, `docs/QA-REPORT.md` | 08, 01, 02, 04-DSP | 3 |

## 3. Các đợt và cổng

```
Đợt 0  lead ─────────────────────────────────────────────► Cổng 0: dự án biên dịch, test hợp đồng xanh
Đợt 1  noize-dsp │ noize-core │ noize-engine │ noize-ui-system (song song) ─► Cổng 1
Đợt 2  sound-nature │ sound-life │ sound-tonal │ ui-listen │ ui-library │ ui-sessions │ noize-engine ─► Cổng 2
Đợt 3  lead nối AppModel │ noize-qa (song song), rồi sửa lỗi theo QA-REPORT ─► Cổng 3: nghiệm thu Bản 1 trên iPhone
Đợt 4  Bản 2 (F20–F25), lập kế hoạch sau khi Bản 1 ổn
```

## 4. Thẻ việc

Mỗi thẻ: việc, đầu ra, lệnh kiểm tra, xong khi. Lệnh kiểm tra dùng `--scratch-path .build/<agent>` và `-derivedDataPath build/<agent>` riêng.

### Đợt 0 — lead

**W0-01 Môi trường.** Kiểm `xcodebuild -version` (cần Xcode 15 trở lên), cài `brew install xcodegen`, `git init`, commit gói gốc "wave 0: handoff".

**W0-02 Biên dịch hợp đồng.** Hợp đồng đã gồm các đề xuất được chốt trong `docs/CONTRACT-CHANGES.md`. `xcodegen generate`; `swift build --package-path Packages/NoizeKit`; build app cho máy ảo. Các file hợp đồng soạn khi chưa có Xcode nên có thể lỗi cú pháp: sửa cho biên dịch được, GIỮ NGUYÊN tên kiểu, tên hàm, ý nghĩa; ghi từng sửa đổi vào `docs/CONTRACT-CHANGES.md`.

**W0-03 Kiểm hợp đồng.** `swift test --package-path Packages/NoizeKit` phải xanh (ContractTests, CatalogTests, MockEngineTests). Chạy app trên máy ảo thấy màn chờ "89 âm · 37 bộ âm".

**W0-04 Chuẩn bị đợt 1.** Tạo `docs/progress/<agent>.md` rỗng cho mỗi agent. Commit "wave 0: contracts compile".

**Cổng 0:** build app xanh, `swift test` xanh, app mở được trên máy ảo.

### Đợt 1 — song song 4 agent

**W1-DSP (noize-dsp)**
- Việc: toàn bộ API bắt buộc trong `04-DSP-NEN-TANG.md`; viết lại đầy đủ `SharedEngineState`, `LayerChain` theo 03, giữ nguyên API công khai; `EventQueue`; `Analysis/`.
- Đầu ra: `Primitives/*.swift`, `Chain/*.swift`, `Analysis/*.swift`, `Tests/NoizeDSPTests/PrimitivesTests.swift`, `ChainTests.swift`, `AnalysisTests.swift`.
- Kiểm: `swift test --package-path Packages/NoizeKit --scratch-path .build/noize-dsp --filter NoizeDSPTests`.
- Xong khi: đạt mọi ngưỡng test trong 04-DSP; benchmark Release đạt; không có cấp phát trong đường render (rà code và ghi xác nhận vào progress).

**W1-CORE (noize-core)**
- Việc: `CatalogValidator`; `FileStore: PersistenceStoring`; `SleepSession`, `PomodoroSession`, `MeditationSession`, `BreathingSession` theo 01, mỗi kiểu có tham số khởi tạo `secondsPerMinute: Double = 60` cho chế độ thử nhanh (08 mục 3); mã hóa và giải mã `BackupFile`; tiện ích file âm nhập (chép vào `Imported/`, đặt tên không trùng, kiểm giới hạn theo 01 và 05).
- Đầu ra: `Catalog/`, `Persistence/`, `Sessions/`, `Tests/NoizeCoreTests/*`.
- Kiểm: `swift test --package-path Packages/NoizeKit --scratch-path .build/noize-core --filter NoizeCoreTests`.
- Xong khi: mọi AC trong 01 thuộc F08, F09, F10, F11, F12, F18 kiểm được ở mức logic đều có test xanh.

**W1-ENGINE (noize-engine)**
- Việc: `NoizeAudioEngine: AudioEngineControlling` đầy đủ theo 03: đồ thị, lớp, EQ, limiter, session, interruption, route, media reset, Now Playing, hẹn giờ theo mẫu, chuông qua EventQueue và BellNode, nghe thử, âm nhập (`FileLoopGenerator`), tap phổ.
- Lúc này engine âm còn là stub im lặng và LayerChain có thể đang được viết lại: test dùng generator thử viết trong thư mục test (vd sine 1 kHz) qua `LayerChain`.
- Đầu ra: `NoizeAudio/Engine/*.swift`, `Tests/NoizeAudioTests/*`.
- Kiểm: `swift test --package-path Packages/NoizeKit --scratch-path .build/noize-engine --filter NoizeAudioTests`.
- Xong khi: test offline (manual rendering) đạt các tiêu chí ở 03; chưa nối vào AppModel.

**W1-UISYS (noize-ui-system)**
- Việc: token và các thành phần dùng chung theo 02 mục 2; `RootView` 5 tab, thanh tab nổi, mini player, nơi hiện toast; màn `DesignSystemGallery` (chỉ có ở bản Debug) hiện mọi component; dữ liệu mẫu cho Preview.
- Tạo sẵn view chờ cho đợt 2, mỗi file một `struct` tối thiểu: `Features/Listen/ListenView.swift`, `Features/Library/LibraryView.swift`, `Features/Frequency/FrequencyView.swift`, `Features/Sessions/SessionsView.swift`, `Features/Saved/SavedView.swift`, `Features/Settings/SettingsView.swift`, `Features/Onboarding/OnboardingView.swift`, `Features/SleepScreen/SleepScreenView.swift`. Từ đợt 2 các file này thuộc agent chủ thư mục.
- Kiểm: build app trên máy ảo iPhone SE (3rd generation) và iPhone 15 Pro; chụp gallery lưu vào `docs/progress/screens/ui-system/`.
- Xong khi: đạt AC-UI phần component trong 02; mọi component có PreviewProvider.

**Cổng 1 (lead):** đọc `docs/progress/*.md` và `CONTRACT-CHANGES.md`; duyệt và sửa hợp đồng nếu cần; `swift test` toàn gói xanh; build app xanh; commit "wave 1".

### Đợt 2 — song song 7 agent

**W2-NATURE (noize-sound-nature)**, **W2-LIFE (noize-sound-life)**, **W2-TONAL (noize-sound-tonal)**
- Việc: thay ruột các file engine mình sở hữu theo 04a, 04b, 04c (tonal thêm `BellVoice.swift`); viết test riêng; xuất 30 giây nghe thử cho mỗi âm của mình vào `build/auditions/<id>.wav` bằng `RenderHarness` và `WavWriter` (test có tên `testExportAuditions`, chỉ chạy khi có biến môi trường `NOIZE_AUDITIONS=1`).
- Kiểm: `swift test --package-path Packages/NoizeKit --scratch-path .build/<agent> --filter <NatureEngineTests|LifeEngineTests|TonalEngineTests>`.
- Xong khi: mọi âm của mình đạt ngưỡng test trong tài liệu; benchmark đạt; tự nghe lại file thử (nếu không nghe được thì ghi rõ trong progress là chưa nghe bằng tai).

**W2-LISTEN (noize-ui-listen)**, **W2-LIBRARY (noize-ui-library)**, **W2-SESSIONS (noize-ui-sessions)**
- Việc: các màn hình trong thư mục mình sở hữu theo 02, gắn với `AppModel` thật (lúc này engine còn là Mock nên âm chưa kêu, nhưng trạng thái phải đúng).
- Chỉ gọi thuộc tính và hàm có trong `App/AppModel.swift`. Thiếu thì ghi `CONTRACT-CHANGES.md`, tạm dùng dữ liệu giả trong view và ghi chú `// TODO(contract)`.
- Kiểm: build app; chụp màn hình trên iPhone SE (3rd generation) và iPhone 15 Pro vào `docs/progress/screens/<agent>/`.
- Xong khi: đạt AC-UI của màn mình trong 02 và các AC giao diện liên quan trong 01.

**W2-ENGINE (noize-engine)**
- Việc: chạy engine với engine âm thật khi các agent âm xong từng phần; dùng `BellVoice` thật; đo thời gian render 8 lớp nặng nhất (vd rain_heavy, cafe, waterfall, fire, wind_forest, train, crowd, space_pad) bằng test hiệu năng offline; tối ưu nếu vượt ngân sách trong 03.

**Cổng 2 (lead):** như cổng 1; thêm: mở app trên máy ảo, thêm 8 lớp bất kỳ không lỗi; commit "wave 2".

### Đợt 3 — nối và nghiệm thu

**W3-LEAD (lead)** nối `AppModel` thật:
- Thay `MockAudioEngine()` bằng `NoizeAudioEngine()`; nạp và lưu bằng `FileStore` (settings, saved mixes, last mix tự lưu 2 giây sau thay đổi, imported sounds).
- Bốn `SessionMachine` với đồng hồ `tick` 4 lần mỗi giây; chuyển `SessionEvent` thành lệnh engine và cập nhật `session`; một phiên một lúc.
- Nghe `engine.events`: interruption, rút tai nghe, `fadeOutCompleted`, media reset → cập nhật `isPlaying`, toast đúng 01.
- Nhập âm: kết quả `fileImporter` → tiện ích của core → `engine.registerImported` → thêm vào `importedSounds`.
- Sao lưu và khôi phục; lần đầu mở; giữ màn hình sáng ở Màn hình ngủ (`UIApplication.shared.isIdleTimerDisabled`); rung theo `settings.haptics`.
- Chế độ "Phiên thử nhanh" của bản Debug (`fastSessions`, 08 mục 3): tạo phiên với `secondsPerMinute = 1`.
- Kiểm: app chạy trên máy ảo, phát được âm thật, mọi tab hoạt động.

**W3-QA (noize-qa)** song song với W3-LEAD:
- `scripts/calibrate-loudness.sh` và `scripts/export-auditions.sh` theo 04-DSP; chạy hiệu chỉnh, ghi đề xuất `gainDb` vào `docs/progress/noize-qa.md` (lead áp vào catalog.json).
- UI test khói: mở app, phát, thêm lớp, mở Tần số kéo một dải, bật hẹn giờ ngủ 15 phút, lưu mix, mở Đã lưu.
- Đi qua toàn bộ AC trong 01 và AC-UI trong 02 trên máy ảo; ghi `docs/QA-REPORT.md`: mỗi lỗi có ID, mức độ, bước tái hiện, agent chủ.

**W3-FIX:** lead giao lỗi trong QA-REPORT cho agent chủ (song song), lặp tới khi không còn lỗi mức Cao.

**Cổng 3 — nghiệm thu Bản 1:** build Release lên iPhone của chủ nhân theo 09; chủ nhân thử theo 08 mục 6; mọi AC mức Bản 1 đạt.

### Đợt 4 — Bản 2

Lập thẻ việc cho F20–F25 sau khi Bản 1 ổn định: F20 do noize-core (logic dò), noize-ui-library (màn dò ù tai), noize-engine (bộ lọc khoét `notchEQ`); F21 noize-core + noize-engine + noize-ui-sessions; F22–F23 cần target mới trong `project.yml` (lead), có thể cần gói Apple Developer trả phí.

## 5. Luật phối hợp

1. **Sở hữu file:** chỉ tạo và sửa file trong thư mục mình sở hữu (bảng mục 2 và 06). Không sửa `Contracts/`, `Resources/`, `project.yml`, `Package.swift`, `App/AppModel.swift`, `App/NoizeApp.swift` trừ khi là lead.
2. **Đổi hợp đồng:** ghi một dòng vào `docs/CONTRACT-CHANGES.md` theo mẫu trong file đó; lead xử lý ở cổng. Trong lúc chờ, làm phần khác hoặc dùng tạm dữ liệu giả có ghi chú `// TODO(contract)`.
3. **Git:** subagent không chạy `git commit`, `git checkout`, `git reset`, `git stash`. Chỉ lead commit, sau mỗi cổng.
4. **Build song song:** luôn dùng `--scratch-path .build/<agent>` và `-derivedDataPath build/<agent>`. Không chạy `xcodegen generate` (chỉ lead).
5. **Không thêm thư viện ngoài**, không đổi iOS tối thiểu 16.0, không gọi mạng, không thêm analytics.
6. **Tiến độ:** mỗi agent ghi `docs/progress/<agent>.md`: việc đã xong, lệnh test và kết quả, việc còn dở, vấn đề cần lead.
7. **Bị chặn:** ghi rõ vào progress, làm tiếp phần không bị chặn, không tự sửa file của người khác để gỡ.
8. **Xong một thẻ khi:** build xanh, test của thẻ xanh, đạt tiêu chí "Xong khi", không có cảnh báo biên dịch mới, progress đã cập nhật.

## 6. Mẫu lời giao việc của lead

```
Bạn là <tên agent>. Làm thẻ <ID thẻ> trong docs/07-KE-HOACH-AGENT.md.
Đọc CLAUDE.md và các tài liệu ở cột "Đọc" của bạn trong mục 2.
Chỉ sửa thư mục bạn sở hữu. Không chạy git commit, không chạy xcodegen.
Khi xong: chạy lệnh kiểm tra của thẻ, ghi docs/progress/<tên agent>.md, trả lời dưới 200 từ:
đã làm gì, kết quả test, việc còn dở, đề xuất sửa hợp đồng.
```
