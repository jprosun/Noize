import Foundation

/// Chuỗi xử lý của một lớp:
/// generator → cắt trầm, cắt chói riêng lớp → âm lượng, pan, tắt tiếng (làm mượt) → độ "sống" → hiệu chỉnh độ to → fade tổng.
///
/// Chủ sở hữu: noize-dsp. Lead tạo bản tối thiểu này ở Đợt 0 (chỉ âm lượng, tắt tiếng, fade tổng) để dự án biên dịch được.
/// noize-dsp viết lại đầy đủ theo docs/03-AM-THANH.md, GIỮ NGUYÊN mọi API công khai bên dưới.
public final class LayerChain {
    public let generator: SoundGenerator
    public let sampleRate: Double
    private let shared: SharedEngineState
    private let calibration: Float
    private var volume: Float = 0.5
    private var muted = false
    private var removing = false

    public init(generator: SoundGenerator, sampleRate: Double, maxFrames: Int, calibrationGainDb: Float, shared: SharedEngineState) {
        self.generator = generator
        self.sampleRate = sampleRate
        self.shared = shared
        self.calibration = powf(10, calibrationGainDb / 20)
    }

    // MARK: Gọi từ luồng chính

    /// 0…1
    public func setVolume(_ value: Float) { volume = value }
    /// −1 (trái) … 1 (phải)
    public func setPan(_ value: Float) {}
    public func setMuted(_ value: Bool) { muted = value }
    /// 20…2000 Hz; 20 = tắt
    public func setLowCut(_ hz: Float) {}
    /// 200…20 000 Hz; 20 000 = tắt
    public func setHighCut(_ hz: Float) {}
    /// 0…1; 0 = tắt
    public func setAnimate(_ amount: Float) {}
    /// Chuyển tham số riêng của âm cho generator.
    public func setParameter(_ key: String, value: Float) { generator.setParameter(key, value: value) }
    /// Bắt đầu nhỏ dần để gỡ lớp. Khi xong, `isFinishedRemoving` thành true.
    public func beginRemoval(fadeSeconds: Float) {
        removing = true
        volume = 0
    }
    public var isFinishedRemoving: Bool { removing && volume == 0 }

    // MARK: Luồng render

    /// `sampleTime` là đồng hồ liên tục do `SharedEngineState.beginBlock` trả về cho khung đầu tiên của khối này.
    /// Pan là kiểu cân bằng: chỉ nhân hệ số cho từng kênh, không bao giờ trộn trái vào phải (giữ binaural).
    public func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int, sampleTime: Double) {
        generator.render(left: left, right: right, frameCount: frameCount)
        let gain = (muted ? 0 : volume) * calibration * shared.gain(atSample: sampleTime)
        for i in 0..<frameCount {
            left[i] *= gain
            right[i] *= gain
        }
    }
}
