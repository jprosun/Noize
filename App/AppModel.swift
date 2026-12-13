// Cầu nối duy nhất giữa giao diện và các module. View chỉ đọc các thuộc tính @Published và gọi hàm của AppModel.
//
// Chủ sở hữu: lead.
// - Đợt 0: khung chạy với MockAudioEngine, dữ liệu thật từ catalog; phần mix chạy thật để UI thử được.
// - Đợt 3: lead nối NoizeAudioEngine, FileStore, bốn SessionMachine, tự lưu mix, sự kiện engine
//   (đồng bộ isPlaying khi nhận .started/.paused từ màn hình khóa), quyền truy cập file khi nhập âm.
// Agent giao diện KHÔNG sửa file này. Cần thêm thuộc tính hay hàm thì ghi docs/CONTRACT-CHANGES.md.
// Soạn khi chưa biên dịch thử: Đợt 0 lead sửa lỗi cú pháp, giữ nguyên tên.

import SwiftUI
import NoizeCore
import NoizeAudio

@MainActor
final class AppModel: ObservableObject {

    // MARK: - Trạng thái cho giao diện

    @Published private(set) var catalog: Catalog
    @Published private(set) var scenes: [ScenePreset]
    @Published private(set) var mix = MixState()
    @Published private(set) var isPlaying = false
    @Published private(set) var savedMixes: [SavedMix] = []
    @Published private(set) var importedSounds: [ImportedSound] = []
    @Published private(set) var settings = AppSettings()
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
    @Published var isSleepScreenPresented = false
    #if DEBUG
    /// Chế độ "Phiên thử nhanh" (docs/08-KIEM-THU.md mục 3): mỗi phút của phiên chỉ dài 1 giây. Chỉ có ở bản Debug.
    @Published var fastSessions = false
    #endif

    let engine: AudioEngineControlling
    private var spectrumTimer: Timer?
    private var undoSnapshot: (mix: MixState, savedMixes: [SavedMix])?

    init(catalog: Catalog, scenes: [ScenePreset], engine: AudioEngineControlling) {
        self.catalog = catalog
        self.scenes = scenes
        self.engine = engine
        try? engine.prepare(catalog: catalog)
    }

    /// Đợt 0–2 dùng engine giả. Đợt 3: thay bằng NoizeAudioEngine() và nạp dữ liệu từ FileStore.
    static func live() -> AppModel {
        let bundled = try? CatalogLoader.loadBundled()
        let model = AppModel(catalog: bundled?.catalog ?? .empty,
                             scenes: bundled?.scenes ?? [],
                             engine: MockAudioEngine())
        if let first = model.scenes.first {
            model.applyScene(first, autoplay: false)
            model.undoLabel = nil
        }
        return model
    }

    /// Dùng trong SwiftUI Preview. noize-ui-system có thể thêm dữ liệu mẫu trong App/Preview/.
    static func preview() -> AppModel { live() }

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

    func play() {
        do {
            try engine.play(fadeInSeconds: settings.fadeInSeconds)
            isPlaying = true
        } catch {
            toast = "Không phát được âm thanh. Thử lại sau vài giây."
        }
    }

    func pause() {
        engine.pause(fadeOutSeconds: 0.6)
        isPlaying = false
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
        let volume = catalog.sound(soundID)?.defaultVolume ?? 0.5
        let layer = LayerState(soundID: soundID, volume: volume, params: params)
        mix.layers.append(layer)
        mixChanged(edited: true)
        return layer.id
    }

