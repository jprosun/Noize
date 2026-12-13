import Foundation

/// Đọc khoan dung cho `AppSettings` (R-D-2, R-D-4): khóa vắng lấy mặc định, enum lạ bị bỏ thay vì làm hỏng cả file.
enum AppSettingsRepair {
    /// Trả JSON object đã vá: nền là `AppSettings()` mã hóa, phủ giá trị đọc được lên trên.
    static func repair(_ stored: [String: Any]) -> [String: Any] {
        var result: [String: Any] = [:]
        if let data = try? StoreCoding.makeEncoder().encode(AppSettings()),
           let defaults = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            result = defaults
        }
        for (key, value) in stored where !(value is NSNull) { result[key] = value }

        if let raw = stored["purposes"] as? [Any] {
            var seen = Set<String>()
            result["purposes"] = raw.compactMap { item -> String? in
                guard let s = item as? String, Purpose(rawValue: s) != nil, seen.insert(s).inserted else { return nil }
                return s
            }
        }
        if let theme = stored["theme"] as? String, ThemeChoice(rawValue: theme) == nil {
            result["theme"] = ThemeChoice.dark.rawValue
        }
        return result
    }

    static func decode(fromObject object: Any) throws -> AppSettings {
        guard let dict = object as? [String: Any] else { throw CocoaError(.coderReadCorrupt) }
        let data = try JSONSerialization.data(withJSONObject: repair(dict))
        return try StoreCoding.makeDecoder().decode(AppSettings.self, from: data)
    }
}
