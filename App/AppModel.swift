// Cầu nối duy nhất giữa giao diện và các module. View chỉ đọc các thuộc tính @Published và gọi hàm của AppModel.
//
// Chủ sở hữu: lead.
// - Đợt 0: khung chạy với MockAudioEngine, dữ liệu thật từ catalog; phần mix chạy thật để UI thử được.
// - Đợt 3 (W3-LEAD): `live()` dùng NoizeAudioEngine và FileStore; bốn SessionMachine; sự kiện engine; nhập âm; sao lưu.
//   Phần nối nằm trong App/Model/ (AppModel+Persistence, +Sessions, +Playback, +Imports). `preview()` và
//   `init(catalog:scenes:engine:)` vẫn chạy với engine giả và không ghi đĩa.
// Agent giao diện KHÔNG sửa file này. Cần thêm thuộc tính hay hàm thì ghi docs/CONTRACT-CHANGES.md.

import SwiftUI
import NoizeCore
import NoizeAudio

@MainActor
final class AppModel: ObservableObject {

    // MARK: - Trạng thái cho giao diện

    @Published private(set) var catalog: Catalog
    @Published private(set) var scenes: [ScenePreset]
    @Published private(set) var mix = MixState() {
        didSet { if mix != oldValue { scheduleLastMixSave() } }
    }
    @Published private(set) var isPlaying = false
    @Published private(set) var savedMixes: [SavedMix] = [] {
        didSet { if savedMixes != oldValue { persist(.savedMixes) } }
    }
    @Published private(set) var importedSounds: [ImportedSound] = [] {
        didSet { if importedSounds != oldValue { persist(.importedSounds) } }
    }
    @Published private(set) var settings = AppSettings() {
        didSet { settingsDidChange(from: oldValue) }
    }
    /// Ảnh chụp phiên đang chạy, cập nhật 4 lần mỗi giây. nil = không có phiên.
    @Published private(set) var session: SessionSnapshot?
    /// Cấu hình của phiên đang chạy (độ dài pha thở, loại chuông, số giây nhỏ dần...). nil = không có phiên.
    @Published private(set) var sessionSpec: TimerSpec?
    @Published private(set) var spectrum: [Float] = []
    /// Đầu ra hiện tại là tai nghe (cập nhật theo EngineEvent.routeChanged).
    @Published private(set) var isHeadphoneRoute = false
    /// Nhãn của thao tác hoàn tác được (chuỗi toast.sceneApplied, toast.mixCleared, toast.eqReset, toast.savedDeleted trong docs/01). nil = không có gì để hoàn tác.
    @Published private(set) var undoLabel: String?
    /// Tăng mỗi lần có thao tác hoàn tác được mới, kể cả khi nhãn trùng lần trước (để toast Hoàn tác hiện lại).
    @Published private(set) var undoToken = 0
    @Published var toast: String?
    @Published var isSleepScreenPresented = false {
        didSet { if isSleepScreenPresented != oldValue { sleepScreenPresentationChanged() } }
    }
    #if DEBUG
    /// Chế độ "Phiên thử nhanh" (docs/08-KIEM-THU.md mục 3): mỗi phút của phiên chỉ dài 1 giây. Chỉ có ở bản Debug.
    @Published var fastSessions = false
    #endif

    let engine: AudioEngineControlling
    /// Nơi lưu file JSON. nil = model mẫu (Preview, gallery): không đọc, không ghi đĩa.
    let store: PersistenceStoring?
    /// Trạng thái nội bộ của phần nối Đợt 3 (hẹn giờ, tác vụ, phiên). Chỉ các extension trong App/Model/ dùng.
    var wiring = AppModelWiring()
    private var spectrumTimer: Timer?
    private var undoSnapshot: (mix: MixState, savedMixes: [SavedMix])?

    /// Model không ghi đĩa (Preview, gallery, test giao diện).
    convenience init(catalog: Catalog, scenes: [ScenePreset], engine: AudioEngineControlling) {
        self.init(catalog: catalog, scenes: scenes, engine: engine, store: nil)
    }

