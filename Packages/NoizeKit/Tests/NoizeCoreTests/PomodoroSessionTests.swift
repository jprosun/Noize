import Testing
@testable import NoizeCore

@Suite struct PomodoroSessionTests {
    private func config(focus: Int = 1, short: Int = 1, long: Int = 2, every: Int = 4, total: Int = 2,
                        auto: Bool = true, scene: String? = "relax_waterfall") -> PomodoroConfig {
        var c = PomodoroConfig()
        c.focusMinutes = focus
        c.shortBreakMinutes = short
        c.longBreakMinutes = long
        c.cyclesBeforeLongBreak = every
        c.totalCycles = total
        c.autoStartNext = auto
        c.breakSceneID = scene
        return c
    }

    @Test func testAC_F10_1_SequenceAndChimes() {
        let sim = Sim(PomodoroSession(config: config()))
        sim.start()
        sim.advance(to: 200)
        #expect(sim.labels() == ["Tập trung", "Nghỉ ngắn", "Tập trung"])
        #expect(sim.bells.map(\.strikes) == [1, 2, 1, 3])
        #expect(sim.bells.map(\.time) == [0, 60, 120, 180])
        #expect(sim.bells.allSatisfy { $0.kind == .chime })
        #expect(sim.finishedAt == 180)
        #expect(sim.machine.isFinished)
    }

    @Test func testNextBellIsScheduledAheadWhenPhaseBegins() {
        let sim = Sim(PomodoroSession(config: config()))
        sim.start()
        // Ngay khi bắt đầu đã có chuông 1 tiếng lúc 0 và chuông 2 tiếng ở mốc 60 giây.
        #expect(sim.bells.map(\.time) == [0, 60])
        #expect(sim.bells.map(\.strikes) == [1, 2])
    }

    @Test func testAC_F10_2_SwitchToBreakSceneAndRestoreMix() {
        let sim = Sim(PomodoroSession(config: config()))
        sim.start()
        sim.advance(to: 200)
        let switches = sim.log.filter { if case .switchToScene = $0.event { return true } else { return false } }
        #expect(switches.map(\.t) == [60])
        #expect(switches.first?.event == .switchToScene(id: "relax_waterfall"))
        let restores = sim.log.filter { $0.event == .restorePreviousMix }
        #expect(restores.map(\.t) == [120])
    }

    @Test func testNilBreakSceneKeepsMix() {
        let sim = Sim(PomodoroSession(config: config(scene: nil)))
        sim.start()
        sim.advance(to: 200)
        #expect(!sim.events.contains(.restorePreviousMix))
        #expect(!sim.events.contains { if case .switchToScene = $0 { return true } else { return false } })
    }

    @Test func testR_F10_2_LongBreakEveryKthCycleAndNoBreakAfterLast() {
        // total 5, K 2: T N T L T N T N T  (không nghỉ sau chu kỳ cuối)
        let sim = Sim(PomodoroSession(config: config(focus: 1, short: 1, long: 3, every: 2, total: 5)))
        sim.start()
        sim.advance(to: 10_000)
        #expect(sim.labels() == ["Tập trung", "Nghỉ ngắn", "Tập trung", "Nghỉ dài", "Tập trung", "Nghỉ ngắn", "Tập trung", "Nghỉ dài", "Tập trung"])
        // Tổng = 5 focus (300) + 2 nghỉ ngắn (120)... : nghỉ ngắn sau i=1,3; nghỉ dài sau i=2,4 (180 giây mỗi cái).
        #expect(sim.finishedAt == 780.0)
    }

    @Test func testSnapshotCycleAndPhaseProgress() {
        let sim = Sim(PomodoroSession(config: config(total: 3)))
        sim.start()
        sim.advance(to: 30)
        #expect(sim.snapshot.cycle == 1)
        #expect(sim.snapshot.totalCycles == 3)
        #expect(sim.snapshot.progress == 0.5)
        #expect(sim.snapshot.remainingSeconds == 30)
        #expect(sim.snapshot.phaseLabel == "Tập trung")
        sim.advance(to: 90)
        #expect(sim.snapshot.cycle == 1, "nghỉ sau chu kỳ 1 vẫn hiện chu kỳ 1")
        #expect(sim.snapshot.phaseLabel == "Nghỉ ngắn")
        sim.advance(to: 130)
        #expect(sim.snapshot.cycle == 2)
        #expect(sim.snapshot.title == "Pomodoro")
    }

