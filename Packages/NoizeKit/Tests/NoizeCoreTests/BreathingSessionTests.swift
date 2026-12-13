import Testing
@testable import NoizeCore

@Suite struct BreathingSessionTests {
    private func config(_ pattern: BreathingPattern, minutes: Int, tone: Bool = true, haptics: Bool = true) -> BreathingConfig {
        var c = BreathingConfig()
        c.pattern = pattern
        c.minutes = minutes
        c.toneCues = tone
        c.haptics = haptics
        return c
    }

    @Test func testAC_F12_1_Pattern478OneMinuteIsFourCyclesEndingAt76() {
        let sim = Sim(BreathingSession(config: config(.relax478, minutes: 1)))
        sim.start()
        sim.advance(to: 75)
        #expect(sim.machine.isFinished == false)
        sim.advance(to: 80)
        #expect(sim.finishedAt == 76)
        // 4 chu kỳ × 3 pha có thời gian (hít, giữ, thở ra); pha giữ cuối = 0 bị bỏ qua.
        #expect(sim.cues() == Array(repeating: [BreathPhase.inhale, .holdIn, .exhale], count: 4).flatMap { $0 })
    }

    @Test func testCuesFireAtPhaseStarts() {
        let sim = Sim(BreathingSession(config: config(.box, minutes: 1)))
        sim.start()
        sim.advance(to: 17)
        let times = sim.log.compactMap { entry -> Double? in
            if case .breathCue = entry.event { return entry.t } else { return nil }
        }
        #expect(times == [0, 4, 8, 12, 16])
        #expect(sim.cues() == [.inhale, .holdIn, .exhale, .holdOut, .inhale])
        #expect(sim.labels() == ["Hít vào", "Giữ", "Thở ra", "Giữ", "Hít vào"])
    }

    @Test func testR_F12_4_FinishesOnlyAtEndOfCycle() {
        // 5,5 + 5,5 = 11 giây/chu kỳ; 1 phút = 60 giây -> 6 chu kỳ = 66 giây.
        let sim = Sim(BreathingSession(config: config(.coherent, minutes: 1)))
        sim.start()
        sim.advance(to: 65)
        #expect(sim.machine.isFinished == false)
        sim.advance(to: 70)
        #expect(sim.finishedAt == 66)
    }

    @Test func testExactMultipleDoesNotAddExtraCycle() {
        // 4-6 = 10 giây; 1 phút = 6 chu kỳ đúng.
        let sim = Sim(BreathingSession(config: config(.calm, minutes: 1)))
        sim.start()
        sim.advance(to: 70)
        #expect(sim.finishedAt == 60)
    }

    @Test func testAC_F12_3_NoCuesWhenToneAndHapticsOff() {
        let sim = Sim(BreathingSession(config: config(.box, minutes: 1, tone: false, haptics: false)))
        sim.start()
        sim.advance(to: 100)
        #expect(sim.cues().isEmpty)
        #expect(sim.finishedAt != nil)
    }

    @Test func testHapticsOnlyStillEmitsCueEvents() {
        let sim = Sim(BreathingSession(config: config(.box, minutes: 1, tone: false, haptics: true)))
        sim.start()
        #expect(sim.cues() == [.inhale])
    }

    @Test func testAC_F12_2_PauseKeepsPhaseAndResumeContinues() {
        let sim = Sim(BreathingSession(config: config(.box, minutes: 1)))
        sim.start()
        sim.advance(to: 10)   // đang thở ra, đi được 2/4 giây
        sim.pause()
        sim.advance(to: 500)
        #expect(sim.snapshot.isPaused)
        #expect(sim.snapshot.breathPhase == .exhale)
        #expect(sim.snapshot.breathPhaseProgress == 0.5)
        #expect(sim.machine.isFinished == false)
        sim.resume()
        #expect(sim.snapshot.isPaused == false)
        sim.advance(to: 502)
        #expect(sim.snapshot.breathPhase == .holdOut)
    }

    @Test func testR_F12_2_ZeroLengthPhasesAreSkipped() {
        let sim = Sim(BreathingSession(config: config(.coherent, minutes: 1)))
        sim.start()
        sim.advance(to: 12)
        #expect(sim.cues() == [.inhale, .exhale, .inhale])
        #expect(sim.labels() == ["Hít vào", "Thở ra", "Hít vào"])
    }

    @Test func testSnapshotPhaseProgressAndTitle() {
        let sim = Sim(BreathingSession(config: config(.box, minutes: 1)))
        sim.start()
        sim.advance(to: 2)
        #expect(sim.snapshot.title == BreathingPattern.box.name)
        #expect(sim.snapshot.breathPhase == .inhale)
        #expect(sim.snapshot.breathPhaseProgress == 0.5)
        #expect(sim.snapshot.remainingSeconds == 62)
    }

    @Test func testCancelEndsWithoutEvents() {
        var session = BreathingSession(config: config(.box, minutes: 1))
        _ = session.start(at: t0)
        #expect(session.cancel(at: t0.addingTimeInterval(3)).isEmpty)
        #expect(session.isFinished)
        #expect(session.tick(now: t0.addingTimeInterval(500)).isEmpty)
    }

    @Test func testCustomPatternAndQuickMode() {
        let custom = BreathingPattern(id: "custom", name: "Tùy chỉnh", inhale: 3, holdIn: 1, exhale: 4, holdOut: 2)
        let sim = Sim(BreathingSession(config: config(custom, minutes: 1), secondsPerMinute: 6))
        // 1 phút = 6 giây; chu kỳ 10 giây × (6/60) = 1 giây; 6 chu kỳ.
        sim.start()
        sim.advance(to: 10)
        #expect(abs((sim.finishedAt ?? 0) - 6) < 1e-6)
    }
}
