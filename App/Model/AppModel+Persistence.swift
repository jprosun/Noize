// Chủ sở hữu: lead. Nạp và lưu dữ liệu người dùng bằng FileStore (docs/05, R-DATA-1…5), sao lưu (F18), xóa dữ liệu (R-F16-5).

import UIKit
import NoizeCore

/// Kết quả đọc một file của FileStore.
private enum StoreLoadOutcome<Value> {
    case value(Value)
    case missing
    case corrupted
    case unreadable

    var hasValue: Bool {
        if case .value = self { return true }
        return false
    }
}

extension AppModel {

    // MARK: - Nạp khi mở app

    /// Đọc settings, âm nhập, mix đã lưu, mix cuối (thứ tự docs/05). File hỏng: đã đổi tên `.broken`, dùng mặc định,
    /// gom tên phần hỏng vào một `toast.dataBroken`. Không tự phát (R-F01-9).
    func loadPersistedData() {
        guard let store else { return }
        wiring.isRestoring = true

        let settingsOutcome = loadStoreFile(AppSettings.self, from: .settings)
        let importedOutcome = loadStoreFile([ImportedSound].self, from: .importedSounds)
        let savedOutcome = loadStoreFile([SavedMix].self, from: .savedMixes)
        let lastMixOutcome = loadStoreFile(MixState.self, from: .lastMix)

        var broken: [StoreFile] = []
        var rewrite: Set<StoreFile> = []

        // Cài đặt
        var loadedSettings = AppSettings()
        switch settingsOutcome {
        case .value(let value):
            loadedSettings = value
        case .corrupted:
            broken.append(.settings)
            // Đã có dữ liệu mix thì không bắt làm lại Lần đầu mở.
            loadedSettings.onboardingDone = savedOutcome.hasValue || lastMixOutcome.hasValue
            rewrite.insert(.settings)
        case .missing, .unreadable:
            break
        }

        // Âm nhập: bỏ mục mất file (R-F15-8), dựng lại từ thư mục Imported/ khi file danh sách hỏng.
        let manager = ImportedSoundManager(store: store)
        var loadedImported: [ImportedSound] = []
        switch importedOutcome {
        case .value(let list):
            loadedImported = manager.pruningMissing(list)
            if loadedImported.count != list.count { rewrite.insert(.importedSounds) }
        case .corrupted:
            broken.append(.importedSounds)
            loadedImported = manager.rebuildList(durationOf: AudioFileInfo.duration(of:))
            rewrite.insert(.importedSounds)
        case .missing, .unreadable:
            break
        }

        // Mix đã lưu
        var loadedSaved: [SavedMix] = []
        switch savedOutcome {
        case .value(let list):
            loadedSaved = SavedMixRules.sorted(list)
        case .corrupted:
            broken.append(.savedMixes)
        case .missing, .unreadable:
            break
        }

        replaceImportedSounds(loadedImported)
        replaceUserData(mix: nil, savedMixes: loadedSaved, settings: loadedSettings)

        // Mix cuối: hỏng hoặc chưa có thì dùng bộ `lastSceneID`, rồi `sleep_deep`.
        var loadedMix: MixState?
        switch lastMixOutcome {
        case .value(let value):
            var restored = value
            restored.layers = sanitizedLayers(value.layers).layers
            loadedMix = restored
        case .corrupted:
            broken.append(.lastMix)
            rewrite.insert(.lastMix)
        case .missing, .unreadable:
            break
        }
        if loadedMix == nil, let scene = fallbackScene() {
            loadedMix = makeMix(from: scene).mix
        }
        if let loadedMix {
            replaceUserData(mix: loadedMix, savedMixes: nil, settings: nil)
        }

        wiring.isRestoring = false

        engine.setMaxVolume(settings.maxVolume)
        engine.setMixWithOthers(settings.mixWithOthers)
        engine.setEQ(mix.eq)
        mixChanged(edited: false)

        for file in rewrite {
            if file == .lastMix {
                saveLastMixNow()
            } else {
                persist(file)
            }
        }
        if !broken.isEmpty {
            showLaunchToast(AppText.dataBroken(broken))
        }
        AppLog.app.info("Loaded data: \(self.savedMixes.count) saved mixes, \(self.importedSounds.count) imported, \(self.mix.layers.count) layers")
    }