    @Test func testR_F10_5_AutoStartOffWaitsForUser() {
        let sim = Sim(PomodoroSession(config: config(auto: false)))
        sim.start()
        #expect(sim.bells.map(\.strikes) == [1], "chuông pha kế chưa được hẹn")
        sim.advance(to: 100)
        #expect(sim.snapshot.phaseLabel == "Sẵn sàng: Nghỉ ngắn")
        #expect(sim.snapshot.isPaused)
        #expect(sim.snapshot.remainingSeconds == 60)
        #expect(!sim.events.contains { if case .switchToScene = $0 { return true } else { return false } })
        sim.advance(to: 500)
        #expect(sim.finishedAt == nil, "không tự chạy tiếp")
        sim.resume()
        #expect(sim.snapshot.isPaused == false)
        #expect(sim.snapshot.phaseLabel == "Nghỉ ngắn")
        #expect(sim.bells.map(\.strikes) == [1, 2], "chuông 2 tiếng kêu ngay khi bấm Bắt đầu")
        #expect(sim.bells.last?.time == 500)
        #expect(sim.events.contains(.switchToScene(id: "relax_waterfall")))
        // Hết nghỉ: lại chờ, rồi bấm Bắt đầu cho chu kỳ cuối; chuông cuối 3 tiếng được hẹn ngay.
        sim.advance(to: 600)
        #expect(sim.snapshot.phaseLabel == "Sẵn sàng: Tập trung")
        sim.resume()
        #expect(sim.bells.map(\.strikes) == [1, 2, 1, 3])
        sim.advance(to: 700)
        #expect(sim.finishedAt == 660)
    }

    @Test func testR_F10_7_PauseFreezesAndCancelsBellsResumeReschedules() {
        let sim = Sim(PomodoroSession(config: config()))
        sim.start()
        sim.advance(to: 20)
        sim.pause()
        #expect(sim.bells.map(\.strikes) == [1], "chuông đã hẹn bị hủy")
        sim.advance(to: 100)
        #expect(sim.snapshot.remainingSeconds == 40)
        sim.resume()
        #expect(sim.bells.last?.time == 140)
        #expect(sim.bells.last?.strikes == 2)
        sim.advance(to: 140)
        #expect(sim.snapshot.phaseLabel == "Nghỉ ngắn")
    }

    @Test func testR_F10_8_SkipPhaseRingsNextBellNow() {
        let sim = Sim(PomodoroSession(config: config()))
        sim.start()
        sim.advance(to: 10)
        sim.skip()
        #expect(sim.snapshot.phaseLabel == "Nghỉ ngắn")
        #expect(sim.bells.map(\.time) == [0, 10, 70])
        #expect(sim.bells.map(\.strikes) == [1, 2, 1])
        #expect(sim.events.contains(.switchToScene(id: "relax_waterfall")))
        sim.skip()
        #expect(sim.snapshot.phaseLabel == "Tập trung")
        #expect(sim.events.contains(.restorePreviousMix))
        sim.skip()   // pha cuối: kêu 3 tiếng rồi kết thúc
        #expect(sim.machine.isFinished)
        #expect(sim.bells.last?.strikes == 3)
    }

    @Test func testCancelDuringBreakRestoresFocusMix() {
        let sim = Sim(PomodoroSession(config: config()))
        sim.start()
        sim.advance(to: 70)
        sim.cancel()
        #expect(sim.events.suffix(2) == [.cancelBells, .restorePreviousMix])
        #expect(sim.machine.isFinished)
        #expect(sim.bells.allSatisfy { $0.time <= 70 })
    }

    @Test func testCancelDuringFocusDoesNotRestore() {
        let sim = Sim(PomodoroSession(config: config()))
        sim.start()
        sim.advance(to: 10)
        sim.cancel()
        #expect(!sim.events.contains(.restorePreviousMix))
    }

    @Test func testLateTickCatchesUpAcrossPhases() {
        let sim = Sim(PomodoroSession(config: config(total: 3)))
        sim.start()
        sim.jump(to: 130)   // đã qua T1, N1, đang ở T2 10 giây
        #expect(sim.snapshot.phaseLabel == "Tập trung")
        #expect(sim.snapshot.cycle == 2)
        #expect(sim.snapshot.remainingSeconds == 50)
        #expect(sim.bells.last?.time == 180, "chuông kế tiếp hẹn theo thời gian còn lại của pha hiện tại")
    }

    @Test func testSecondsPerMinuteQuickMode() {
        let sim = Sim(PomodoroSession(config: config(focus: 25, short: 5, total: 2), secondsPerMinute: 1))
        sim.start()
        sim.advance(to: 100)
        #expect(sim.finishedAt == 55)
        #expect(sim.bells.map(\.time) == [0, 25, 30, 55])
    }

    @Test func testPausedSessionDoesNotAdvance() {
        let sim = Sim(PomodoroSession(config: config()))
        sim.start()
        sim.pause()
        sim.advance(to: 1000)
        #expect(sim.machine.isFinished == false)
        #expect(sim.snapshot.phaseLabel == "Tập trung")
    }
}
