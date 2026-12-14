// Chủ sở hữu: lead. Phát/dừng, sự kiện engine (F01, F14), vòng đời app, giữ màn hình sáng ở Màn hình ngủ (F13).

import SwiftUI
import NoizeCore
import NoizeAudio

extension AppModel {

    // MARK: - Phát và dừng (F01)

    func startPlayback(isRetry: Bool) {
        if isPlaying && engine.isPlaying {
            // R-F09-10: đang nhỏ dần theo hẹn giờ ngủ mà chạm Phát: máy trạng thái hủy rồi hẹn lại nhỏ dần.
            if wiring.session?.kind == .sleep { performSessionOperation(.resume) }
            return
        }
        guard !mix.layers.isEmpty else {
            toast = AppText.emptyMix                                    // R-F01-3
            return
        }
        if !isRetry { wiring.playRetryUsed = false }
        wiring.wantsPlayback = true
        wiring.suppressAutoResume = false
        wiring.pauseNextAutoStart = false
        do {
            try engine.play(fadeInSeconds: settings.fadeInSeconds)
            playbackStateChanged(to: true)
        } catch {
            AppLog.app.error("engine.play threw: \(String(describing: error), privacy: .public)")
            playbackStateChanged(to: false)
            handlePlayFailure()
        }
    }

    /// Một nguồn duy nhất đổi `isPlaying` (R-F01-11); hẹn giờ ngủ, hẹn dừng hẳn engine chạy theo.
    func playbackStateChanged(to playing: Bool) {
        guard playing != isPlaying else { return }
        setPlayingFlag(playing)
        if playing {
            wiring.autoPauseTask?.cancel()
            cancelIdleStop()
        } else {
            scheduleIdleStop()
        }
        sessionPlaybackChanged(playing: playing)
    }