    /// `store` khác nil thì mọi thay đổi được ghi qua hàng đợi `noize.store`; gọi `loadPersistedData()` để nạp.
    init(catalog: Catalog, scenes: [ScenePreset], engine: AudioEngineControlling, store: PersistenceStoring?) {
        self.catalog = catalog
        self.scenes = scenes
        self.engine = engine
        self.store = store
        if let store {
            wiring.writer = StoreWriter(store: store) { [weak self] file, error in
                self?.handleStoreWriteResult(file: file, error: error)
            }
        }
        do {
            try engine.prepare(catalog: catalog)
        } catch {
            AppLog.app.error("Engine prepare failed: \(String(describing: error), privacy: .public)")
        }
        isHeadphoneRoute = engine.isHeadphoneRoute
        startListeningToEngine()
    }

    /// App thật: NoizeAudioEngine, dữ liệu từ Application Support/Noize/ (FileStore).
    static func live() -> AppModel {
        var bundled: (catalog: Catalog, scenes: [ScenePreset])?
        do {
            bundled = try CatalogLoader.loadBundled()
        } catch {
            AppLog.app.fault("Bundled catalog failed to load: \(String(describing: error), privacy: .public)")
        }
        #if DEBUG
        if let bundled {
            for problem in CatalogValidator.validate(bundled.catalog, scenes: bundled.scenes) {
                AppLog.app.error("Catalog: \(problem, privacy: .public)")
            }
        }
        #endif
        let model = AppModel(catalog: bundled?.catalog ?? .empty,
                             scenes: bundled?.scenes ?? [],
                             engine: NoizeAudioEngine(),
                             store: FileStore())
        model.loadPersistedData()
        if bundled == nil {
            model.showLaunchToast(AppText.catalogError)
        }
        return model
    }

    /// Dùng trong SwiftUI Preview: engine giả, không đọc ghi đĩa. noize-ui-system có thể thêm dữ liệu mẫu trong App/Preview/.
    static func preview() -> AppModel {
        let bundled = try? CatalogLoader.loadBundled()
        let model = AppModel(catalog: bundled?.catalog ?? .empty,
                             scenes: bundled?.scenes ?? [],
                             engine: MockAudioEngine())
        if let first = model.scenes.first {
            model.applyScene(first, autoplay: false, silent: true)
        }
        return model
    }

    #if DEBUG
    /// Chỉ cho Preview và gallery: đặt dữ liệu mẫu mà bình thường chỉ AppModel được ghi.
    func loadPreviewState(importedSounds: [ImportedSound]? = nil, mixTitle: String? = nil) {
        if let importedSounds { self.importedSounds = importedSounds }
        if let mixTitle { mix.title = mixTitle }
    }
    #endif

    // MARK: - Phát

    func togglePlay() {
        isPlaying ? pause() : play()
    }

    /// Mix rỗng: không phát, hiện `toast.emptyMix` (R-F01-3). Đang phát mà hẹn giờ ngủ đang nhỏ dần: âm trở lại mức đủ (R-F09-10).
    func play() {
        startPlayback(isRetry: false)
    }

    func pause() {
        wiring.wantsPlayback = false
        wiring.lastPauseRequestAt = Date()
        engine.pause(fadeOutSeconds: 0.6)
        playbackStateChanged(to: false)
    }

    // MARK: - Lớp âm

    var canAddLayer: Bool { mix.layers.count < MixState.maxLayers }

    func isActive(soundID: String) -> Bool {
        mix.layers.contains { $0.soundID == soundID }
    }

    /// Thêm lớp; trả về id lớp mới, hoặc nil khi đã đủ 8 lớp (kèm toast).
    @discardableResult
    func addLayer(soundID: String, params: [String: Double] = [:]) -> UUID? {
        if let existing = mix.layers.first(where: { $0.soundID == soundID }) {
            return existing.id                                   // một âm chỉ có một lớp trong mix
        }
        guard canAddLayer else {
            toast = "Tối đa \(MixState.maxLayers) lớp. Bỏ bớt một lớp để thêm âm mới."
            return nil
        }
        if soundID.hasPrefix("user:") && mix.layers.filter({ $0.soundID.hasPrefix("user:") }).count >= 4 {
            toast = "Mỗi mix có tối đa 4 âm của bạn."             // R-F03-5
            return nil
        }
        let layer = LayerState(soundID: soundID,
                               volume: clampedLayerVolume(catalog.sound(soundID)?.defaultVolume ?? 0.5, soundID: soundID),
                               params: params)
        if let importedID = layer.importedID {
            guard importedSounds.contains(where: { $0.id == importedID }) else {
                toast = AppText.missingSound
                return nil
            }
            guard registerImportedIfNeeded(importedID) else {
                toast = AppText.layerFailed
                return nil
            }
        }
        mix.layers.append(layer)
        mixChanged(edited: true)
        return layer.id
    }

