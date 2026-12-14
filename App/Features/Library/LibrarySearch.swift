// Tìm kiếm trong thư viện âm (docs/01 R-F02-3, R-F02-4; docs/02 mục 6.2).
// Không phân biệt hoa thường và dấu; "đ" tính như "d". Thứ tự: tên bắt đầu bằng chuỗi tìm, tên chứa chuỗi tìm,
// rồi mô tả / tên nhóm / nhãn mục đích; cùng hạng giữ thứ tự catalog.

import Foundation
import NoizeCore

enum LibrarySearch {
    /// Nhãn tiếng Việt của thẻ `tags` trong catalog.
    static let tagLabels: [String: String] = [
        "sleep": "ngủ", "focus": "tập trung", "relax": "thư giãn",
        "meditate": "thiền", "mask": "che ồn", "baby": "ru bé"
    ]

    static let importedGroupName = "Của bạn"

    /// Chuẩn hóa để so khớp: "đ" → "d", bỏ dấu, bỏ phân biệt hoa thường và độ rộng ký tự.
    static func fold(_ text: String) -> String {
        text
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "D")
            .folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive],
                     locale: Locale(identifier: "vi_VN"))
    }

    /// Chuỗi tìm đã cắt khoảng trắng và chuẩn hóa; rỗng nghĩa là không lọc.
    static func normalizedQuery(_ raw: String) -> String {
        fold(raw.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Âm trong catalog khớp chuỗi tìm, đã xếp hạng. Chuỗi rỗng trả toàn bộ theo thứ tự catalog.
    static func results(query: String, sounds: [SoundDefinition], categories: [SoundCategory]) -> [SoundDefinition] {
        let needle = normalizedQuery(query)
        guard !needle.isEmpty else { return sounds }
        let categoryNames = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, fold($0.name)) })

        var ranked: [(rank: Int, index: Int, sound: SoundDefinition)] = []
        for (index, sound) in sounds.enumerated() {
            let name = fold(sound.name)
            if name.hasPrefix(needle) {
                ranked.append((0, index, sound))
            } else if name.contains(needle) {
                ranked.append((1, index, sound))
            } else {
                var fields = [fold(sound.description)]
                if let category = categoryNames[sound.category] { fields.append(category) }
                fields.append(contentsOf: sound.tags.compactMap { tagLabels[$0] }.map(fold))
                if fields.contains(where: { $0.contains(needle) }) {
                    ranked.append((2, index, sound))
                }
            }
        }
        ranked.sort { ($0.rank, $0.index) < ($1.rank, $1.index) }
        return ranked.map(\.sound)
    }

    /// Âm nhập khớp chuỗi tìm (theo tên hoặc tên nhóm "Của bạn"), giữ thứ tự đưa vào.
    static func importedResults(query: String, imported: [ImportedSound]) -> [ImportedSound] {
        let needle = normalizedQuery(query)
        guard !needle.isEmpty else { return imported }
        let group = fold(importedGroupName)
        return imported.filter { fold($0.name).contains(needle) || group.contains(needle) }
    }
}
