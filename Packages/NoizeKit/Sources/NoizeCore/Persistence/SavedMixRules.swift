import Foundation

/// Quy tắc thuần cho mix đã lưu (F08): tên, biểu tượng, màu, giới hạn, thứ tự.
public enum SavedMixRules {
    public static let maxSaved = 100
    public static let maxNameLength = 40
    public static let defaultColorHex = "#8C9BFF"
    public static let fallbackSymbol = "waveform"
    public static let symbols = ["moon.zzz", "moon.stars", "bed.double", "cloud.rain", "drop", "flame", "leaf", "wind", "sun.max",
                                 "sparkles", "heart", "brain.head.profile", "book", "cup.and.saucer", "music.note", "headphones",
                                 "waveform", "bell", "figure.mind.and.body", "house", "car", "airplane", "tram", "star"]
    public static let colors = ["#8C9BFF", "#6EE7D8", "#A78BFA", "#60A5FA", "#4ADE80", "#FACC15", "#FB923C", "#F472B6"]

    /// Cắt khoảng trắng hai đầu; nil nếu rỗng hoặc dài quá 40 ký tự (R-F08-1).
    public static func normalizedName(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maxNameLength else { return nil }
        return trimmed
    }

    /// Gợi ý tên từ `mix.title`, bỏ hậu tố " (đã chỉnh)" và cắt còn 40 ký tự.
    public static func suggestedName(fromTitle title: String) -> String {
        var name = title
        let suffix = " (đã chỉnh)"
        if name.hasSuffix(suffix) { name = String(name.dropLast(suffix.count)) }
        return String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxNameLength))
    }

    public static func validSymbol(_ symbol: String) -> String { symbols.contains(symbol) ? symbol : fallbackSymbol }
    public static func validColor(_ hex: String) -> String { colors.contains(hex.uppercased()) ? hex.uppercased() : defaultColorHex }

    public static func canSave(currentCount: Int) -> Bool { currentCount < maxSaved }

    /// Danh sách theo `sortIndex` tăng dần.
    public static func sorted(_ mixes: [SavedMix]) -> [SavedMix] { mixes.sorted { $0.sortIndex < $1.sortIndex } }

    /// Đánh lại `sortIndex` 0…n−1 theo thứ tự mảng hiện tại (R-F08-9).
    public static func reindexed(_ mixes: [SavedMix]) -> [SavedMix] {
        var result = mixes
        for i in result.indices { result[i].sortIndex = i }
        return result
    }

    /// Kéo phần tử từ `source` tới `destination` (chỉ số của mảng đã sắp), rồi đánh lại `sortIndex`.
    public static func moved(_ mixes: [SavedMix], from source: Int, to destination: Int) -> [SavedMix] {
        var list = sorted(mixes)
        guard list.indices.contains(source) else { return reindexed(list) }
        let item = list.remove(at: source)
        list.insert(item, at: min(max(destination, 0), list.count))
        return reindexed(list)
    }

    /// Chèn lại mix đã xóa đúng vị trí cũ (hoàn tác, AC-F08-2).
    public static func restored(_ mix: SavedMix, at position: Int, into mixes: [SavedMix]) -> [SavedMix] {
        var list = sorted(mixes)
        list.insert(mix, at: min(max(position, 0), list.count))
        return reindexed(list)
    }

    /// Số lớp trỏ tới âm nhập không còn có (R-F08-10).
    public static func missingImportedCount(in mix: MixState, availableImportedIDs: Set<UUID>) -> Int {
        mix.layers.filter { layer in
            guard let id = layer.importedID else { return false }
            return !availableImportedIDs.contains(id)
        }.count
    }
}
