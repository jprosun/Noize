// HỢP ĐỒNG — chủ sở hữu: lead. Agent khác chỉ đọc; muốn đổi thì ghi docs/CONTRACT-CHANGES.md.
// Soạn khi chưa có Xcode để biên dịch thử: ở Đợt 0 lead biên dịch, sửa lỗi cú pháp, giữ nguyên tên và ý nghĩa.

import Foundation

/// Loại bộ máy tạo âm. `rawValue` trùng trường "engine" trong NoizeCore/Resources/catalog.json.
public enum EngineKind: String, CaseIterable, Sendable {
    case noise, rain, thunder, water, waves, drips, underwater, wind, fire
    case insects, frogs, birds, purr, heartbeat, motor, train, ticks, typing, babble, city, shush
    case bell, chimes, drone, pluck, tone
}

/// Cấu hình để tạo một bộ tạo âm.
/// `params` đã gộp theo thứ tự: mặc định của engine, giá trị của âm trong catalog, ghi đè của người dùng.
public struct GeneratorConfig: Sendable {
    public let sampleRate: Double
    public let seed: UInt64
    public let variant: String
    public let params: [String: Float]

    public init(sampleRate: Double, seed: UInt64, variant: String, params: [String: Float]) {
        self.sampleRate = sampleRate
        self.seed = seed
        self.variant = variant
        self.params = params
    }

    /// Đọc một tham số lúc khởi tạo. Không gọi trong `render`.
    public func value(_ key: String, _ fallback: Float) -> Float {
        params[key] ?? fallback
    }
}

/// Bộ tạo âm thô của một lớp. `LayerChain` lo âm lượng, pan, cắt tần, fade; generator chỉ tạo âm.
///
/// Yêu cầu bắt buộc:
/// - `render` chạy trên luồng thời gian thực, tuân thủ luật trong docs/06-KIEN-TRUC.md.
/// - `render` GHI ĐÈ đúng `frameCount` mẫu vào `left` và `right` (không cộng dồn).
/// - Ở tham số mặc định: RMS khoảng −20 dBFS (âm tần số −26 dBFS), đỉnh không quá −1 dBFS (0,89).
///   Âm có khoảng lặng (sấm, cú, giọt nước...) đo RMS có cổng: khối 100 ms, bỏ khối dưới −50 dBFS.
///   Âm rất thưa (đồng hồ, gõ phím) lấy đỉnh −3 dBFS làm mục tiêu; `gainDb` trong catalog bù độ to cảm nhận.
/// - Âm liên tục, không lặp vòng; cùng seed và tham số thì ra cùng chuỗi mẫu.
/// - `setParameter` gọi từ luồng chính, chỉ với khóa có trong catalog; chỉ ghi giá trị đích vào ô nhớ cấp phát sẵn.
/// - `init(config:)` được phép cấp phát và luôn gọi ngoài luồng render.
/// - `config.variant` rỗng hoặc lạ: dùng biến thể đầu tiên của engine (thứ tự trong catalog.json), không được crash.
/// - Tham số thiếu trong `config.params`: dùng mặc định của engine trong catalog.json.
public protocol SoundGenerator: AnyObject {
    func setParameter(_ key: String, value: Float)
    func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int)
    func reset()
}