    /// Đổi âm của một lớp, giữ âm lượng, pan, cắt tần, độ "sống" và vị trí (vd Delta → Alpha ở thẻ Binaural).
    func replaceLayer(id: UUID, with soundID: String) {
        guard let index = mix.layers.firstIndex(where: { $0.id == id }) else { return }
        let old = mix.layers[index]
        mix.layers[index] = LayerState(soundID: soundID, volume: clampedLayerVolume(old.volume, soundID: soundID),
                                       pan: old.pan, muted: old.muted,
                                       lowCutHz: old.lowCutHz, highCutHz: old.highCutHz, animate: old.animate)
        mixChanged(edited: true)
    }

    func removeLayer(id: UUID) {
        mix.layers.removeAll { $0.id == id }
        mixChanged(edited: true)
    }

    func toggleLayer(soundID: String) {
        if let layer = mix.layers.first(where: { $0.soundID == soundID }) {
            removeLayer(id: layer.id)
        } else {
            addLayer(soundID: soundID)
        }
    }

    func setLayerVolume(id: UUID, volume: Double) {
        updateLayer(id: id) { $0.volume = volume }
    }

    func updateLayer(id: UUID, _ change: (inout LayerState) -> Void) {
        guard let index = mix.layers.firstIndex(where: { $0.id == id }) else { return }
        let oldParams = mix.layers[index].params
        change(&mix.layers[index])
        mix.layers[index].volume = clampedLayerVolume(mix.layers[index].volume, soundID: mix.layers[index].soundID)
        var engineLayer = mix.layers[index]
        if engineLayer.params != oldParams, let sound = catalog.sound(engineLayer.soundID) {
            // R-F04-9: `params` rỗng nghĩa là giá trị catalog. Engine nhận đủ giá trị cuối để "Đặt lại lớp này"
            // trả mọi tham số về mặc định; mix vẫn chỉ lưu phần người dùng ghi đè.
            engineLayer.params = catalog.resolvedParams(for: sound, overrides: engineLayer.params)
        }
        engine.updateLayer(engineLayer)
        mixChanged(edited: true, applyToEngine: false)
    }

    func setLayerParameter(id: UUID, key: String, value: Double) {
        guard let index = mix.layers.firstIndex(where: { $0.id == id }) else { return }
        mix.layers[index].params[key] = value
        engine.setLayerParameter(layerID: id, key: key, value: value)
        mixChanged(edited: true, applyToEngine: false)
    }

    func clearMix() {
        captureUndo(label: "Đã bỏ tất cả âm.")
        mix.layers.removeAll()
        mix.title = AppText.defaultMixTitle                    // R-F03-7: mix tự tạo có tiêu đề "Mix của bạn"
        mix.sourceID = nil
        mix.isEdited = nil
        mixChanged(edited: false)
    }

    // MARK: - Âm lượng tổng và tần số

    func setMasterVolume(_ value: Double) {
        mix.masterVolume = value
        engine.setMasterVolume(value)
        mixChanged(edited: false, applyToEngine: false)
    }

    func updateEQ(_ change: (inout EQSettings) -> Void) {
        change(&mix.eq)
        engine.setEQ(mix.eq)
        mixChanged(edited: true, applyToEngine: false)
    }

    func resetEQ() {
        captureUndo(label: "Đã đặt lại tần số.")
        updateEQ { eq in
            let notch = eq.notch
            eq = .flat
            eq.notch = notch          // R-F05-6: đặt lại giữ bộ lọc khoét
        }
    }

    // MARK: - Bộ âm có sẵn và bộ âm đã lưu

    /// Bộ âm đang dùng, nil khi mix không đến từ bộ âm hoặc đã bị chỉnh.
    var activeSceneID: String? {
        guard let source = mix.sourceID, source.hasPrefix("scene:"), mix.isEdited != true else { return nil }
        return String(source.dropFirst("scene:".count))
    }