    private func loadStoreFile<T: Decodable>(_ type: T.Type, from file: StoreFile) -> StoreLoadOutcome<T> {
        guard let store else { return .missing }
        do {
            guard let value = try store.load(type, from: file) else { return .missing }
            return .value(value)
        } catch StoreError.corrupted(_) {
            AppLog.app.error("\(file.rawValue, privacy: .public) is corrupted; renamed to .broken")
            return .corrupted
        } catch {
            AppLog.app.error("\(file.rawValue, privacy: .public) unreadable: \(String(describing: error), privacy: .public)")
            wiring.readOnlyFiles.insert(file)
            return .unreadable
        }
    }

    private func fallbackScene() -> ScenePreset? {
        if let id = settings.lastSceneID, let scene = scenes.first(where: { $0.id == id }) { return scene }
        return scenes.first { $0.id == "sleep_deep" } ?? scenes.first
    }

    // MARK: - Ghi

    /// Đưa bản hiện tại của một file vào hàng ghi (R-DATA-2). Không ghi khi đang nạp, khi là model mẫu,
    /// hoặc khi file đó đọc lỗi đĩa ở lần mở này.
    func persist(_ file: StoreFile) {
        guard let writer = wiring.writer, !wiring.isRestoring, !wiring.readOnlyFiles.contains(file) else { return }
        switch file {
        case .settings: writer.save(settings, to: file)
        case .savedMixes: writer.save(savedMixes, to: file)
        case .importedSounds: writer.save(importedSounds, to: file)
        case .lastMix: writer.save(mixForPersistence, to: file)
        }
    }

    /// Mix ghi vào last-mix.json: trong lúc Pomodoro nghỉ là mix tập trung (bộ âm nghỉ chỉ là tạm).
    var mixForPersistence: MixState { wiring.previousMix ?? mix }

