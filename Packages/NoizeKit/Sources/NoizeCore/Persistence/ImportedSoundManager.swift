import Foundation

/// Lý do không nhập được một file âm; AppModel ánh xạ sang toast.
public enum ImportError: Error, Equatable {
    case unsupported      // toast.importUnsupported
    case tooLarge         // toast.importTooLarge
    case tooShort         // toast.importTooShort
    case tooLong          // toast.importTooLong
    case noSpace          // toast.importNoSpace
    case limitReached     // toast.maxImported
}

/// Kết quả nhập nhiều file: các âm nhập được và lỗi từng file (R-F15, `toast.importPartial`).
public struct ImportBatchResult {
    public var imported: [ImportedSound] = []
    public var failures: [(source: URL, error: ImportError)] = []
}

/// Chép file âm nhập vào `Imported/`, đặt tên không trùng, kiểm giới hạn (F15). Chỉ dùng Foundation:
/// thời lượng và kiểm "mở được bằng AVAudioFile" do `durationOf` cung cấp (AppModel/NoizeAudio), trả nil nếu không đọc được.
public struct ImportedSoundManager {
    public static let allowedExtensions: Set<String> = ["mp3", "m4a", "wav", "aif", "aiff", "caf"]
    public static let maxFileBytes: Int64 = 200 * 1024 * 1024
    public static let minDurationSeconds: Double = 4
    public static let maxDurationSeconds: Double = 3600
    public static let maxSounds = 50
    public static let maxBatch = 10
    public static let maxNameLength = 40

    public let directory: URL
    private let fileManager = FileManager.default

    public init(directory: URL) { self.directory = directory }
    public init(store: PersistenceStoring) { self.directory = store.importedDirectory }

    // MARK: Tên

    /// Tên mặc định: tên file bỏ đuôi, cắt 40 ký tự; trùng thì thêm " (2)", " (3)"… (R-F15-5).
    public static func uniqueName(base: String, existingNames: [String]) -> String {
        let trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        let start = String((trimmed.isEmpty ? "Âm của bạn" : trimmed).prefix(maxNameLength))
        let taken = Set(existingNames)
        guard taken.contains(start) else { return start }
        var n = 2
        while true {
            let suffix = " (\(n))"
            let candidate = String(start.prefix(maxNameLength - suffix.count)) + suffix
            if !taken.contains(candidate) { return candidate }
            n += 1
        }
    }

    /// Tên do người dùng đặt: 1–40 ký tự sau khi cắt khoảng trắng; nil nếu không hợp lệ.
    public static func normalizedName(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maxNameLength else { return nil }
        return trimmed
    }

    // MARK: Nhập

    /// Nhập một file. Thất bại thì không để lại file thừa trong `Imported/`.
    public func importFile(from source: URL, existing: [ImportedSound], id: UUID = UUID(), now: Date = Date(),
                           durationOf: (URL) -> Double?) throws -> ImportedSound {
        guard existing.count < Self.maxSounds else { throw ImportError.limitReached }
        let ext = source.pathExtension.lowercased()
        guard Self.allowedExtensions.contains(ext) else { throw ImportError.unsupported }

        let size: Int64
        do {
            let attributes = try fileManager.attributesOfItem(atPath: source.path)
            size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
        } catch {
            throw ImportError.unsupported
        }
        guard size <= Self.maxFileBytes else { throw ImportError.tooLarge }

        do { try fileManager.createDirectory(at: directory, withIntermediateDirectories: true) } catch { throw map(error) }
        let fileName = "\(id.uuidString).\(ext)"
        let target = directory.appendingPathComponent(fileName)
        do {
            try fileManager.copyItem(at: source, to: target)
        } catch {
            try? fileManager.removeItem(at: target)
            throw map(error)
        }

        guard let duration = durationOf(target), duration.isFinite, duration > 0 else {
            try? fileManager.removeItem(at: target)
            throw ImportError.unsupported
        }
        if duration < Self.minDurationSeconds { try? fileManager.removeItem(at: target); throw ImportError.tooShort }
        if duration > Self.maxDurationSeconds { try? fileManager.removeItem(at: target); throw ImportError.tooLong }

        let stem = source.deletingPathExtension().lastPathComponent
        let name = Self.uniqueName(base: stem, existingNames: existing.map(\.name))
        return ImportedSound(id: id, name: name, fileName: fileName, durationSeconds: duration, addedAt: now)
    }

    /// Nhập tối đa 10 file một lần, giữ file tốt, gom lỗi từng file.
    public func importFiles(_ sources: [URL], existing: [ImportedSound], now: Date = Date(),
                            durationOf: (URL) -> Double?) -> ImportBatchResult {
        var result = ImportBatchResult()
        var current = existing
        for source in sources.prefix(Self.maxBatch) {
            do {
                let sound = try importFile(from: source, existing: current, now: now, durationOf: durationOf)
                result.imported.append(sound)
                current.append(sound)
            } catch let error as ImportError {
                result.failures.append((source, error))
            } catch {
                result.failures.append((source, .unsupported))
            }
        }
        return result
    }

    public func fileURL(for sound: ImportedSound) -> URL { directory.appendingPathComponent(sound.fileName) }

    /// Xóa file trên đĩa của một âm nhập (R-F15-7).
    public func delete(_ sound: ImportedSound) {
        try? fileManager.removeItem(at: fileURL(for: sound))
    }

    // MARK: Đồng bộ với đĩa

    /// Bỏ các mục mất file trên đĩa (R-F15-8).
    public func pruningMissing(_ sounds: [ImportedSound]) -> [ImportedSound] {
        sounds.filter { fileManager.fileExists(atPath: fileURL(for: $0).path) }
    }

    /// Dựng lại danh sách từ file trong `Imported/` khi `imported-sounds.json` hỏng; tên "Âm của bạn n".
    /// `durationOf` trả nil thì bỏ file đó.
    public func rebuildList(now: Date = Date(), durationOf: (URL) -> Double?) -> [ImportedSound] {
        guard let urls = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return [] }
        let sorted = urls.sorted { $0.lastPathComponent < $1.lastPathComponent }
        var result: [ImportedSound] = []
        for url in sorted {
            let ext = url.pathExtension.lowercased()
            guard Self.allowedExtensions.contains(ext),
                  let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent),
                  let duration = durationOf(url), duration > 0 else { continue }
            result.append(ImportedSound(id: id, name: "Âm của bạn \(result.count + 1)", fileName: url.lastPathComponent,
                                        durationSeconds: duration, addedAt: now))
        }
        return result
    }

    private func map(_ error: Error) -> ImportError {
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain && ns.code == NSFileWriteOutOfSpaceError { return .noSpace }
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError, underlying.domain == NSPOSIXErrorDomain, underlying.code == Int(ENOSPC) {
            return .noSpace
        }
        if ns.domain == NSPOSIXErrorDomain && ns.code == Int(ENOSPC) { return .noSpace }
        return .unsupported
    }
}