    func applyScene(_ scene: ScenePreset, autoplay: Bool = true) {
        applyScene(scene, autoplay: autoplay, silent: false)
    }

    /// `silent == true`: không tạo hoàn tác, không hiện toast "Đã chuyển sang…" (Lần đầu mở, bộ âm nghỉ của Pomodoro).
    func applyScene(_ scene: ScenePreset, autoplay: Bool, silent: Bool) {
        if !silent {
            captureUndo(label: "Đã chuyển sang “\(scene.name)”.")
        }
        let built = makeMix(from: scene)
        mix = built.mix
        settings.lastSceneID = scene.id
        engine.setEQ(mix.eq)
        mixChanged(edited: false)
        if built.dropped > 0 { toast = AppText.missingSound }          // R-F07-9
        if autoplay && !isPlaying { play() }
        saveLastMixNow()
    }

    func applySaved(_ saved: SavedMix, autoplay: Bool = true) {
        captureUndo(label: "Đã chuyển sang “\(saved.name)”.")
        let sanitized = sanitizedLayers(saved.mix.layers)
        mix = saved.mix
        mix.layers = sanitized.layers
        mix.title = saved.name
        mix.sourceID = "saved:\(saved.id.uuidString)"
        mix.isEdited = false
        engine.setEQ(mix.eq)
        mixChanged(edited: false)
        if sanitized.dropped > 0 { toast = AppText.missingSound }      // R-F08-10
        if autoplay && !isPlaying { play() }
        saveLastMixNow()
    }

    func saveCurrentMix(name: String, symbol: String, colorHex: String) {
        guard !mix.layers.isEmpty else {
            toast = AppText.emptyMixSave
            return
        }
        guard SavedMixRules.canSave(currentCount: savedMixes.count) else {
            toast = AppText.maxSaved
            return
        }
        guard let name = SavedMixRules.normalizedName(name) else { return }
        var current = mix
        current.title = name
        let saved = SavedMix(name: name, symbol: symbol, colorHex: colorHex, mix: current, sortIndex: savedMixes.count)
        savedMixes.append(saved)
        mix.title = name
        mix.sourceID = "saved:\(saved.id.uuidString)"
        mix.isEdited = false
        toast = "Đã lưu “\(name)”"
    }

    /// Ghi mix hiện tại đè lên một mix đã lưu (nút "Lưu thay đổi" / "Cập nhật bằng mix hiện tại").
    func overwriteSaved(id: UUID) {
        guard let index = savedMixes.firstIndex(where: { $0.id == id }) else { return }
        var current = mix
        current.title = savedMixes[index].name
        savedMixes[index].mix = current
        savedMixes[index].updatedAt = Date()
        mix.sourceID = "saved:\(id.uuidString)"
        mix.isEdited = false
        toast = "Đã lưu thay đổi vào “\(savedMixes[index].name)”"
    }

    func renameSaved(id: UUID, name: String, symbol: String, colorHex: String) {
        guard let index = savedMixes.firstIndex(where: { $0.id == id }),
              let name = SavedMixRules.normalizedName(name) else { return }
        savedMixes[index].name = name
        savedMixes[index].symbol = symbol
        savedMixes[index].colorHex = colorHex
        savedMixes[index].updatedAt = Date()
    }

    /// Xóa ngay, cho phép hoàn tác bằng `undo()`.
    func deleteSaved(id: UUID) {
        guard let saved = savedMixes.first(where: { $0.id == id }) else { return }
        captureUndo(label: "Đã xóa “\(saved.name)”.")
        savedMixes.removeAll { $0.id == id }
    }

    func moveSaved(from source: IndexSet, to destination: Int) {
        savedMixes.move(fromOffsets: source, toOffset: destination)
        for index in savedMixes.indices { savedMixes[index].sortIndex = index }
    }

    // MARK: - Hoàn tác một cấp

    /// Trả lại trạng thái ngay trước thao tác lớn gần nhất (áp bộ âm, áp mix đã lưu, bỏ tất cả, đặt lại tần số, xóa mix đã lưu).
    func undo() {
        guard let snapshot = undoSnapshot else { return }
        mix = snapshot.mix
        mix.layers = sanitizedLayers(mix.layers).layers
        savedMixes = snapshot.savedMixes
        engine.setEQ(mix.eq)
        mixChanged(edited: false)
        undoSnapshot = nil
        undoLabel = nil
    }

