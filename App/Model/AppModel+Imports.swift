// Chủ sở hữu: lead. Nhập âm của bạn (F15): fileImporter → ImportedSoundManager (noize-core) → engine.registerImported.

import Foundation
import NoizeCore
import NoizeAudio

/// Kết quả chép file trên luồng nền, chỉ gồm giá trị Sendable.
private struct ImportOutcome: Sendable {
    var imported: [ImportedSound]
    var errors: [ImportError]
}

extension AppModel {

    /// Nhập tối đa 10 file một lần. Chép file ngoài main (R-F15-9), kiểm định dạng và giới hạn (R-F15-1…5),
    /// đăng ký với engine, thêm vào `importedSounds` (ghi imported-sounds.json ngay), một toast tổng.
    func importSounds(from urls: [URL]) async {
        guard !urls.isEmpty else { return }
        guard importedSounds.count < ImportedSoundManager.maxSounds else {
            toast = AppText.maxImported                                 // R-F15-4
            return
        }
        guard let store else {
            toast = AppText.importUnsupported
            return
        }
        let directory = store.importedDirectory
        let existing = importedSounds
        let sources = Array(urls.prefix(ImportedSoundManager.maxBatch))
        let accessing = sources.map { $0.startAccessingSecurityScopedResource() }
        defer {
            for (url, granted) in zip(sources, accessing) where granted {
                url.stopAccessingSecurityScopedResource()
            }
        }

        let outcome = await Task.detached(priority: .userInitiated) { () -> ImportOutcome in
            let manager = ImportedSoundManager(directory: directory)
            let batch = manager.importFiles(sources, existing: existing, durationOf: AudioFileInfo.duration(of:))
            return ImportOutcome(imported: batch.imported, errors: batch.failures.map(\.error))
        }.value

        var added: [ImportedSound] = []
        var errors = outcome.errors
        for var sound in outcome.imported {
            let fileURL = directory.appendingPathComponent(sound.fileName)
            // Danh sách có thể đã đổi trong lúc chép (nhập song song, xóa).
            guard importedSounds.count < ImportedSoundManager.maxSounds else {
                try? FileManager.default.removeItem(at: fileURL)
                errors.append(.limitReached)
                continue
            }
            if importedSounds.contains(where: { $0.name == sound.name }) {
                sound.name = ImportedSoundManager.uniqueName(base: sound.name, existingNames: importedSounds.map(\.name))
            }
            do {
                try engine.registerImported(sound, fileURL: fileURL)
                wiring.registeredImported.insert(sound.id)
            } catch {
                AppLog.app.error("Engine rejected import \(sound.fileName, privacy: .public): \(String(describing: error), privacy: .public)")
                try? FileManager.default.removeItem(at: fileURL)
                errors.append(.unsupported)
                continue
            }
            replaceImportedSounds(importedSounds + [sound])
            added.append(sound)
        }
        AppLog.app.info("Import: \(added.count) added, \(errors.count) skipped")
        if let message = importToast(added: added, errors: errors) {
            toast = message
        }
    }

    private func importToast(added: [ImportedSound], errors: [ImportError]) -> String? {
        if added.isEmpty {
            return errors.first.map(AppText.importError)
        }
        if errors.isEmpty && added.count == 1, let sound = added.first {
            return AppText.importDone(name: sound.name)
        }
        return AppText.importPartial(imported: added.count, skipped: errors.count)
    }

    /// Đăng ký âm nhập với engine lần đầu cần tới (thêm lớp, áp mix, nghe thử). Model mẫu (không có store): luôn true.
    @discardableResult
    func registerImportedIfNeeded(_ id: UUID) -> Bool {
        guard let store else { return true }
        if wiring.registeredImported.contains(id) { return true }
        guard let sound = importedSounds.first(where: { $0.id == id }) else { return false }
        do {
            try engine.registerImported(sound, fileURL: store.importedDirectory.appendingPathComponent(sound.fileName))
            wiring.registeredImported.insert(id)
            return true
        } catch {
            AppLog.app.error("registerImported failed for \(sound.fileName, privacy: .public): \(String(describing: error), privacy: .public)")
            return false
        }
    }

    func ensureImportedRegistered(for layers: [LayerState]) {
        for layer in layers {
            if let id = layer.importedID { registerImportedIfNeeded(id) }
        }
    }

    /// Xóa file trên đĩa của âm nhập đã bị xóa khỏi danh sách (R-F15-7).
    func deleteImportedFile(_ sound: ImportedSound) {
        wiring.registeredImported.remove(sound.id)
        guard let store else { return }
        ImportedSoundManager(store: store).delete(sound)
    }
}
