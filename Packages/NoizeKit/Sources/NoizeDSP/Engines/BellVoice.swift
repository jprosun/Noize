import Foundation

/// Giọng chuông và âm báo dùng cho BellNode (chuông thiền, chuông Pomodoro, âm báo bài thở, nghe thử chuông).
/// Chủ sở hữu: noize-sound-tonal. Stub do lead tạo ở Đợt 0 (im lặng) để noize-engine biên dịch được.
/// Agent chủ viết lại theo docs/04c-AM-THIEN-VA-NHAC.md, giữ nguyên API công khai dưới đây.
public final class BellVoice {
    /// Mã loại chuông (khớp NoizeCore.BellKind: singing_bowl, temple_bell, gong, chime).
    public enum Kind {
        public static let singingBowl: Int32 = 0
        public static let templeBell: Int32 = 1
        public static let gong: Int32 = 2
        public static let chime: Int32 = 3
    }

    /// Mã âm báo (khớp NoizeAudio.CueSound: breatheIn, breatheOut, hold, tick).
    public enum Cue {
        public static let breatheIn: Int32 = 0
        public static let breatheOut: Int32 = 1
        public static let hold: Int32 = 2
        public static let tick: Int32 = 3
    }

    public let sampleRate: Double

    public init(sampleRate: Double) {
        self.sampleRate = sampleRate
    }

    /// Luồng render. kind: 0 singing_bowl, 1 temple_bell, 2 gong, 3 chime.
    public func strike(kind: Int32, velocity: Float) {}

    /// Luồng render. cue: 0 breatheIn, 1 breatheOut, 2 hold, 3 tick.
    public func cue(_ cue: Int32) {}

    /// Luồng render. CỘNG vào left, right (khác SoundGenerator là ghi đè).
    public func render(addingTo left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {}

    public var isSilent: Bool { true }
}