    /// R-DATA-1: last-mix.json ghi 2 giây sau thay đổi cuối cùng.
    func scheduleLastMixSave() {
        guard wiring.writer != nil, !wiring.isRestoring else { return }
        wiring.lastMixDirty = true
        wiring.lastMixTimer?.invalidate()
        let timer = Timer(timeInterval: 2, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in self?.saveLastMixNow() }
        }
        RunLoop.main.add(timer, forMode: .common)
        wiring.lastMixTimer = timer
    }

    /// Ghi last-mix.json ngay (áp bộ âm, áp mix đã lưu, vào nền).
    func saveLastMixNow() {
        wiring.lastMixTimer?.invalidate()
        wiring.lastMixTimer = nil
        wiring.lastMixDirty = false
        persist(.lastMix)
    }

    /// R-W-4: ghi lỗi thì giữ dữ liệu trong bộ nhớ, báo `toast.saveFailed` tối đa một lần mỗi 10 phút.
    func handleStoreWriteResult(file: StoreFile, error: Error?) {
        guard let error else { return }
        AppLog.app.error("Saving \(file.rawValue, privacy: .public) failed: \(String(describing: error), privacy: .public)")
        if file == .lastMix { wiring.lastMixDirty = true }
        let now = Date()
        if let last = wiring.lastSaveFailedToastAt, now.timeIntervalSince(last) < 600 { return }
        wiring.lastSaveFailedToastAt = now
        showNotice(AppText.saveFailed)
    }

    /// Vào nền: ghi mix cuối ngay và xin thêm thời gian để hàng ghi chạy xong.
    func flushWritesForBackground() {
        if wiring.lastMixDirty || wiring.lastMixTimer != nil {
            saveLastMixNow()
        }
        guard let writer = wiring.writer else { return }
        endBackgroundSaveTask()
        wiring.backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "noize.store") { [weak self] in
            self?.endBackgroundSaveTask()
        }
        writer.whenIdle { [weak self] in
            self?.endBackgroundSaveTask()
        }
    }

    func endBackgroundSaveTask() {
        guard wiring.backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(wiring.backgroundTask)
        wiring.backgroundTask = .invalid
    }

    // MARK: - Toast lúc mở app và lúc ở nền

    /// Toast sau khi giao diện hiện xong (ToastHost chỉ thấy thay đổi sau khi đã gắn).
    func showLaunchToast(_ text: String) {
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            self?.showNotice(text)
        }
    }

    /// Hiện toast ngay nếu app đang ở trước, không thì giữ đến khi về trước.
    func showNotice(_ text: String) {
        if wiring.isSceneActive {
            toast = text
        } else {
            wiring.pendingNotice = text
        }
    }

    // MARK: - Sao lưu và khôi phục (F18)

    /// Ghi `BackupFile` (cài đặt, mix đã lưu, mix cuối; không có âm nhập) vào thư mục tạm.
    func writeBackupFile() throws -> URL {
        let backup = BackupFile(schemaVersion: BackupCodec.currentSchemaVersion, exportedAt: Date(),
                                settings: settings, savedMixes: savedMixes, lastMix: mixForPersistence)
        let data = try BackupCodec.encode(backup)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Backup", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(BackupCodec.fileName(for: backup.exportedAt))
        try data.write(to: url, options: .atomic)
        AppLog.app.info("Backup written: \(url.lastPathComponent, privacy: .public)")
        return url
    }

    /// Ngày xuất của file sao lưu, cho hộp `confirm.restore` trước khi khôi phục. Ném `BackupError` nếu file không hợp lệ.
    func backupDate(of url: URL) throws -> Date {
        try readBackup(at: url).exportedAt
    }

    /// Khôi phục: thay cài đặt, mix đã lưu, mix cuối; giữ âm nhập (R-F18-1…6).
    func restoreBackup(from url: URL) throws {
        let backup: BackupFile
        do {
            backup = try readBackup(at: url)
        } catch BackupError.tooNew {
            toast = AppText.restoreTooNew
            throw BackupError.tooNew
        } catch {
            toast = AppText.restoreInvalid
            throw BackupError.invalid
        }
        if isPlaying { pause() }                                       // R-F18-4
        wiring.previousMix = nil
        var restoredMix: MixState?
        if let lastMix = backup.lastMix {
            var value = lastMix
            value.layers = sanitizedLayers(lastMix.layers).layers
            restoredMix = value
        }
        replaceUserData(mix: restoredMix, savedMixes: SavedMixRules.sorted(backup.savedMixes),
                        settings: BackupCodec.restoredSettings(from: backup))
        engine.setEQ(mix.eq)
        mixChanged(edited: false)
        saveLastMixNow()
        toast = AppText.restoreDone
        AppLog.app.info("Backup restored: \(backup.savedMixes.count) saved mixes")
    }

    private func readBackup(at url: URL) throws -> BackupFile {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > BackupCodec.maxBytes {
            throw BackupError.invalid
        }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw BackupError.invalid
        }
        return try BackupCodec.decode(data)
    }

    // MARK: - Xóa toàn bộ dữ liệu

    /// Phần của `resetAllData()` đụng tới engine, phiên và file âm nhập; phần trạng thái do `resetAllData()` đặt lại.
    func eraseUserData() {
        if wiring.session != nil { cancelActiveSession() }
        wiring.previousMix = nil
        wiring.wantsPlayback = false
        engine.stop()
        playbackStateChanged(to: false)
        for sound in importedSounds {
            engine.unregisterImported(sound.id)
        }
        wiring.registeredImported.removeAll()
        wiring.readOnlyFiles.removeAll()
        if let directory = store?.importedDirectory,
           let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            for file in files {
                try? FileManager.default.removeItem(at: file)
            }
        }
        AppLog.app.info("All user data erased")
    }
}
