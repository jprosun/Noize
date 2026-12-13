// HỢP ĐỒNG PHIÊN — chủ sở hữu: lead. noize-core hiện thực bốn máy trạng thái trong Sources/NoizeCore/Sessions/.
// Máy trạng thái là logic thuần: nhận thời điểm `now` từ ngoài vào, không tự hẹn giờ, không gọi engine.
// AppModel gọi `tick` 4 lần mỗi giây khi có phiên và chuyển các SessionEvent thành lệnh cho engine và UI.

import Foundation

public enum BreathPhase: String, Codable, Sendable {
    case inhale, holdIn, exhale, holdOut
}

public enum SessionEvent: Equatable, Sendable {
    /// Hẹn giờ ngủ: bảo engine lên lịch nhỏ dần (engine tự chạy theo đồng hồ mẫu kể cả khi khóa máy).
    case scheduleFadeOut(afterSeconds: Double, durationSeconds: Double)
    case cancelFadeOut
    /// Lên lịch chuông trước (thiền, Pomodoro). Engine phát đúng giờ kể cả khi khóa máy.
    case scheduleBell(BellKind, strikes: Int, afterSeconds: Double)
    case cancelBells
    /// Pomodoro: chuyển sang bộ âm nghỉ, rồi trả lại mix lúc trước.
    case switchToScene(id: String)
    case restorePreviousMix
    /// Nhãn pha mới để hiện trên màn hình: "Tập trung", "Nghỉ ngắn", "Hít vào"...
    case phaseChanged(label: String)
    /// Bài thở: phát âm báo và rung ở đầu mỗi pha.
    case breathCue(BreathPhase)
    /// Phiên kết thúc tự nhiên (không phải bị hủy).
    case finished
}

public struct SessionSnapshot: Equatable, Sendable {
    public var kind: SessionKind
    public var title: String
    public var phaseLabel: String
    public var remainingSeconds: Double?        // nil = không giới hạn
    public var progress: Double                 // 0…1 cho vòng quanh nút Phát
    public var isPaused: Bool
    public var cycle: Int?                      // Pomodoro: chu kỳ hiện tại, đếm từ 1
    public var totalCycles: Int?
    public var breathPhase: BreathPhase?
    public var breathPhaseProgress: Double?     // 0…1 trong pha thở hiện tại

    public init(kind: SessionKind, title: String, phaseLabel: String, remainingSeconds: Double?, progress: Double,
                isPaused: Bool, cycle: Int? = nil, totalCycles: Int? = nil,
                breathPhase: BreathPhase? = nil, breathPhaseProgress: Double? = nil) {
        self.kind = kind
        self.title = title
        self.phaseLabel = phaseLabel
        self.remainingSeconds = remainingSeconds
        self.progress = progress
        self.isPaused = isPaused
        self.cycle = cycle
        self.totalCycles = totalCycles
        self.breathPhase = breathPhase
        self.breathPhaseProgress = breathPhaseProgress
    }
}

/// Hiện thực: SleepSession, PomodoroSession, MeditationSession, BreathingSession (noize-core).
public protocol SessionMachine {
    var kind: SessionKind { get }
    var isFinished: Bool { get }
    mutating func start(at now: Date) -> [SessionEvent]
    mutating func tick(now: Date) -> [SessionEvent]
    mutating func pause(at now: Date) -> [SessionEvent]
    mutating func resume(at now: Date) -> [SessionEvent]
    mutating func cancel(at now: Date) -> [SessionEvent]
    /// Bỏ qua pha hiện tại (Pomodoro: sang pha kế). Hẹn giờ ngủ, thiền, thở trả mảng rỗng.
    mutating func skipPhase(at now: Date) -> [SessionEvent]
    func snapshot(now: Date) -> SessionSnapshot
}
