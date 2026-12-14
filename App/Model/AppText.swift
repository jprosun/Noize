// Chủ sở hữu: lead. Chuỗi toast AppModel đặt, đúng bảng "Chuỗi văn bản" cuối docs/01-NGHIEP-VU.md.

import NoizeCore

enum AppText {
    static let defaultMixTitle = "Mix của bạn"

    static let emptyMix = "Chưa có âm nào. Chọn một âm trong tab Âm thanh hoặc một bộ âm."
    static let playFailed = "Không phát được âm thanh. Thử lại sau vài giây."
    static let layerFailed = "Không thêm được âm này. Thử bỏ bớt lớp khác."
    static let missingSound = "Có âm không còn trên máy nên đã được bỏ qua."
    static let maxSaved = "Đã đủ 100 mix. Xóa bớt để lưu mix mới."
    static let emptyMixSave = "Mix đang trống, chưa có gì để lưu."
    static let saveFailed = "Không lưu được. Máy có thể đã hết dung lượng."
    static let headphonesUnplugged = "Đã tạm dừng vì tai nghe bị ngắt."
    static let interrupted = "Âm đã dừng do cuộc gọi hoặc ứng dụng khác."
    static let otherAudio = "Noize đã dừng vì ứng dụng khác đang phát. Bật “Phát cùng nhạc khác” trong Cài đặt để phát song song."
    static let breathingDone = "Đã xong bài thở."
    static let maxImported = "Đã đủ 50 âm của bạn. Xóa bớt để nhập thêm."
    static let importUnsupported = "Không đọc được file này. Hãy dùng mp3, m4a, wav, aiff hoặc caf."
    static let importTooLarge = "File lớn hơn 200 MB nên không nhập được."
    static let importTooShort = "File ngắn hơn 4 giây nên không nhập được."
    static let importTooLong = "File dài hơn 60 phút nên không nhập được."
    static let importNoSpace = "iPhone đã hết dung lượng, chưa nhập được file."
    static let restoreDone = "Đã khôi phục từ bản sao lưu."
    static let restoreInvalid = "File này không phải bản sao lưu của Noize."
    static let restoreTooNew = "Bản sao lưu được tạo từ phiên bản Noize mới hơn. Hãy cập nhật app."
    static let catalogError = "Không đọc được thư viện âm. Hãy cài lại app."

    static func pomodoroDone(cycles: Int) -> String { "Xong \(cycles) chu kỳ tập trung." }
    static func meditationDone(minutes: Int) -> String { "Đã xong \(minutes) phút thiền." }
    static func importDone(name: String) -> String { "Đã thêm “\(name)” vào Của bạn." }
    static func importPartial(imported: Int, skipped: Int) -> String {
        "Đã nhập \(imported) file, bỏ qua \(skipped) file không hợp lệ."
    }

    /// `toast.dataBroken` cho một hay nhiều phần dữ liệu đọc lỗi.
    static func dataBroken(_ files: [StoreFile]) -> String {
        let names = files.map(partName)
        let list: String
        if names.count <= 1 {
            list = names.first ?? ""
        } else {
            list = names.dropLast().joined(separator: ", ") + " và " + (names.last ?? "")
        }
        return "Không đọc được \(list). Đã dùng mặc định; bản lỗi được giữ lại để kiểm tra."
    }

    static func importError(_ error: ImportError) -> String {
        switch error {
        case .unsupported: return importUnsupported
        case .tooLarge: return importTooLarge
        case .tooShort: return importTooShort
        case .tooLong: return importTooLong
        case .noSpace: return importNoSpace
        case .limitReached: return maxImported
        }
    }

    private static func partName(_ file: StoreFile) -> String {
        switch file {
        case .settings: return "cài đặt"
        case .savedMixes: return "mix đã lưu"
        case .lastMix: return "mix gần nhất"
        case .importedSounds: return "danh sách âm của bạn"
        }
    }
}