    // MARK: - Phiên (một phiên một lúc; máy trạng thái của noize-core, xem AppModel+Sessions)

    /// Bắt đầu hẹn giờ ngủ; chưa phát thì bắt đầu phát (F09 bước 3). Mix rỗng: không bắt đầu, hiện `toast.emptyMix`.
    func startSleepTimer(minutes: Int, fadeOutSeconds: Int) {
        guard !mix.layers.isEmpty else {
            toast = AppText.emptyMix
            return
        }
        settings.lastSleepMinutes = minutes
        settings.lastSleepFadeSeconds = fadeOutSeconds
        if !isPlaying { play() }
        let machine = SleepSession(minutes: minutes, fadeOutSeconds: fadeOutSeconds, secondsPerMinute: sessionSecondsPerMinute)
        beginSession(.sleep(machine), spec: TimerSpec(kind: .sleep, minutes: minutes, fadeOutSeconds: fadeOutSeconds))
        if !isPlaying {
            performSessionOperation(.pause)                // R-F09-3: đếm ngược chỉ chạy khi mix đang phát
        }
    }

    func startPomodoro(_ config: PomodoroConfig) {
        settings.lastPomodoro = config
        let machine = PomodoroSession(config: config, secondsPerMinute: sessionSecondsPerMinute)
        beginSession(.pomodoro(machine), spec: TimerSpec(kind: .pomodoro, pomodoro: config))
        if !mix.layers.isEmpty && !isPlaying { play() }    // F10 bước 2: mix phát nếu có lớp
    }

    func startMeditation(_ config: MeditationConfig) {
        settings.lastMeditation = config
        let machine = MeditationSession(config: config, secondsPerMinute: sessionSecondsPerMinute)
        beginSession(.meditation(machine), spec: TimerSpec(kind: .meditation, minutes: config.minutes, meditation: config))
        if config.keepMixPlaying {                         // R-F11-4
            if !mix.layers.isEmpty && !isPlaying { play() }
        } else if isPlaying {
            pause()
        }
    }

    func startBreathing(_ config: BreathingConfig) {
        settings.lastBreathing = config
        let machine = BreathingSession(config: config, secondsPerMinute: sessionSecondsPerMinute)
        beginSession(.breathing(machine), spec: TimerSpec(kind: .breathing, minutes: config.minutes, breathing: config))
    }

    /// Hẹn giờ ngủ: dừng mix (đếm ngược dừng theo). Các phiên khác: đóng băng đếm ngược, hủy chuông đã hẹn.
    func pauseSession() { pauseActiveSession() }
    /// Hẹn giờ ngủ: phát lại mix. Pomodoro đang "Sẵn sàng": bắt đầu pha kế.
    func resumeSession() { resumeActiveSession() }

    /// Pomodoro: sang pha kế. Các phiên khác: không làm gì.
    func skipSessionPhase() {
        performSessionOperation(.skipPhase)
    }

    /// Hẹn giờ ngủ: cộng thêm thời gian còn lại (tổng tối đa 720 phút), hẹn lại nhỏ dần.
    func extendSession(byMinutes minutes: Int) {
        extendActiveSession(byMinutes: minutes)
    }

    /// Hủy phiên (người dùng chạm Kết thúc). Hẹn giờ đang nhỏ dần: âm trở lại mức đủ trong 1 giây. Pomodoro đang nghỉ: trả lại mix.
    func cancelSession() {
        cancelActiveSession()
    }

    func previewBell(_ kind: BellKind) {
        engine.scheduleBell(kind, strikes: 1, afterSeconds: 0)
    }

    // MARK: - Âm của bạn (xem AppModel+Imports)

    /// Nhận URL từ `fileImporter` nguyên vẹn. AppModel tự gọi `startAccessingSecurityScopedResource()`,
    /// chép file vào Imported/, đăng ký với engine, và đặt `toast` cho cả thành công lẫn lỗi.
    func importSound(from url: URL) async {
        await importSounds(from: [url])
    }

