import Testing
@testable import NoizeCore

@Suite struct MeditationSessionTests {
    private func config(minutes: Int = 15, warmup: Int = 10, interval: Int = 5, start: Int = 1, end: Int = 3) -> MeditationConfig {
        var c = MeditationConfig()
        c.minutes = minutes
        c.warmupSeconds = warmup
        c.intervalMinutes = interval
        c.startStrikes = start
        c.endStrikes = end
        return c
    }

    @Test func testAC_F11_1_BellTimeline() {
        let sim = Sim(MeditationSession(config: config()))
        sim.start()
        #expect(sim.bells.map(\.time) == [10, 310, 610, 910])
        #expect(sim.bells.map(\.strikes) == [1, 1, 1, 3])
        #expect(sim.bells.allSatisfy { $0.kind == .singingBowl })
        sim.advance(to: 1000)
        #expect(sim.finishedAt == 910)
    }

    @Test func testR_F11_2_IntervalBellAtEndIsDropped() {
        let sim = Sim(MeditationSession(config: config(minutes: 10, warmup: 0, interval: 5)))
        sim.start()
        #expect(sim.bells.map(\.time) == [0, 300, 600])
        #expect(sim.bells.map(\.strikes) == [1, 1, 3])
    }

    @Test func testNoIntervalMeansOnlyStartAndEndBells() {
        let sim = Sim(MeditationSession(config: config(interval: 0, start: 2, end: 5)))
        sim.start()
        #expect(sim.bells.map(\.strikes) == [2, 5])
    }

    @Test func testAC_F11_3_PauseShiftsEndBellByPausedTime() {
        let sim = Sim(MeditationSession(config: config()))
        sim.start()
        sim.advance(to: 400)
        sim.pause()
        #expect(sim.bells.map(\.time) == [10, 310], "chuông chưa kêu bị hủy")
        sim.advance(to: 520)   // tạm dừng 2 phút
        sim.resume()
        #expect(sim.bells.map(\.time) == [10, 310, 610 + 120, 910 + 120])
        sim.advance(to: 1100)
        #expect(sim.finishedAt == 1030.0)
    }

    @Test func testWarmupLabelAndCountdown() {
        let sim = Sim(MeditationSession(config: config()))
        sim.start()
        sim.advance(to: 4)
        #expect(sim.snapshot.phaseLabel == "Chuẩn bị")
        #expect(sim.snapshot.remainingSeconds == 6)
        #expect(sim.snapshot.progress == 0)
        sim.advance(to: 11)
        #expect(sim.snapshot.phaseLabel == "Đang thiền")
        #expect(sim.snapshot.remainingSeconds == 899)
        #expect(sim.labels() == ["Chuẩn bị", "Đang thiền"])
        #expect(sim.snapshot.title == "Thiền")
    }

    @Test func testZeroWarmupStartsMeditatingAtOnce() {
        let sim = Sim(MeditationSession(config: config(warmup: 0)))
        sim.start()
        #expect(sim.labels() == ["Đang thiền"])
        #expect(sim.bells.first?.time == 0)
    }

    @Test func testProgressInsideMeditation() {
        let sim = Sim(MeditationSession(config: config(minutes: 10, warmup: 10, interval: 0)))
        sim.start()
        sim.advance(to: 310)
        #expect(sim.snapshot.progress == 0.5)
    }

    @Test func testCancelCancelsBells() {
        let sim = Sim(MeditationSession(config: config()))
        sim.start()
        sim.advance(to: 20)
        sim.cancel()
        #expect(sim.bells.map(\.time) == [10])
        #expect(sim.machine.isFinished)
        sim.advance(to: 2000)
        #expect(sim.finishedAt == nil)
    }

    @Test func testSecondsPerMinuteQuickMode() {
        let sim = Sim(MeditationSession(config: config(minutes: 15, warmup: 10, interval: 5), secondsPerMinute: 1))
        sim.start()
        let warm = 10.0 / 60
        #expect(sim.bells.count == 4)
        #expect(abs(sim.bells[0].time - warm) < 1e-9)
        #expect(abs(sim.bells[3].time - (warm + 15)) < 1e-9)
        sim.advance(to: 16)
        #expect(sim.machine.isFinished)
    }

    @Test func testStartingTwiceIsIgnored() {
        var session = MeditationSession(config: config())
        _ = session.start(at: t0)
        #expect(session.start(at: t0).isEmpty)
    }
}
