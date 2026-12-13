import Foundation

/// Lỗi khi đọc file sao lưu; AppModel ánh xạ sang toast.
public enum BackupError: Error, Equatable {
    /// Không phải JSON, sai cấu trúc hoặc quá 5 MB: `toast.restoreInvalid`.
    case invalid
    /// `schemaVersion` lớn hơn bản app hiểu: `toast.restoreTooNew`.
    case tooNew
}

/// Mã hóa, giải mã và chuẩn hóa `BackupFile` (F18).
public enum BackupCodec {
    public static let currentSchemaVersion = 1
    /// Dung lượng tối đa khi khôi phục (docs/05, "Giới hạn").
    public static let maxBytes = 5 * 1024 * 1024

    public static func encode(_ backup: BackupFile) throws -> Data {
        try StoreCoding.makeEncoder().encode(backup)
    }

    public static func decode(_ data: Data) throws -> BackupFile {
        guard data.count <= maxBytes else { throw BackupError.invalid }
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw BackupError.invalid }
        if let version = root["schemaVersion"] as? Int, version > currentSchemaVersion { throw BackupError.tooNew }
        let decoder = StoreCoding.makeDecoder()
        if let backup = try? decoder.decode(BackupFile.self, from: data) { return backup }
        // Cài đặt có enum lạ hoặc thiếu khóa: vá rồi thử lại.
        var patched = root
        guard let settings = root["settings"], let fixed = try? AppSettingsRepair.decode(fromObject: settings),
              let fixedData = try? StoreCoding.makeEncoder().encode(fixed),
              let fixedObject = try? JSONSerialization.jsonObject(with: fixedData) else { throw BackupError.invalid }
        patched["settings"] = fixedObject
        guard let patchedData = try? JSONSerialization.data(withJSONObject: patched),
              let backup = try? decoder.decode(BackupFile.self, from: patchedData) else { throw BackupError.invalid }
        return backup
    }

    /// Áp dụng quy tắc khôi phục: cài đặt giữ `onboardingDone = true` dù file ghi gì (R-F18-6).
    public static func restoredSettings(from backup: BackupFile) -> AppSettings {
        var settings = backup.settings
        settings.onboardingDone = true
        return settings
    }

    /// `Noize-sao-luu-YYYYMMDD.json`, ngày theo múi giờ truyền vào (mặc định giờ máy).
    public static func fileName(for date: Date, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "Noize-sao-luu-%04d%02d%02d.json", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
