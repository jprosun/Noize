// Token màu của Noize (docs/02-GIAO-DIEN.md mục 3.1–3.3). Mọi màu tự đổi theo giao diện tối/sáng.

import SwiftUI
import UIKit

extension UIColor {
    /// Nhận "#RRGGBB" hoặc "#RRGGBBAA". Chuỗi sai định dạng cho màu trong suốt.
    convenience init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var value: UInt64 = 0
        guard Scanner(string: cleaned).scanHexInt64(&value) else {
            self.init(white: 0, alpha: 0)
            return
        }
        if cleaned.count == 8 {
            self.init(red: CGFloat((value >> 24) & 0xFF) / 255,
                      green: CGFloat((value >> 16) & 0xFF) / 255,
                      blue: CGFloat((value >> 8) & 0xFF) / 255,
                      alpha: CGFloat(value & 0xFF) / 255)
        } else if cleaned.count == 6 {
            self.init(red: CGFloat((value >> 16) & 0xFF) / 255,
                      green: CGFloat((value >> 8) & 0xFF) / 255,
                      blue: CGFloat(value & 0xFF) / 255,
                      alpha: 1)
        } else {
            self.init(white: 0, alpha: 0)
        }
    }
}

extension Color {
    /// Màu cố định từ hex ("#RRGGBB" hoặc "#RRGGBBAA"), dùng cho màu bộ âm, mix đã lưu.
    init(hex: String) {
        self.init(UIColor(hex: hex))
    }

    /// Màu tự đổi theo giao diện tối/sáng.
    init(dark: String, light: String) {
        self.init(UIColor { trait in
            trait.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light)
        })
    }
}

enum NoizeColor {
    // Nền
    static let bgTop = Color(dark: "#0A0E1F", light: "#F7F8FC")
    static let bgMid = Color(dark: "#121836", light: "#F1F2F9")
    static let bgBottom = Color(dark: "#151B38", light: "#ECEEF7")
    static let glowTop = Color(dark: "#5C60DC8C", light: "#4F5BD51F")
    static let glowBottom = Color(dark: "#5EEAD41A", light: "#0E9F8E14")

    // Bề mặt
    static let surface = Color(dark: "#FFFFFF0F", light: "#FFFFFF")
    static let surfaceFloating = Color(dark: "#1E2346B8", light: "#FFFFFFD9")
    static let surfaceSolid = Color(dark: "#1B2040", light: "#FFFFFF")
    static let border = Color(dark: "#FFFFFF17", light: "#1C203314")
    /// Nền đặc của điểm EQ, núm, ô nhập trong khay.
    static let surfaceDot = Color(dark: "#141A3A", light: "#FFFFFF")

    // Chữ
    static let textPrimary = Color(dark: "#EEF0FF", light: "#1C2033")
    static let textSecondary = Color(dark: "#9AA3C7", light: "#666D86")
    /// Chỉ cho chữ gợi ý trong ô nhập, không cho nội dung phải đọc.
    static let textTertiary = Color(dark: "#6B7398", light: "#8A90A8")
    /// Tên ô âm khi chưa phát.
    static let tileText = Color(dark: "#D9DDF5", light: "#1C2033")

    // Nhấn và trạng thái
    static let accent = Color(dark: "#8C9BFF", light: "#4F5BD5")
    static let accentPressed = Color(dark: "#7A89F5", light: "#4350C4")
    static let onAccent = Color(dark: "#0E1330", light: "#FFFFFF")
    static let playing = Color(dark: "#6EE7D8", light: "#0E9F8E")
    static let warning = Color(dark: "#FFB86B", light: "#C26A00")
    static let error = Color(dark: "#FF7A85", light: "#D92D3A")

    // Chip lọc đang chọn
    static let chipSelectedBg = Color(dark: "#EEF0FF", light: "#1C2033")
    static let chipSelectedText = Color(dark: "#141936", light: "#FFFFFF")

    static let sleepRed = Color(hex: "#FF6B4A")
    static let scrim = Color(dark: "#04061099", light: "#1C203333")

