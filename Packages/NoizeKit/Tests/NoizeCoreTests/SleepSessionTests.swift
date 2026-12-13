import Testing
@testable import NoizeCore

@Suite struct SleepSessionTests {
    @Test func testAC_F09_1_FadeStartsOneMinuteBeforeEnd() {
        let sim = Sim(SleepSession(minutes: 15, fadeOutSeconds: 60))
        sim.start()
        #expect(sim.fade?.start == 840)
        #expect(sim.fade?.duration == 60)
        sim.advance(to: 899)
        #expect(sim.machine.isFinished == false)
        sim.advance(to: 901)
        #expect(sim.machine.isFinished)
        #expect(sim.finishedAt == 900)
        #expect(sim.events.filter { $0 == .finished }.count == 1)
    }

    @Test func testAC_F09_2_PauseFreezesCountdownAndReschedulesFade() {
        let sim = Sim(SleepSession(minutes: 30, fadeOutSeconds: 60))
        sim.start()
        sim.advance(to: 600)
        sim.pause()
        #expect(sim.fade == nil, "dừng phát hủy nhỏ dần đã hẹn")
        sim.advance(to: 900)
        #expect(sim.snapshot.isPaused)
        #expect(sim.snapshot.remainingSeconds == 1200)
        sim.resume()
        #expect(sim.snapshot.remainingSeconds == 1200)
        #expect(sim.fade?.start == 2040.0)
        sim.advance(to: 2100)
        #expect(sim.finishedAt == 2100, "tắt vào phút 35 tính từ lúc bắt đầu")
    }

    @Test func testAC_F09_3_FadeLongerThanDurationStartsImmediately() {
        let sim = Sim(SleepSession(minutes: 5, fadeOutSeconds: 600))
        sim.start()
        #expect(sim.fade?.start == 0)
        #expect(sim.fade?.duration == 300)
        #expect(sim.snapshot.phaseLabel == "Đang nhỏ dần")
        sim.advance(to: 300)
        #expect(sim.finishedAt == 300)
    }

    @Test func testPhaseLabelSwitchesToFadingAtFadeStart() {
        let sim = Sim(SleepSession(minutes: 10, fadeOutSeconds: 60))
        sim.start()
        #expect(sim.snapshot.phaseLabel == "Đang đếm")
        sim.advance(to: 539)
        #expect(sim.labels() == ["Đang đếm"])
        sim.advance(to: 541)
        #expect(sim.labels() == ["Đang đếm", "Đang nhỏ dần"])
    }

    @Test func testPausedTickNeverFinishes() {
        let sim = Sim(SleepSession(minutes: 5, fadeOutSeconds: 10))
        sim.start()
        sim.advance(to: 10)
        sim.pause()
        sim.advance(to: 10_000)
        #expect(sim.machine.isFinished == false)
        #expect(sim.finishedAt == nil)
    }

    @Test func testR_F09_8_ExtendAddsTimeAndReschedulesFade() {
        let sim2 = Sim(SleepSession(minutes: 30, fadeOutSeconds: 60))
        sim2.start()
        sim2.advance(to: 1790)
        let events = sim2.machine.extend(byMinutes: 15, at: sim2.now)
        #expect(events.contains(.cancelFadeOut))
        #expect(events.contains(.scheduleFadeOut(afterSeconds: 900 + 10 - 60, durationSeconds: 60)))
        #expect(sim2.snapshot.remainingSeconds == 910)
    }

    @Test func testR_F09_8_ExtendCapsAt720Minutes() {
        var session = SleepSession(minutes: 700, fadeOutSeconds: 60)
        let start = t0
        _ = session.start(at: start)
        _ = session.extend(byMinutes: 60, at: start)
        #expect(session.snapshot(now: start).remainingSeconds == 43_200.0)
    }

    @Test func testR_F09_10_ResumeDuringFadeRestartsFadeWithRemainingTime() {
        let sim = Sim(SleepSession(minutes: 10, fadeOutSeconds: 60))
        sim.start()
        sim.advance(to: 570)   // còn 30 giây, đang nhỏ dần
        sim.resume()
        #expect(sim.events.suffix(2) == [.cancelFadeOut, .scheduleFadeOut(afterSeconds: 0, durationSeconds: 30)])
        sim.advance(to: 600)
        #expect(sim.finishedAt == 600)
    }

    @Test func testResumeWhileCountingBeforeFadeDoesNothing() {
        var session = SleepSession(minutes: 10, fadeOutSeconds: 60)
        _ = session.start(at: t0)
        #expect(session.resume(at: t0.addingTimeInterval(5)).isEmpty)
    }

    @Test func testCancelCancelsFadeAndEnds() {
        let sim = Sim(SleepSession(minutes: 10, fadeOutSeconds: 60))
        sim.start()
        sim.advance(to: 30)
        sim.cancel()
        #expect(sim.fade == nil)
        #expect(sim.machine.isFinished)
        #expect(sim.events.contains(.finished) == false)
        sim.advance(to: 1000)
        #expect(sim.finishedAt == nil)
    }

    @Test func testSkipPhaseIsNoOp() {
        var session = SleepSession(minutes: 10, fadeOutSeconds: 60)
        _ = session.start(at: t0)
        #expect(session.skipPhase(at: t0).isEmpty)
    }

    @Test func testSnapshotProgressAndTitle() {
        let sim = Sim(SleepSession(minutes: 10, fadeOutSeconds: 60))
        sim.start()
        sim.advance(to: 150)
        #expect(sim.snapshot.kind == .sleep)
        #expect(sim.snapshot.title == "Hẹn giờ ngủ")
        #expect(sim.snapshot.progress == 0.25)
        #expect(sim.snapshot.remainingSeconds == 450)
    }

    @Test func testSecondsPerMinuteShrinksEverything() {
        let sim = Sim(SleepSession(minutes: 10, fadeOutSeconds: 60, secondsPerMinute: 1))
        sim.start()
        #expect(sim.fade?.start == 9.0)
        #expect(sim.fade?.duration == 1)
        sim.advance(to: 10)
        #expect(sim.finishedAt == 10)
    }

    @Test func testLateTickStillFinishesOnce() {
        let sim = Sim(SleepSession(minutes: 5, fadeOutSeconds: 10))
        sim.start()
        sim.jump(to: 5000)
        sim.jump(to: 6000)
        #expect(sim.events.filter { $0 == .finished }.count == 1)
    }
}
