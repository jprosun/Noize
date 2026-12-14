// Chủ sở hữu: lead. Nối bốn máy trạng thái phiên của noize-core (F09–F12, R-SES-1…6).

import Foundation
import NoizeCore
import NoizeAudio

extension AppModel {

    /// 60 bình thường; 1 khi bật "Phiên thử nhanh" ở bản Debug (docs/08 mục 3). Giao diện dùng để co hoạt ảnh thở.
    var sessionSecondsPerMinute: Double {
        #if DEBUG
        return fastSessions ? 1 : 60
        #else
        return 60
        #endif
    }

    // MARK: - Bắt đầu, thao tác, kết thúc

    /// Bắt đầu phiên mới; phiên cũ (nếu có) bị hủy trước (giao diện đã hỏi `confirm.replaceSession`).
    func beginSession(_ newSession: ActiveSession, spec: TimerSpec) {
        if wiring.session != nil { cancelActiveSession() }
        var machine = newSession
        let now = Date()
        let events = machine.perform(.start, at: now)
        wiring.session = machine
        wiring.awaitingSleepFadeCompletion = false
        wiring.sleepFallbackTask?.cancel()
        if machine.kind == .sleep { wiring.sleepEndedOnScreen = false }
        if machine.kind == .pomodoro || machine.kind == .meditation { cancelIdleStop() }   // R-SES-5
        setSessionSpec(spec)
        handleSessionEvents(events, kind: machine.kind, isStart: true)
        refreshSessionSnapshot(now: now)
        updateNowPlayingProgress()
        startSessionTimer()
        AppLog.app.info("Session started: \(machine.kind.rawValue, privacy: .public), \(self.sessionSecondsPerMinute) s/min")
    }

    /// Chạy một thao tác trên máy trạng thái rồi xử lý sự kiện của nó.
    func performSessionOperation(_ operation: ActiveSession.Operation) {
        guard var machine = wiring.session else { return }
        let now = Date()
        let events = machine.perform(operation, at: now)
        wiring.session = machine
        handleSessionEvents(events, kind: machine.kind, isStart: false)
        refreshSessionSnapshot(now: now)
        if operation != .tick || events.contains(where: Self.changesNowPlaying) {
            updateNowPlayingProgress()
        }
    }

    func pauseActiveSession() {
        guard let machine = wiring.session else { return }
        if machine.kind == .sleep {
            if isPlaying { pause() }                   // R-F09-3: đếm ngược dừng theo mix
        } else {
            performSessionOperation(.pause)
        }
    }

    func resumeActiveSession() {
        guard let machine = wiring.session else { return }
        if machine.kind == .sleep {
            play()                                     // phát lại thì đếm ngược chạy tiếp (playbackStateChanged)
        } else {
            performSessionOperation(.resume)
        }
    }

    func extendActiveSession(byMinutes minutes: Int) {
        guard var machine = wiring.session, case .sleep = machine, minutes > 0 else { return }
        let now = Date()
        let events = machine.extendSleep(byMinutes: minutes, at: now)
        wiring.session = machine
        if var spec = sessionSpec, let current = spec.minutes {
            spec.minutes = min(current + minutes, SleepSession.maxMinutes)
            setSessionSpec(spec)
        }
        handleSessionEvents(events, kind: .sleep, isStart: false)
        refreshSessionSnapshot(now: now)
        updateNowPlayingProgress()
    }

    /// Hủy phiên: máy trạng thái trả `cancelFadeOut`, `cancelBells`, `restorePreviousMix` tùy loại.
    func cancelActiveSession() {
        guard var machine = wiring.session else {
            engine.cancelScheduledFadeOut()
            engine.cancelScheduledBells()
            endSessionState()
            return
        }
        let events = machine.perform(.cancel, at: Date())
        wiring.session = machine
        handleSessionEvents(events, kind: machine.kind, isStart: false)
        wiring.previousMix = nil
        AppLog.app.info("Session cancelled: \(machine.kind.rawValue, privacy: .public)")
        endSessionState()
    }