    /// R-F01: engine không phát được thì thử lại một lần sau 1 giây; vẫn lỗi thì `toast.playFailed`.
    func handlePlayFailure() {
        if wiring.wantsPlayback && !wiring.playRetryUsed {
            wiring.playRetryUsed = true
            wiring.playRetryTask?.cancel()
            wiring.playRetryTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, let self, self.wiring.wantsPlayback, !self.isPlaying else { return }
                AppLog.app.notice("Retrying play")
                self.startPlayback(isRetry: true)
            }
        } else {
            wiring.playRetryUsed = false
            wiring.wantsPlayback = false
            toast = AppText.playFailed
        }
    }

    /// R-F01-4: bỏ lớp cuối khi đang phát: lớp nhỏ dần 1 giây rồi app chuyển sang Dừng.
    func scheduleAutoPauseIfEmpty() {
        guard mix.layers.isEmpty, isPlaying else { return }
        wiring.autoPauseTask?.cancel()
        wiring.autoPauseTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled, let self, self.mix.layers.isEmpty, self.isPlaying else { return }
            self.pause()
        }
    }

    /// R-F01-8: dừng quá 5 phút, không có Pomodoro hay thiền: dừng hẳn engine, nhả phiên âm thanh.
    func scheduleIdleStop() {
        wiring.idleStopTask?.cancel()
        wiring.idleStopTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000_000)
            guard !Task.isCancelled, let self, !self.isPlaying else { return }
            if let kind = self.wiring.session?.kind, kind == .pomodoro || kind == .meditation { return }
            AppLog.app.info("Idle for 5 minutes; stopping engine")
            self.engine.stop()
        }
    }

    func cancelIdleStop() {
        wiring.idleStopTask?.cancel()
        wiring.idleStopTask = nil
    }

    // MARK: - Sự kiện engine (F14)

    func startListeningToEngine() {
        let stream = engine.events
        wiring.eventTask?.cancel()
        wiring.eventTask = Task { @MainActor [weak self] in
            for await event in stream {
                guard let self else { return }
                self.handleEngineEvent(event)
            }
        }
    }

    /// `.started`/`.paused` có thể đến trễ sau lệnh mới hơn của người dùng, nên đọc `engine.isPlaying` lúc xử lý
    /// thay vì tin vào tên sự kiện (lệnh sau ghi đè lệnh trước, docs/01 F01).
    func handleEngineEvent(_ event: EngineEvent) {
        AppLog.app.debug("Engine event: \(String(describing: event), privacy: .public)")
        switch event {
        case .started:
            if wiring.pauseNextAutoStart {
                // R-F14-8: app khác đã chiếm âm thanh thì không tự phát lại khi hết gián đoạn.
                wiring.pauseNextAutoStart = false
                engine.pause(fadeOutSeconds: 0.05)
                playbackStateChanged(to: false)
                return
            }
            if !wiring.wantsPlayback, let pausedAt = wiring.lastPauseRequestAt, Date().timeIntervalSince(pausedAt) < 2 {
                // Dừng ngay sau khi phát: `.playing(true)` cũ từ core đã đè `engine.isPlaying` về true dù core sẽ dừng
                // (docs/CONTRACT-CHANGES.md). Ra lệnh dừng lại để cờ của engine và core khớp nhau.
                AppLog.app.notice("Ignoring stale engine start after a pause")
                engine.pause(fadeOutSeconds: 0.6)
                playbackStateChanged(to: false)
                return
            }
            wiring.playRetryUsed = false
            if engine.isPlaying {
                wiring.wantsPlayback = true
                playbackStateChanged(to: true)
            }
        case .paused, .stopped:
            if !engine.isPlaying {
                wiring.wantsPlayback = false
                playbackStateChanged(to: false)
            }
        case .interruptionBegan:
            wiring.interruptedWhilePlaying = isPlaying || wiring.interruptedWhilePlaying
            playbackStateChanged(to: false)                             // R-F14-4; hẹn giờ ngủ tạm dừng
        case .otherAudioTookOver:
            let wasPlaying = isPlaying
            wiring.interruptedWhilePlaying = false
            wiring.suppressAutoResume = true
            wiring.wantsPlayback = false
            playbackStateChanged(to: false)
            if wasPlaying { showNotice(AppText.otherAudio) }
        case .interruptionEnded(let shouldResume):
            if shouldResume {
                if wiring.suppressAutoResume { wiring.pauseNextAutoStart = true }
            } else if wiring.interruptedWhilePlaying {
                wiring.wantsPlayback = false
                showNotice(AppText.interrupted)                         // R-F14-5
            }
            wiring.interruptedWhilePlaying = false
            wiring.suppressAutoResume = false
        case .headphonesUnplugged:
            wiring.wantsPlayback = false
            playbackStateChanged(to: false)
            showNotice(AppText.headphonesUnplugged)                     // R-F14-6
        case .routeChanged(let headphones):
            setHeadphoneRoute(headphones)
        case .fadeOutCompleted:
            sleepFadeCompleted()
        case .mediaServicesReset:
            // Engine đã tự dựng lại đồ thị, lớp, EQ và lịch (docs/03 mục 13); đồng bộ lại cờ và cài đặt.
            AppLog.app.notice("Media services reset")
            engine.setMaxVolume(settings.maxVolume)
            engine.setMixWithOthers(settings.mixWithOthers)
            playbackStateChanged(to: engine.isPlaying)
        case .failed(let message):
            AppLog.app.error("Engine failed: \(message, privacy: .public)")
            playbackStateChanged(to: engine.isPlaying)
            if !engine.isPlaying { handlePlayFailure() }
        }
    }

    // MARK: - Vòng đời app

    func handleScenePhaseChange(_ phase: ScenePhase) {
        switch phase {
        case .active:
            wiring.isSceneActive = true
            if let notice = wiring.pendingNotice {
                wiring.pendingNotice = nil
                toast = notice
            }
            if wiring.session != nil { sessionTick() }
        case .background:
            wiring.isSceneActive = false
            flushWritesForBackground()                                  // R-DATA-1: lưu mix ngay khi vào nền
            if wiring.session?.kind == .breathing {                     // R-F12-9
                performSessionOperation(.pause)
            }
        case .inactive:
            break
        @unknown default:
            break
        }
    }

    // MARK: - Cài đặt

    /// Gọi từ `didSet` của `settings`: áp ngay lên engine (R-F16-2) và ghi settings.json (R-F16-7).
    func settingsDidChange(from old: AppSettings) {
        guard settings != old else { return }
        if settings.maxVolume != old.maxVolume { engine.setMaxVolume(settings.maxVolume) }
        if settings.mixWithOthers != old.mixWithOthers { engine.setMixWithOthers(settings.mixWithOthers) }
        if settings.keepScreenOnInSleepScreen != old.keepScreenOnInSleepScreen { updateIdleTimer() }
        persist(.settings)
    }

    // MARK: - Màn hình ngủ (R-F13-3, R-F13-6, R-F09-5)

    func sleepScreenPresentationChanged() {
        if !isSleepScreenPresented { wiring.sleepEndedOnScreen = false }
        updateIdleTimer()
    }

    /// Giữ màn hình sáng khi Màn hình ngủ mở và `keepScreenOnInSleepScreen` bật, trừ khi hẹn giờ ngủ vừa kết thúc.
    /// Chỉ trả lại phần AppModel đã giữ, không đụng việc giữ sáng của màn khác (bài thở).
    func updateIdleTimer() {
        let keepOn = isSleepScreenPresented && settings.keepScreenOnInSleepScreen && !wiring.sleepEndedOnScreen
        guard keepOn != wiring.holdsIdleTimer else { return }
        wiring.holdsIdleTimer = keepOn
        UIApplication.shared.isIdleTimerDisabled = keepOn
    }
}
