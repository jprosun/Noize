import Foundation

/// Trạng thái dùng chung cho mọi lớp: đồng hồ mẫu liên tục, âm lượng tổng và fade tổng.
///
/// Chủ sở hữu: noize-dsp. Lead tạo bản tối thiểu này ở Đợt 0 để cả dự án biên dịch được.
/// noize-dsp viết lại đầy đủ theo docs/03-AM-THANH.md mục 8 (seqlock dùng CNoizeAtomics, đồng hồ liên tục
/// qua các lần engine khởi động lại, đường cong fade cảm nhận), GIỮ NGUYÊN mọi API công khai bên dưới.
public final class SharedEngineState {
    public let sampleRate: Double

    // [0] masterGain, [1] fadeFrom, [2] fadeTo, [3] fadeStartSample, [4] fadeLengthSamples,
    // [5] fadeActive (0/1), [6] reachedZero (0/1), [7] currentSampleTime, [8] currentFadeLevel,
    // [9] lastRawSampleTime, [10] clockOffset
    private let store: UnsafeMutablePointer<Double>

    public init(sampleRate: Double) {
        self.sampleRate = sampleRate
        store = UnsafeMutablePointer<Double>.allocate(capacity: 12)
        store.initialize(repeating: 0, count: 12)
        store[0] = 1
        store[2] = 1
        store[8] = 1
        store[9] = -1
    }

    deinit {
        store.deallocate()
    }

    // MARK: Luồng render

    /// Gọi ở đầu mỗi khối render (docs/03 mục 8). Mọi node gọi được: cùng `rawSampleTime` thì kết quả như nhau.
    /// Nhận `mSampleTime` thô của AVAudioSourceNode, trả về đồng hồ liên tục (không lùi khi engine khởi động lại).
    public func beginBlock(rawSampleTime: Double, frameCount: Int) -> Double {
        if store[9] >= 0 && rawSampleTime < store[9] {
            // Engine vừa khởi động lại: mSampleTime về gần 0. Giữ đồng hồ chạy tiếp.
            store[10] = store[7] - rawSampleTime
        }
        store[9] = rawSampleTime
        let continuous = rawSampleTime + store[10]
        store[7] = continuous + Double(frameCount)
        return continuous
    }

    /// Hệ số (fade × âm lượng tổng) tại mẫu `sample` của đồng hồ liên tục.
    @inline(__always)
    public func gain(atSample sample: Double) -> Float {
        var fade = store[2]
        if store[5] == 1 {
            let t = (sample - store[3]) / store[4]
            if t <= 0 {
                fade = store[1]
            } else if t >= 1 {
                fade = store[2]
                if store[2] == 0 { store[6] = 1 }
            } else {
                fade = store[1] + (store[2] - store[1]) * t
            }
        }
        store[8] = fade
        return Float(fade * store[0])
    }

    // MARK: Luồng khác đọc

    /// Mẫu cuối cùng đã render theo đồng hồ liên tục; dùng để lên lịch fade và chuông.
    public var currentSampleTime: Double { store[7] }

    /// Mức fade hiện tại 0…1 (chưa nhân âm lượng tổng).
    public var currentFadeLevel: Float { Float(store[8]) }

    // MARK: Luồng chính

    /// Âm lượng tổng đã nhân giới hạn an toàn, 0…1.
    public func setMasterGain(_ gain: Float) {
        store[0] = Double(gain)
    }

    /// Lên lịch fade từ `from` tới `to`, bắt đầu ở mẫu `startSample` (đồng hồ liên tục), dài `lengthSamples` mẫu.
    public func scheduleFade(from: Float, to: Float, startSample: Double, lengthSamples: Double) {
        store[5] = 0
        store[1] = Double(from)
        store[2] = Double(to)
        store[3] = startSample
        store[4] = Swift.max(1, lengthSamples)
        store[6] = 0
        store[5] = 1
    }

    /// Hủy fade đang chờ hoặc đang chạy, giữ ở mức `gain`.
    public func cancelFade(holdAt gain: Float) {
        store[5] = 0
        store[2] = Double(gain)
    }

    /// Fade về 0 đã xong chưa. Đọc xong tự xóa cờ.
    public func consumeReachedZero() -> Bool {
        if store[6] == 1 {
            store[6] = 0
            return true
        }
        return false
    }
}
