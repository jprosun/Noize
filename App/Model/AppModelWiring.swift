// Chủ sở hữu: lead. Trạng thái nội bộ của phần nối Đợt 3; không phải @Published, giao diện không đọc.

import UIKit
import NoizeCore

/// Hẹn giờ, tác vụ nền và cờ mà các extension của AppModel (App/Model/) dùng chung.
struct AppModelWiring {
    // Lưu trữ
    var writer: StoreWriter?
    /// true trong lúc nạp dữ liệu từ đĩa: `didSet` không ghi ngược lại.
    var isRestoring = false
    /// File đọc lỗi đĩa (không phải JSON hỏng): không ghi đè trong lần chạy này (docs/05 "Đọc file hỏng" mục 4).
    var readOnlyFiles: Set<StoreFile> = []
    var lastMixTimer: Timer?
    var lastMixDirty = false
    var lastSaveFailedToastAt: Date?
    var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    // Phiên
    var session: ActiveSession?
    var sessionTimer: Timer?
    /// Lần cuối đã gửi tiến độ phiên cho Now Playing (false = phát trực tiếp).
    var nowPlayingHasProgress = false
    /// Mix tập trung cất lại khi Pomodoro đổi sang bộ âm nghỉ (`switchToScene`), trả lại ở `restorePreviousMix`.
    var previousMix: MixState?
    /// Hẹn giờ ngủ đã hết giờ, đang chờ `.fadeOutCompleted` (R-F09-6).
    var awaitingSleepFadeCompletion = false
    var sleepFallbackTask: Task<Void, Never>?
    /// Hẹn giờ ngủ kết thúc khi Màn hình ngủ đang mở: trả lại tự khóa (R-F13-6).
    var sleepEndedOnScreen = false

    // Phát và sự kiện engine
    var eventTask: Task<Void, Never>?
    /// Người dùng muốn đang phát (để thử lại một lần khi engine báo lỗi, R-F01).
    var wantsPlayback = false
    var playRetryUsed = false
    var playRetryTask: Task<Void, Never>?
    var idleStopTask: Task<Void, Never>?
    var autoPauseTask: Task<Void, Never>?
    var interruptedWhilePlaying = false
    /// App khác chiếm âm thanh: không tự phát lại khi hết gián đoạn (R-F14-8).
    var suppressAutoResume = false
    var pauseNextAutoStart = false
    /// Lúc AppModel ra lệnh dừng: `.started` của lệnh phát trước đó đến sau mốc này là sự kiện cũ (race của engine).
    var lastPauseRequestAt: Date?
    /// Toast chờ đến khi app về trước (gián đoạn, rút tai nghe, phiên xong lúc ở nền).
    var pendingNotice: String?
    var isSceneActive = true
    /// AppModel đang giữ `isIdleTimerDisabled = true` cho Màn hình ngủ.
    var holdsIdleTimer = false

    // Âm nhập đã đăng ký với engine trong lần chạy này (đăng ký lười khi cần).
    var registeredImported: Set<UUID> = []
}