    func renameImported(id: UUID, name: String) {
        guard let index = importedSounds.firstIndex(where: { $0.id == id }),
              let name = ImportedSoundManager.normalizedName(name) else { return }
        importedSounds[index].name = name
    }

    func deleteImported(id: UUID) {
        let soundID = LayerState.importedSoundID(id)
        let removed = importedSounds.first { $0.id == id }
        mix.layers.removeAll { $0.soundID == soundID }
        importedSounds.removeAll { $0.id == id }
        engine.unregisterImported(id)
        if let removed { deleteImportedFile(removed) }
        mixChanged(edited: true)
    }

    // MARK: - Nghe thử và phổ

    func preview(soundID: String) {
        if let importedID = LayerState(soundID: soundID, volume: 0).importedID {
            guard registerImportedIfNeeded(importedID) else { return }
        }
        engine.preview(soundID: soundID, seconds: 6)
    }

    func stopPreview() {
        engine.stopPreview()
    }

    func setSpectrumVisible(_ visible: Bool) {
        engine.setSpectrumEnabled(visible)
        spectrumTimer?.invalidate()
        spectrumTimer = nil
        guard visible else { return }
        spectrumTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.spectrum = self.engine.currentSpectrum()
            }
        }
    }

    // MARK: - Lời nhắc một lần

    func shouldShowHint(_ key: String) -> Bool {
        !(settings.dismissedHints ?? []).contains(key)
    }

    func dismissHint(_ key: String) {
        var hints = settings.dismissedHints ?? []
        if !hints.contains(key) { hints.append(key) }
        settings.dismissedHints = hints
    }

    func resetHints() {
        settings.dismissedHints = nil
    }

    // MARK: - Vòng đời app

    /// Gọi từ `.onChange(of: scenePhase)` ở RootView. Vào nền: lưu mix ngay, tạm dừng bài thở.
    /// Về trước: hiện toast gián đoạn đang chờ.
    func handleScenePhase(_ phase: ScenePhase) {
        handleScenePhaseChange(phase)
    }

    // MARK: - Cài đặt và sao lưu (xem AppModel+Persistence)

    /// Mọi thay đổi được ghi settings.json ngay (R-F16-7); âm lượng tối đa và "Phát cùng nhạc khác" có hiệu lực ngay.
    func updateSettings(_ change: (inout AppSettings) -> Void) {
        change(&settings)
    }

    func completeOnboarding(purposes: [Purpose], startScene: ScenePreset?) {
        settings.purposes = purposes
        settings.onboardingDone = true
        if let startScene {
            applyScene(startScene, autoplay: false, silent: true)
        }
    }

    /// Ghi `Noize-sao-luu-YYYYMMDD.json` vào thư mục tạm và trả URL để mở bảng chia sẻ.
    func exportBackup() throws -> URL {
        try writeBackupFile()
    }

    /// Thay cài đặt, mix đã lưu, mix cuối bằng bản sao lưu (F18). Lỗi: đặt `toast` (`toast.restoreInvalid`,
    /// `toast.restoreTooNew`) rồi ném lỗi; không thay đổi gì. Thành công: `toast.restoreDone`.
    func importBackup(from url: URL) throws {
        try restoreBackup(from: url)
        undoSnapshot = nil
        undoLabel = nil
    }

    /// Xóa cài đặt, mix đã lưu, mix cuối, âm nhập (cả file); dừng phát; quay về Lần đầu mở (R-F16-5).
    func resetAllData() {
        eraseUserData()
        savedMixes = []
        importedSounds = []
        settings = AppSettings()
        mix = MixState()
        undoSnapshot = nil
        undoLabel = nil
        isSleepScreenPresented = false
        mixChanged(edited: false)
        saveLastMixNow()
    }

    // MARK: - Tiện ích cho view

    func sound(for layer: LayerState) -> SoundDefinition? {
        catalog.sound(layer.soundID)
    }

    func displayName(for layer: LayerState) -> String {
        if let id = layer.importedID {
            return importedSounds.first { $0.id == id }?.name ?? "Âm của bạn"
        }
        return catalog.sound(layer.soundID)?.name ?? layer.soundID
    }

    func category(for sound: SoundDefinition) -> SoundCategory? {
        catalog.category(sound.category)
    }

    // MARK: - Nội bộ

    private func captureUndo(label: String) {
        undoSnapshot = (mix, savedMixes)
        undoLabel = label
        undoToken &+= 1
    }

    /// Gọi sau mỗi thay đổi mix: đánh dấu "(đã chỉnh)", đẩy mix sang engine, tự dừng khi bỏ lớp cuối (R-F01-4).
    /// Mix cuối tự lưu 2 giây sau thay đổi cuối nhờ `didSet` của `mix`.
    func mixChanged(edited: Bool, applyToEngine: Bool = true) {
        if edited && mix.sourceID != nil { mix.isEdited = true }
        if applyToEngine {
            ensureImportedRegistered(for: mix.layers)
            engine.apply(mix)
        }
        scheduleAutoPauseIfEmpty()
    }

    /// Mix của một bộ âm (R-F07-4): giữ âm lượng tổng hiện tại, bỏ lớp có âm không còn (trả số lớp bị bỏ).
    func makeMix(from scene: ScenePreset) -> (mix: MixState, dropped: Int) {
        var newMix = MixState()
        newMix.title = scene.name
        newMix.masterVolume = mix.masterVolume
        newMix.eq = scene.eq ?? .flat
        newMix.sourceID = "scene:\(scene.id)"
        newMix.isEdited = false
        let layers = scene.layers.prefix(MixState.maxLayers).map { item in
            LayerState(soundID: item.sound, volume: item.volume, pan: item.pan ?? 0,
                       lowCutHz: item.lowCutHz ?? 20, highCutHz: item.highCutHz ?? 20_000,
                       animate: item.animate ?? 0, params: item.params ?? [:])
        }
        let sanitized = sanitizedLayers(Array(layers))
        newMix.layers = sanitized.layers
        return (newMix, sanitized.dropped)
    }

    /// Bỏ lớp trỏ tới âm không có trong catalog hoặc âm nhập đã xóa (R-F03, R-F08-10); kẹp âm lượng lớp tần số (R-F06-2).
    func sanitizedLayers(_ layers: [LayerState]) -> (layers: [LayerState], dropped: Int) {
        let importedIDs = Set(importedSounds.map(\.id))
        let kept = layers.filter { layer in
            if let id = layer.importedID { return importedIDs.contains(id) }
            if layer.soundID.hasPrefix("user:") { return false }
            return catalog.sound(layer.soundID) != nil
        }.map { layer -> LayerState in
            var clamped = layer
            clamped.volume = clampedLayerVolume(layer.volume, soundID: layer.soundID)
            return clamped
        }
        return (kept, layers.count - kept.count)
    }

    /// R-F06-2: lớp âm nhóm `frequency` (R-F06-1) tối đa 60%.
    func clampedLayerVolume(_ volume: Double, soundID: String) -> Double {
        guard catalog.sound(soundID)?.category == "frequency" else { return volume }
        return min(volume, 0.6)
    }

    /// Ghi đè mix và danh sách mix đã lưu khi khôi phục hoặc nạp dữ liệu (không tạo hoàn tác).
    func replaceUserData(mix newMix: MixState?, savedMixes newSaved: [SavedMix]?, settings newSettings: AppSettings?) {
        if let newSettings { settings = newSettings }
        if let newSaved { savedMixes = newSaved }
        if let newMix { mix = newMix }
    }

    /// Đặt danh sách âm nhập (nạp từ đĩa, dựng lại khi file hỏng).
    func replaceImportedSounds(_ sounds: [ImportedSound]) {
        importedSounds = sounds
    }

    /// Đồng bộ cờ phát với engine (lệnh của người dùng hoặc sự kiện engine, R-F01-11).
    func setPlayingFlag(_ playing: Bool) {
        if isPlaying != playing { isPlaying = playing }
    }

    func setHeadphoneRoute(_ headphones: Bool) {
        if isHeadphoneRoute != headphones { isHeadphoneRoute = headphones }
    }

    /// Ảnh chụp phiên mới nhất; chỉ phát thay đổi khi khác lần trước.
    func setSessionSnapshot(_ snapshot: SessionSnapshot?) {
        if session != snapshot { session = snapshot }
    }

    func setSessionSpec(_ spec: TimerSpec?) {
        if sessionSpec != spec { sessionSpec = spec }
    }
}