    /// Đổi âm của một lớp, giữ âm lượng, pan, cắt tần, độ "sống" và vị trí (vd Delta → Alpha ở thẻ Binaural).
    func replaceLayer(id: UUID, with soundID: String) {
        guard let index = mix.layers.firstIndex(where: { $0.id == id }) else { return }
        let old = mix.layers[index]
        mix.layers[index] = LayerState(soundID: soundID, volume: old.volume, pan: old.pan, muted: old.muted,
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
        change(&mix.layers[index])
        engine.updateLayer(mix.layers[index])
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
        captureUndo(label: "Đã chuyển sang “\(scene.name)”.")
        var newMix = MixState()
        newMix.title = scene.name
        newMix.masterVolume = mix.masterVolume
        newMix.eq = scene.eq ?? .flat
        newMix.sourceID = "scene:\(scene.id)"
        newMix.isEdited = false
        newMix.layers = scene.layers.prefix(MixState.maxLayers).map { item in
            LayerState(soundID: item.sound, volume: item.volume, pan: item.pan ?? 0,
                       lowCutHz: item.lowCutHz ?? 20, highCutHz: item.highCutHz ?? 20_000,
                       animate: item.animate ?? 0, params: item.params ?? [:])
        }
        mix = newMix
        settings.lastSceneID = scene.id
        engine.setEQ(mix.eq)
        mixChanged(edited: false)
        if autoplay && !isPlaying { play() }
    }

    func applySaved(_ saved: SavedMix, autoplay: Bool = true) {
        captureUndo(label: "Đã chuyển sang “\(saved.name)”.")
        mix = saved.mix
        mix.title = saved.name
        mix.sourceID = "saved:\(saved.id.uuidString)"
        mix.isEdited = false
        engine.setEQ(mix.eq)
        mixChanged(edited: false)
        if autoplay && !isPlaying { play() }
    }

    func saveCurrentMix(name: String, symbol: String, colorHex: String) {
        var current = mix
        current.title = name
        let saved = SavedMix(name: name, symbol: symbol, colorHex: colorHex, mix: current, sortIndex: savedMixes.count)
        savedMixes.append(saved)
        mix.title = name
        mix.sourceID = "saved:\(saved.id.uuidString)"
        mix.isEdited = false
        toast = "Đã lưu “\(name)”"
        // Đợt 3: ghi saved-mixes.json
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
        guard let index = savedMixes.firstIndex(where: { $0.id == id }) else { return }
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
        savedMixes = snapshot.savedMixes
        engine.setEQ(mix.eq)
        mixChanged(edited: false)
        undoSnapshot = nil
        undoLabel = nil
    }

    // MARK: - Phiên (Đợt 3 nối các SessionMachine thật)

    func startSleepTimer(minutes: Int, fadeOutSeconds: Int) {
        settings.lastSleepMinutes = minutes
        settings.lastSleepFadeSeconds = fadeOutSeconds
        sessionSpec = TimerSpec(kind: .sleep, minutes: minutes, fadeOutSeconds: fadeOutSeconds)
        session = SessionSnapshot(kind: .sleep, title: "Hẹn giờ ngủ", phaseLabel: "Còn lại",
                                  remainingSeconds: Double(minutes * 60), progress: 0, isPaused: false)
        engine.scheduleFadeOut(afterSeconds: Double(minutes * 60 - fadeOutSeconds), durationSeconds: Double(fadeOutSeconds))
    }

    func startPomodoro(_ config: PomodoroConfig) {
        settings.lastPomodoro = config
        sessionSpec = TimerSpec(kind: .pomodoro, pomodoro: config)
        session = SessionSnapshot(kind: .pomodoro, title: "Pomodoro", phaseLabel: "Tập trung",
                                  remainingSeconds: Double(config.focusMinutes * 60), progress: 0, isPaused: false,
                                  cycle: 1, totalCycles: config.totalCycles)
    }

    func startMeditation(_ config: MeditationConfig) {
        settings.lastMeditation = config
        sessionSpec = TimerSpec(kind: .meditation, minutes: config.minutes, meditation: config)
        session = SessionSnapshot(kind: .meditation, title: "Thiền", phaseLabel: "Chuẩn bị",
                                  remainingSeconds: Double(config.minutes * 60), progress: 0, isPaused: false)
    }

    func startBreathing(_ config: BreathingConfig) {
        settings.lastBreathing = config
        sessionSpec = TimerSpec(kind: .breathing, minutes: config.minutes, breathing: config)
        session = SessionSnapshot(kind: .breathing, title: config.pattern.name, phaseLabel: "Hít vào",
                                  remainingSeconds: Double(config.minutes * 60), progress: 0, isPaused: false,
                                  breathPhase: .inhale, breathPhaseProgress: 0)
    }

    func pauseSession() { session?.isPaused = true }
    func resumeSession() { session?.isPaused = false }

    /// Pomodoro: sang pha kế. Các phiên khác: không làm gì.
    func skipSessionPhase() {}

    /// Hẹn giờ ngủ: cộng thêm thời gian còn lại (tổng tối đa 720 phút), hẹn lại nhỏ dần.
    func extendSession(byMinutes minutes: Int) {
        guard session?.kind == .sleep, let remaining = session?.remainingSeconds else { return }
        session?.remainingSeconds = remaining + Double(minutes * 60)
    }

    func cancelSession() {
        engine.cancelScheduledFadeOut()
        engine.cancelScheduledBells()
        session = nil
        sessionSpec = nil
    }

    func previewBell(_ kind: BellKind) {
        engine.scheduleBell(kind, strikes: 1, afterSeconds: 0)
    }

    // MARK: - Âm của bạn (Đợt 3 nối FileStore và engine)

    /// Nhận URL từ `fileImporter` nguyên vẹn. AppModel tự gọi `startAccessingSecurityScopedResource()`,
    /// chép file vào Imported/, đăng ký với engine, và đặt `toast` cho cả thành công lẫn lỗi.
    func importSound(from url: URL) async {
        toast = "Tính năng nhập âm sẽ có ở Đợt 3"
    }

    func renameImported(id: UUID, name: String) {
        guard let index = importedSounds.firstIndex(where: { $0.id == id }) else { return }
        importedSounds[index].name = name
    }

    func deleteImported(id: UUID) {
        let soundID = LayerState.importedSoundID(id)
        mix.layers.removeAll { $0.soundID == soundID }
        importedSounds.removeAll { $0.id == id }
        engine.unregisterImported(id)
        mixChanged(edited: true)
    }

    // MARK: - Nghe thử và phổ

    func preview(soundID: String) {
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
    /// Về trước: hiện toast gián đoạn đang chờ. (Đợt 3 hiện thực.)
    func handleScenePhase(_ phase: ScenePhase) {}

    // MARK: - Cài đặt và sao lưu (Đợt 3 ghi file)

    func updateSettings(_ change: (inout AppSettings) -> Void) {
        change(&settings)
        engine.setMaxVolume(settings.maxVolume)
        engine.setMixWithOthers(settings.mixWithOthers)
    }

    func completeOnboarding(purposes: [Purpose], startScene: ScenePreset?) {
        settings.purposes = purposes
        settings.onboardingDone = true
        if let startScene {
            applyScene(startScene, autoplay: false)
            undoLabel = nil
        }
    }

    func exportBackup() throws -> URL {
        throw CocoaError(.featureUnsupported)
    }

    func importBackup(from url: URL) throws {
        throw CocoaError(.featureUnsupported)
    }

    func resetAllData() {
        savedMixes = []
        importedSounds = []
        settings = AppSettings()
        mix = MixState()
        undoSnapshot = nil
        undoLabel = nil
        mixChanged(edited: false)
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

    private func mixChanged(edited: Bool, applyToEngine: Bool = true) {
        if edited && mix.sourceID != nil { mix.isEdited = true }
        if applyToEngine { engine.apply(mix) }
        // Đợt 3: hẹn ghi last-mix.json sau 2 giây không đổi.
    }
}
