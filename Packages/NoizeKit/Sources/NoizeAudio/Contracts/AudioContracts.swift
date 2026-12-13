// HỢP ĐỒNG BỘ MÁY ÂM THANH — chủ sở hữu: lead. noize-engine hiện thực `NoizeAudioEngine` trong Sources/NoizeAudio/Engine/.
// Chỉ AppModel gọi giao thức này. View không gọi thẳng engine.

import Foundation
import NoizeCore

public enum EngineEvent: Equatable, Sendable {
    case started                                 // gồm cả lệnh phát từ màn hình khóa: AppModel đồng bộ isPlaying
    case paused                                  // gồm cả lệnh dừng từ màn hình khóa
    case stopped
    case interruptionBegan                       // cuộc gọi, Siri, báo thức của máy
    case interruptionEnded(shouldResume: Bool)
    /// Gián đoạn mà lúc bắt đầu `AVAudioSession.isOtherAudioPlaying == true` (app khác phát nhạc). Gửi thay cho `.interruptionBegan`.
    case otherAudioTookOver
    case headphonesUnplugged                     // engine đã tự tạm dừng
    case routeChanged(headphones: Bool)          // đầu ra đổi; true = tai nghe có dây, AirPods, tai nghe Bluetooth
    case fadeOutCompleted                        // hẹn giờ ngủ xong; engine đã dừng
    case mediaServicesReset                      // engine đã tự dựng lại
    case failed(String)
}

/// Âm báo ngắn cho bài thở và Pomodoro. Đi qua BellNode, không qua EQ.
public enum CueSound: String, Sendable {
    case breatheIn, breatheOut, hold, tick
}

@MainActor
public protocol AudioEngineControlling: AnyObject {
    var isPlaying: Bool { get }
    /// true khi đầu ra hiện tại là tai nghe (để nhắc binaural khi đang ra loa ngoài).
    var isHeadphoneRoute: Bool { get }
    /// Luồng sự kiện cho AppModel. Một người nghe.
    var events: AsyncStream<EngineEvent> { get }

    /// Gọi một lần khi mở app, trước mọi lệnh khác.
    func prepare(catalog: Catalog) throws

    /// So khác với mix đang phát: lớp mới hiện dần 1 giây, lớp bị bỏ nhỏ dần 1 giây rồi gỡ,
    /// lớp giữ nguyên chỉ cập nhật tham số (có làm mượt). Gọi được cả khi đang dừng.
    /// Engine dùng `mix.title` cho Now Playing.
    func apply(_ mix: MixState)
    func updateLayer(_ layer: LayerState)
    func setLayerParameter(layerID: UUID, key: String, value: Double)
    func setMasterVolume(_ value: Double)        // 0…1, engine tự nhân với giới hạn an toàn
    func setMaxVolume(_ value: Double)           // giới hạn an toàn từ Cài đặt
    func setEQ(_ eq: EQSettings)

    func play(fadeInSeconds: Double) throws
    func pause(fadeOutSeconds: Double)
    func stop()

    /// Hẹn giờ ngủ: nhỏ dần bắt đầu sau `afterSeconds`, kéo dài `durationSeconds`, rồi dừng và gửi `.fadeOutCompleted`.
    func scheduleFadeOut(afterSeconds: Double, durationSeconds: Double)
    func cancelScheduledFadeOut()

    /// Chuông thiền, chuông Pomodoro, nghe thử chuông. Lên lịch theo đồng hồ mẫu; phát được cả khi mix đang dừng.
    func scheduleBell(_ kind: BellKind, strikes: Int, afterSeconds: Double)
    func cancelScheduledBells()
    func playCue(_ cue: CueSound)

    /// Thanh tiến độ trên màn hình khóa. nil = phát trực tiếp, không có thanh.
    func setNowPlayingProgress(elapsedSeconds: Double?, totalSeconds: Double?)

    /// Phổ cho đồ thị: 64 dải log từ 20 Hz đến 20 kHz, giá trị dB từ −90 đến 0. Chỉ tính khi đã bật.
    func setSpectrumEnabled(_ enabled: Bool)
    func currentSpectrum() -> [Float]

    /// Nghe thử một âm trong thư viện, không đụng tới mix: 6 giây (lên 0,5 giây, giữ 5 giây, xuống 0,5 giây).
    /// Mix đang phát bị hạ 10 dB trong lúc nghe thử. Mix đang dừng: engine tự chạy cho lần nghe thử rồi tự dừng, `isPlaying` không đổi.
    func preview(soundID: String, seconds: Double)
    func stopPreview()

    /// Âm người dùng nhập: engine mở file bằng AVAudioFile, đọc dần từ đĩa (không nạp cả file vào bộ nhớ),
    /// lặp vô hạn với đoạn trộn chồng 2 giây. Nhận file 4 giây đến 60 phút. Trả về độ dài file (giây).
    @discardableResult
    func registerImported(_ sound: ImportedSound, fileURL: URL) throws -> TimeInterval
    func unregisterImported(_ id: UUID)

    func setMixWithOthers(_ enabled: Bool)
}