    // Phụ trợ cho thành phần (giá trị theo mục 4)
    /// Rãnh thanh trượt.
    static let track = Color(dark: "#FFFFFF1F", light: "#1C20331A")
    /// Nền điều khiển phân đoạn.
    static let controlFill = Color(dark: "#FFFFFF12", light: "#1C20330D")
    /// Vòng nền của PlayButton, TimerRing.
    static let ringTrack = Color(dark: "#FFFFFF14", light: "#1C203314")
    /// Bóng của thẻ kính (chỉ có ở giao diện sáng).
    static let cardShadow = Color(dark: "#00000000", light: "#1C203314")

    // MARK: Màu nhóm âm (3.2)

    private static let categoryTable: [String: (dark: String, light: String)] = [
        "noise": ("#A78BFA", "#7C3AED"),
        "rain": ("#60A5FA", "#2563EB"),
        "water": ("#2DD4BF", "#0D9488"),
        "wind_fire": ("#FB923C", "#EA580C"),
        "nature": ("#4ADE80", "#16A34A"),
        "home": ("#38BDF8", "#0284C7"),
        "travel": ("#FACC15", "#CA8A04"),
        "meditation": ("#E9C46A", "#B7791F"),
        "frequency": ("#F472B6", "#DB2777"),
        "baby": ("#FDA4AF", "#E11D48"),
        "imported": ("#94A3B8", "#64748B")
    ]

    /// Màu của nhóm âm theo `SoundCategory.id`; id lạ dùng `accent`. Âm nhập dùng id "imported".
    static func category(_ id: String) -> Color {
        guard let pair = categoryTable[id] else { return accent }
        return Color(dark: pair.dark, light: pair.light)
    }

    // MARK: Mix đã lưu và ô màu tiếng ồn (3.3)

    /// 12 màu cho `SavedMix.colorHex`, theo thứ tự hiện trong bộ chọn.
    static let savedMixPalette: [String] = [
        "#8C9BFF", "#6EE7D8", "#A78BFA", "#F472B6", "#FB923C", "#FACC15",
        "#4ADE80", "#38BDF8", "#F87171", "#E9C46A", "#94A3B8", "#FDA4AF"
    ]

    private static let noiseSwatches: [String: String] = [
        "white": "#F5F5F5", "pink": "#F9A8D4", "brown": "#B7793E", "grey": "#9CA3AF", "blue": "#60A5FA",
        "violet": "#A78BFA", "green": "#4ADE80", "deep": "#8B5E3C", "soft": "#FBCFE8"
    ]

    /// Viền ô màu tiếng ồn: trắng mờ ở nền tối, xám xanh đậm ở nền sáng để ô "Trắng" (#F5F5F5) còn thấy trên thẻ trắng.
    static let swatchBorder = Color(dark: "#FFFFFF33", light: "#1C203359")

    /// Màu ô tròn của 9 âm nhóm `noise`; nil với âm khác.
    static func noiseSwatch(soundID: String) -> Color? {
        guard let hex = noiseSwatches[soundID] else { return nil }
        return Color(hex: hex)
    }

    // MARK: Gradient chung

    /// Gradient tròn của nút Phát (tâm 35% ngang, 28% dọc).
    static func playGradient(diameter: CGFloat) -> RadialGradient {
        RadialGradient(
            gradient: Gradient(stops: [
                .init(color: Color(hex: "#B3BCFF"), location: 0),
                .init(color: Color(hex: "#8391FF"), location: 0.38),
                .init(color: Color(hex: "#5A4CE4"), location: 1)
            ]),
            center: UnitPoint(x: 0.35, y: 0.28),
            startRadius: 0,
            endRadius: diameter * 0.85)
    }

    /// Gradient vòng tiến độ của nút Phát.
    static let progressGradient = LinearGradient(
        colors: [Color(hex: "#6EE7D8"), Color(hex: "#8C9BFF")],
        startPoint: .topLeading, endPoint: .bottomTrailing)
}
