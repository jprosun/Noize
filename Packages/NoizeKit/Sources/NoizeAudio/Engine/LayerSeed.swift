import Foundation
import NoizeDSP

/// Seed ổn định cho bộ tạo âm của một lớp (docs/05-DU-LIEU.md, mục "Seed của lớp").
/// Cùng `soundID` và vị trí lớp thì luôn ra cùng seed, nên cùng mix luôn ra cùng chuỗi mẫu.
public enum LayerSeed {
    /// Vị trí lớp dùng cho nghe thử.
    public static let previewSlot = 100

    /// `fnv1a64(soundID) &+ UInt64(slot) &* 0x9E3779B97F4A7C15`.
    public static func make(soundID: String, slot: Int) -> UInt64 {
        fnv1a64(soundID) &+ UInt64(truncatingIfNeeded: slot) &* 0x9E37_79B9_7F4A_7C15
    }
}