    /// Mix phát hay dừng (người dùng, màn hình khóa, gián đoạn): hẹn giờ ngủ chạy hay dừng theo (R-F09-3).
    /// Pomodoro, thiền, thở không phụ thuộc phát/dừng (bảng đầu docs/01).
    func sessionPlaybackChanged(playing: Bool) {
        guard let machine = wiring.session, machine.kind == .sleep, !machine.isFinished else { return }
        performSessionOperation(playing ? .resume : .pause)
    }

    // MARK: - Đồng hồ 4 Hz (R-SES-3)

    func startSessionTimer() {
        guard wiring.sessionTimer == nil else { return }
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.sessionTick() }
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        wiring.sessionTimer = timer
    }

    func stopSessionTimer() {
        wiring.sessionTimer?.invalidate()
        wiring.sessionTimer = nil
    }

    func sessionTick() {
        guard wiring.session != nil else {
            stopSessionTimer()
            return
        }
        performSessionOperation(.tick)
    }

    func refreshSessionSnapshot(now: Date) {
        setSessionSnapshot(wiring.session?.snapshot(now: now))
    }

    // MARK: - SessionEvent → lệnh engine và giao diện (R-SES-4)

    private func handleSessionEvents(_ events: [SessionEvent], kind: SessionKind, isStart: Bool) {
        for event in events {
            switch event {
            case let .scheduleFadeOut(afterSeconds, durationSeconds):
                engine.scheduleFadeOut(afterSeconds: afterSeconds, durationSeconds: durationSeconds)
            case .cancelFadeOut:
                engine.cancelScheduledFadeOut()
            case let .scheduleBell(bell, strikes, afterSeconds):
                engine.scheduleBell(bell, strikes: strikes, afterSeconds: afterSeconds)
            case .cancelBells:
                engine.cancelScheduledBells()
            case .switchToScene(let id):
                switchToBreakScene(id: id)
            case .restorePreviousMix:
                restoreFocusMix()
            case .phaseChanged:
                // Bài thở do SessionRunView rung (CONTRACT-CHANGES); hẹn giờ ngủ không rung (người dùng đang ngủ);
                // lúc bắt đầu người dùng vừa chạm.
                if !isStart && settings.haptics && (kind == .pomodoro || kind == .meditation) {
                    SessionHaptics.phaseChanged()
                }
            case .breathCue(let phase):
                playBreathCue(phase)
            case .finished:
                finishActiveSession(kind: kind)
            }
        }
    }

    private static func changesNowPlaying(_ event: SessionEvent) -> Bool {
        switch event {
        case .phaseChanged, .finished, .scheduleFadeOut: return true
        default: return false
        }
    }

    private func playBreathCue(_ phase: BreathPhase) {
        guard let config = sessionSpec?.breathing else { return }
        if config.toneCues {                                            // R-F12-5
            let cue: CueSound
            switch phase {
            case .inhale: cue = .breatheIn
            case .exhale: cue = .breatheOut
            case .holdIn, .holdOut: cue = .hold
            }
            engine.playCue(cue)
        }
        // R-F12-6: rung theo pha do SessionRunView lo (`NoizeHaptics.breath()`), AppModel không rung để tránh rung đôi.
    }

    /// Đầu pha nghỉ Pomodoro (R-F10-4): cất mix tập trung, chuyển chéo sang bộ âm nghỉ, không "(đã chỉnh)", không toast.
    private func switchToBreakScene(id: String) {
        guard let scene = scenes.first(where: { $0.id == id }) else {
            AppLog.app.notice("Break scene \(id, privacy: .public) not found; keeping mix")
            return                                                      // bộ âm nghỉ không còn: giữ nguyên mix
        }
        if wiring.previousMix == nil { wiring.previousMix = mix }
        replaceUserData(mix: makeMix(from: scene).mix, savedMixes: nil, settings: nil)
        engine.setEQ(mix.eq)
        mixChanged(edited: false)
    }

    /// Cuối pha nghỉ: trả lại đúng mix lúc bắt đầu nghỉ; sửa mix trong lúc nghỉ không được giữ.
    private func restoreFocusMix() {
        guard let previous = wiring.previousMix else { return }
        wiring.previousMix = nil
        var restored = previous
        restored.layers = sanitizedLayers(previous.layers).layers
        replaceUserData(mix: restored, savedMixes: nil, settings: nil)
        engine.setEQ(mix.eq)
        mixChanged(edited: false)
    }

    /// Phiên kết thúc tự nhiên.
    private func finishActiveSession(kind: SessionKind) {
        let spec = sessionSpec
        AppLog.app.info("Session finished: \(kind.rawValue, privacy: .public)")
        endSessionState()
        switch kind {
        case .sleep:
            // R-F09-5: kết thúc thật khi engine gửi .fadeOutCompleted; R-F09-6: quá 3 giây chưa có thì tự dừng.
            wiring.awaitingSleepFadeCompletion = true
            scheduleSleepFallback()
            if isSleepScreenPresented { wiring.sleepEndedOnScreen = true }
            updateIdleTimer()
        case .pomodoro:
            showNotice(AppText.pomodoroDone(cycles: max(spec?.pomodoro?.totalCycles ?? 1, 1)))
        case .meditation:
            showNotice(AppText.meditationDone(minutes: spec?.meditation?.minutes ?? spec?.minutes ?? 0))
        case .breathing:
            showNotice(AppText.breathingDone)
        }
    }

    /// Xóa phiên khỏi trạng thái giao diện và engine (Now Playing về dạng phát trực tiếp).
    func endSessionState() {
        wiring.session = nil
        stopSessionTimer()
        setSessionSnapshot(nil)
        setSessionSpec(nil)
        sendNowPlayingProgress(elapsed: nil, total: nil)
        if !isPlaying { scheduleIdleStop() }
    }

    private func scheduleSleepFallback() {
        wiring.sleepFallbackTask?.cancel()
        wiring.sleepFallbackTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled, let self, self.wiring.awaitingSleepFadeCompletion else { return }
            self.wiring.awaitingSleepFadeCompletion = false
            guard self.isPlaying || self.engine.isPlaying else { return }
            AppLog.app.notice("Sleep timer ended without fadeOutCompleted; pausing")
            self.wiring.wantsPlayback = false
            self.wiring.lastPauseRequestAt = Date()
            self.engine.pause(fadeOutSeconds: 2)
            self.playbackStateChanged(to: false)
        }
    }

    /// `.fadeOutCompleted`: hẹn giờ ngủ xong, engine đã dừng (R-F09-5).
    func sleepFadeCompleted() {
        if let machine = wiring.session, machine.kind == .sleep {
            finishActiveSession(kind: .sleep)
        }
        wiring.awaitingSleepFadeCompletion = false
        wiring.sleepFallbackTask?.cancel()
        wiring.sleepFallbackTask = nil
        wiring.wantsPlayback = false
        playbackStateChanged(to: false)
    }

    // MARK: - Màn hình khóa (R-F14-2, docs/03 mục 14)

    /// Thanh tiến độ: hẹn giờ ngủ (tổng hẹn giờ), Pomodoro (pha hiện tại), thiền (sau chuẩn bị). Bài thở: phát trực tiếp.
    func updateNowPlayingProgress() {
        guard let machine = wiring.session, let snapshot = session, machine.kind != .breathing,
              let remaining = snapshot.remainingSeconds,
              !(machine.kind == .meditation && snapshot.phaseLabel == "Chuẩn bị") else {
            sendNowPlayingProgress(elapsed: nil, total: nil)
            return
        }
        let progress = min(max(snapshot.progress, 0), 1)
        guard progress < 0.999 else {
            sendNowPlayingProgress(elapsed: nil, total: nil)
            return
        }
        let total = remaining / (1 - progress)
        sendNowPlayingProgress(elapsed: max(0, total - remaining), total: total)
    }

    /// Bỏ qua lệnh "không có tiến độ" lặp lại (mỗi nhịp thở, mỗi lần kết thúc) để không ghi MPNowPlayingInfoCenter thừa.
    private func sendNowPlayingProgress(elapsed: Double?, total: Double?) {
        let hasProgress = elapsed != nil && total != nil
        guard hasProgress || wiring.nowPlayingHasProgress else { return }
        wiring.nowPlayingHasProgress = hasProgress
        engine.setNowPlayingProgress(elapsedSeconds: elapsed, totalSeconds: total)
    }
}
