// Chủ sở hữu: lead. Đọc thời lượng file âm nhập cho ImportedSoundManager (R-F15-1).

import AVFoundation

enum AudioFileInfo {
    /// Thời lượng (giây) nếu `AVAudioFile` mở được file; nil nếu không đọc được (file hỏng, sai định dạng).
    static func duration(of url: URL) -> Double? {
        guard let file = try? AVAudioFile(forReading: url) else { return nil }
        let rate = file.processingFormat.sampleRate
        guard rate > 0, file.length > 0 else { return nil }
        return Double(file.length) / rate
    }
}
