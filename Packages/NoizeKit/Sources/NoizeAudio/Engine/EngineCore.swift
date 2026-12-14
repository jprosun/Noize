import AVFoundation
import NoizeCore
import NoizeDSP

/// How the engine produces sound: through the audio device, or offline (manual rendering) for tests.
enum EngineMode {
    case live
    case offline(sampleRate: Double, blockSize: Int)
}

/// Owns `AVAudioEngine` and every AVFoundation call (docs/03 mục 1, 2). All methods run on the control queue
/// (`noize.engine.control`), except `buildInitialGraph`, which `prepare` calls once before anything else exists.
/// Talks back to the main actor only through `NoticeMailbox`.
final class EngineCore: @unchecked Sendable {
    /// docs/03 mục 3.
    enum State: Equatable {
        case unprepared, ready, starting, playing, pausing, idleAlive, paused, stopped, interrupted, failed
    }

    private enum PendingFade {
        case none, pause, sleepStop
    }

    private enum FadePurpose {
        case transport, sleep
    }

    private struct FadeRecord {
        var from: Float
        var to: Float
        var startSample: Double
        var lengthSamples: Double
        var scheduledAtSample: Double
        var purpose: FadePurpose
        var endSample: Double { startSample + lengthSamples }
    }

    private struct SleepPlan {
        var fadeStart: Date
        var fadeEnd: Date
        var installedStart: Double?
    }

    private struct RetiringLayer {
        let runtime: LayerRuntime
        let since: Date
    }

    private struct RetiringPreview {
        let player: PreviewPlayer
        let since: Date
    }

    private enum RebuildReason {
        case mediaReset, sampleRateChange, startFailure
    }

    static let cleanupInterval = 0.25
    static let bellInterval = 0.05
    static let duckInterval = 0.02
    static let bellLookahead = 0.25
    static let forceDetachSeconds = 3.0
    static let releaseDelay = 0.3
    static let fadeCompletionMarginSeconds = 0.05
    static let stopFadeSeconds = 0.1
    static let minimumPauseFadeSeconds = 0.05
    static let previewDuckDb: Float = -10
    static let previewDuckDownSeconds = 0.2
    static let previewDuckUpSeconds = 0.5
    static let bellKeepAliveSeconds = 12.0
    static let cueKeepAliveSeconds = 30.0
    static let previewKeepAliveSeconds = 0.5
    /// R-F14-5: resume after an interruption fades in over 3 s.
    static let interruptionResumeFadeSeconds = 3.0
    /// R-F09-10: cancelling a running sleep fade returns to full level in 1 s.
    static let cancelSleepFadeSeconds = 1.0
    static let rebuildResumeFadeSeconds = 1.0
    static let sleepReanchorThresholdSeconds = 0.1
    static let sleepReanchorEveryTicks = 40
    static let perfLogEveryTicks = 20
    static let busyMessage = "Không mở được âm thanh vì máy đang bận"
    static let startFailedMessage = "Không khởi động được bộ máy âm thanh"

    let mode: EngineMode
    let scheduler: ControlScheduler
    let clock: EngineClock
    let mailbox: NoticeMailbox
    let spectrum: SpectrumTap
    let perf: PerfStats
    private let bellVoiceFactory: (Double) -> BellVoicing
    #if os(iOS)
    private let session: AudioSessionController?
    private var categoryConfigured = false
    #endif

    private(set) var graph: AudioGraph?
    private var eqController: EQController?
    private var configObserver: NSObjectProtocol?
    private var offlineSampleRate: Double

    private(set) var state: State = .unprepared
    private var pendingFade: PendingFade = .none
    private var lastFade = FadeRecord(from: 0, to: 0, startSample: 0, lengthSamples: 1, scheduledAtSample: 0, purpose: .transport)
    private var sleepPlan: SleepPlan?
    private var stopToken = 0
    private var startRetryUsed = false
    private var wasPlayingBeforeInterruption = false

    private var attachedLayers: [ObjectIdentifier: LayerRuntime] = [:]
    private var retiringLayers: [ObjectIdentifier: RetiringLayer] = [:]
    private var preview: PreviewPlayer?
    private var retiringPreviews: [RetiringPreview] = []
    private var previewEndedAt: Date?

    private var bells = BellScheduler()
    private var inFlightBells: [BellScheduler.Item] = []
    private var lastBellDue: Date?
    private var lastCueAt: Date?

    private var masterGainFull: Float = 0.49 * 0.85
    private var bellGain: Float = 0.5
    private var duckDb: Float = 0
    private var duckTargetDb: Float = 0
    private var duckRateDbPerSecond: Float = 50
    private var eqSettings: EQSettings?
    private var spectrumRequested = false
    private var tapInstalled = false
    private var perfThrottled = false
    private var thermalThrottled = false
    private var isInBackground = false
    private var mixWithOthers = false

    private var cleanupTimer: ScheduledWork?
    private var bellTimer: ScheduledWork?
    private var duckTimer: ScheduledWork?
    private var cleanupTicks = 0

    init(mode: EngineMode, scheduler: ControlScheduler, clock: EngineClock, mailbox: NoticeMailbox,
         spectrum: SpectrumTap, perf: PerfStats, bellVoiceFactory: @escaping (Double) -> BellVoicing) {
        self.mode = mode
        self.scheduler = scheduler
        self.clock = clock
        self.mailbox = mailbox
        self.spectrum = spectrum
        self.perf = perf
        self.bellVoiceFactory = bellVoiceFactory
        switch mode {
        case .live:
            offlineSampleRate = 48_000
        case .offline(let sampleRate, _):
            offlineSampleRate = sampleRate
        }
        #if os(iOS)
        if case .live = mode {
            session = AudioSessionController()
        } else {
            session = nil
        }
        #endif
    }

    deinit {
        if let configObserver {
            NotificationCenter.default.removeObserver(configObserver)
        }
        cleanupTimer?.cancel()
        bellTimer?.cancel()
        duckTimer?.cancel()
    }

    // MARK: - Build

    /// Called once by `prepare` on the main actor before any control work exists (so it cannot race the queue).
    func buildInitialGraph(mixWithOthers: Bool) throws -> GraphContext {
        if let graph { return graph.context }
        self.mixWithOthers = mixWithOthers
        #if os(iOS)
        configureSessionCategory()
        #endif
        let graph = try makeGraph(generation: 1)
        install(graph)
        state = .ready
        #if os(iOS)
        if let session {
            post(.headphoneRoute(session.isHeadphoneRoute))
        }
        #endif
        return graph.context
    }

    #if os(iOS)
    /// Called once after `buildInitialGraph`. Notification handlers hop onto the control queue.
    func startObservingSystem() {
        guard let session else { return }
        let handlers = AudioSessionController.Handlers(
            interruptionBegan: { [weak self] other in self?.onControl { $0.interruptionBegan(otherAudioPlaying: other) } },
            interruptionEnded: { [weak self] resume in self?.onControl { $0.interruptionEnded(shouldResume: resume) } },
            routeChanged: { [weak self] change in self?.onControl { $0.routeChanged(change) } },
            mediaServicesReset: { [weak self] in self?.onControl { $0.mediaServicesWereReset() } },
            didBecomeActive: { [weak self] in self?.onControl { $0.appDidBecomeActive() } },
            didEnterBackground: { [weak self] in self?.onControl { $0.appDidEnterBackground() } },
            thermalStateChanged: { [weak self] serious in self?.onControl { $0.thermalStateChanged(serious: serious) } }
        )
        session.startObserving(handlers)
        updateIOBufferDuration()
    }

    private func onControl(_ work: @escaping (EngineCore) -> Void) {
        scheduler.async { [weak self] in
            guard let self else { return }
            work(self)
        }
    }
    #endif

    private func makeGraph(generation: Int) throws -> AudioGraph {
        let offlineRate: Double?
        switch mode {
        case .live:
            offlineRate = nil
        case .offline:
            offlineRate = offlineSampleRate
        }
        return try AudioGraph(generation: generation, offlineSampleRate: offlineRate, bellVoice: bellVoiceFactory,
                              perf: perf, bellGain: bellGain)
    }

    private func install(_ graph: AudioGraph) {
        self.graph = graph
        let controller = EQController(unit: graph.masterEQ, scheduler: scheduler, sampleRate: graph.sampleRate)
        eqController = controller
        if let eqSettings { controller.apply(eqSettings) }
        // The mix starts silent; `play` fades up from here.
        graph.shared.scheduleFade(from: 0, to: 0, startSample: 0, lengthSamples: 1)
        lastFade = FadeRecord(from: 0, to: 0, startSample: 0, lengthSamples: 1,
                              scheduledAtSample: graph.shared.currentSampleTime, purpose: .transport)
        writeMasterGain()
        graph.bellRenderer.setTargetGain(bellGain)
        tapInstalled = false
        applySpectrum()
        observeConfigurationChanges(of: graph)
    }

    private func observeConfigurationChanges(of graph: AudioGraph) {
        if let configObserver {
            NotificationCenter.default.removeObserver(configObserver)
            self.configObserver = nil
        }
        guard case .live = mode else { return }
        configObserver = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange,
                                                                object: graph.engine, queue: nil) { [weak self] _ in
            guard let self else { return }
            self.scheduler.async { [weak self] in
                self?.handleConfigurationChange()
            }
        }
    }

    // MARK: - Layers

    /// Attaches a layer created on the main actor for the current graph.
    func attachLayer(_ runtime: LayerRuntime) {
        guard let graph, runtime.graphGeneration == graph.generation, !runtime.retireRequested else {
            post(.releaseLayer(runtime))
            return
        }
        graph.attachToLayerMixer(runtime.node)
        attachedLayers[ObjectIdentifier(runtime)] = runtime
    }

    /// The main actor already called `chain.beginRemoval`. Detach once the chain is silent (or after 3 s);
    /// immediately when the engine is not rendering.
    func retireLayer(_ runtime: LayerRuntime) {
        let key = ObjectIdentifier(runtime)
        guard let graph, attachedLayers.removeValue(forKey: key) != nil else {
            // Not attached yet (imported layers attach after the feeder prefill): attach will drop it.
            runtime.retireRequested = true
            post(.releaseLayer(runtime))
            return
        }
        if graph.engine.isRunning {
            retiringLayers[key] = RetiringLayer(runtime: runtime, since: clock.now)
            updateTimers()
        } else {
            graph.detach(runtime.node)
            releaseLater(runtime)
        }
    }

    private func releaseLater(_ runtime: LayerRuntime) {
        // One more beat after detaching before the main actor may free chain and node.
        scheduler.after(Self.releaseDelay) { [weak self] in
            self?.post(.releaseLayer(runtime))
        }
    }

    // MARK: - Transport

    func play(fadeIn: Double) {
        guard graph != nil else { return }
        switch state {
        case .unprepared, .starting, .playing:
            return
        default:
            break
        }
        stopToken &+= 1
        state = .starting
        do {
            try activateSession()
            try startEngine()
        } catch let error as EngineError {
            handleStartFailure(error)
            return
        } catch {
            handleStartFailure(.engineStartFailed(0))
            return
        }
        startRetryUsed = false
        pendingFade = .none
        let now = clock.now
        if let plan = sleepPlan, now >= plan.fadeEnd {
            sleepPlan = nil
        }
        sleepPlan?.installedStart = nil
        // Inside the sleep window the mix comes back only to where the sleep curve is now.
        scheduleFade(to: sleepCurveLevel(at: now) ?? 1, seconds: max(0.01, fadeIn), purpose: .transport)
        state = .playing
        post(.playing(true))
        post(.event(.started))
        updateTimers()
    }

    func pause(fadeOut: Double) {
        guard graph != nil else { return }
        switch state {
        case .playing, .starting, .pausing:
            break
        default:
            return
        }
        scheduleFade(to: 0, seconds: max(Self.minimumPauseFadeSeconds, fadeOut), purpose: .transport)
        pendingFade = .pause
        sleepPlan?.installedStart = nil
        state = .pausing
        updateTimers()
    }

    func stop() {
        guard let graph, state != .unprepared else { return }
        stopToken &+= 1
        let token = stopToken
        pendingFade = .none
        sleepPlan = nil
        cancelBells()
        lastCueAt = nil
        lastBellDue = nil
        if let player = preview {
            player.requestStop(fadeSeconds: Self.stopFadeSeconds, sampleRate: graph.sampleRate)
            retiringPreviews.append(RetiringPreview(player: player, since: clock.now))
            preview = nil
        }
        previewEndedAt = nil
        setDuck(targetDb: 0, seconds: 0)
        state = .stopped
        if graph.engine.isRunning {
            scheduleFade(to: 0, seconds: Self.stopFadeSeconds, purpose: .transport)
            scheduler.after(Self.stopFadeSeconds + 0.05) { [weak self] in
                guard let self, self.stopToken == token, self.state == .stopped else { return }
                self.finalizeStop()
            }
        } else {
            finalizeStop()
        }
        updateTimers()
    }

    /// After a graph rebuild, once the main actor has re-attached the layers.
    func resumeAfterRebuild() {
        play(fadeIn: Self.rebuildResumeFadeSeconds)
    }

    private func finalizeStop() {
        guard let graph else { return }
        if graph.engine.isRunning {
            graph.engine.stop()
        }
        deactivateSession()
        detachAllRetiring()
        updateTimers()
    }

    private func pauseEngine() {
        guard let graph, graph.engine.isRunning else { return }
        graph.engine.pause()
    }

    private func detachAllRetiring() {
        guard let graph else { return }
        for item in retiringLayers.values {
            graph.detach(item.runtime.node)
            releaseLater(item.runtime)
        }
        retiringLayers.removeAll()
        for item in retiringPreviews {
            graph.detach(item.player.node)
        }
        retiringPreviews.removeAll()
    }

    private func startEngine() throws {
        guard let graph else { throw EngineError.notPrepared }
        if graph.engine.isRunning { return }
        do {
            try graph.engine.start()
        } catch {
            throw EngineError.engineStartFailed(OSStatus(truncatingIfNeeded: (error as NSError).code))
        }
        applySpectrum()
    }

    private func handleStartFailure(_ error: EngineError) {
        EngineLog.engine.error("Start failed: \(String(describing: error), privacy: .public)")
        if case .sessionActivationFailed = error {
            state = .failed
            post(.playing(false))
            post(.event(.failed(Self.busyMessage)))
            return
        }
        if !startRetryUsed {
            // docs/03 mục 19: rebuild the graph once, then try again.
            startRetryUsed = true
            rebuildGraph(reason: .startFailure, resume: true)
        } else {
            startRetryUsed = false
            state = .failed
            post(.playing(false))
            post(.event(.failed(Self.startFailedMessage)))
        }
    }

    // MARK: - Session (iOS)

    private func activateSession() throws {
        #if os(iOS)
        guard let session else { return }
        if !categoryConfigured { configureSessionCategory() }
        var lastError: NSError?
        for attempt in 0..<3 {
            do {
                try session.activate()
                return
            } catch {
                lastError = error as NSError
                EngineLog.session.error("setActive(true) failed, attempt \(attempt + 1)")
                if attempt < 2 { Thread.sleep(forTimeInterval: 1) }
            }
        }
        throw EngineError.sessionActivationFailed(OSStatus(truncatingIfNeeded: lastError?.code ?? 0))
        #endif
    }

    private func deactivateSession() {
        #if os(iOS)
        session?.deactivate()
        #endif
    }

    #if os(iOS)
    private func configureSessionCategory() {
        guard let session else { return }
        do {
            try session.configure(mixWithOthers: mixWithOthers)
            categoryConfigured = true
        } catch {
            categoryConfigured = false
            EngineLog.session.error("setCategory failed: \(String(describing: error), privacy: .public)")
        }
    }
    #endif

    func setMixWithOthers(_ enabled: Bool) {
        mixWithOthers = enabled
        #if os(iOS)
        configureSessionCategory()
        #endif
    }

    // MARK: - Fades

    private func scheduleFade(to target: Float, seconds: Double, delaySamples: Double = 0, from explicitFrom: Float? = nil,
                              purpose: FadePurpose) {
        guard let graph else { return }
        let shared = graph.shared
        let now = shared.currentSampleTime
        let from = explicitFrom ?? currentLevel()
        let length = max(1, seconds * graph.sampleRate)
        let start = now + max(0, delaySamples)
        _ = shared.consumeReachedZero()
        shared.scheduleFade(from: from, to: target, startSample: start, lengthSamples: length)
        lastFade = FadeRecord(from: from, to: target, startSample: start, lengthSamples: length,
                              scheduledAtSample: now, purpose: purpose)
    }

    /// Fade level now. Before anything rendered since the last schedule, that schedule's starting level.
    private func currentLevel() -> Float {
        guard let graph else { return 0 }
        if graph.shared.currentSampleTime > lastFade.scheduledAtSample {
            return graph.shared.currentFadeLevel
        }
        return lastFade.from
    }

    private var lastFadeFinished: Bool {
        guard let graph else { return true }
        return graph.shared.currentSampleTime >= lastFade.endSample + Self.fadeCompletionMarginSeconds * graph.sampleRate
    }

    // MARK: - Sleep timer (docs/03 mục 10)

    func scheduleSleep(fadeStart: Date, fadeEnd: Date) {
        sleepPlan = SleepPlan(fadeStart: fadeStart, fadeEnd: max(fadeStart, fadeEnd), installedStart: nil)
        if pendingFade == .sleepStop {
            // Replacing a sleep fade that may already be running: return to full level first.
            pendingFade = .none
            if currentLevel() < 0.999 {
                scheduleFade(to: 1, seconds: Self.cancelSleepFadeSeconds, purpose: .transport)
            }
        }
        if canInstallSleepFade {
            installSleepFade()
        }
        updateTimers()
    }

    func cancelSleep() {
        sleepPlan = nil
        if pendingFade == .sleepStop {
            pendingFade = .none
            scheduleFade(to: 1, seconds: Self.cancelSleepFadeSeconds, purpose: .transport)
        }
    }

    /// The single fade slot is free for the sleep fade: playing, no pause pending, and the last transport fade done.
    private var canInstallSleepFade: Bool {
        guard state == .playing, pendingFade == .none, sleepPlan?.installedStart == nil, sleepPlan != nil else { return false }
        return lastFade.purpose == .sleep || lastFadeFinished
    }

    private func installSleepFade() {
        guard let graph, var plan = sleepPlan else { return }
        let now = clock.now
        if now >= plan.fadeEnd {
            sleepPlan = nil
            return
        }
        let level = currentLevel()
        if now >= plan.fadeStart {
            scheduleFade(to: 0, seconds: plan.fadeEnd.timeIntervalSince(now), from: level, purpose: .sleep)
        } else {
            let delay = plan.fadeStart.timeIntervalSince(now) * graph.sampleRate
            scheduleFade(to: 0, seconds: plan.fadeEnd.timeIntervalSince(plan.fadeStart), delaySamples: delay,
                         from: level, purpose: .sleep)
        }
        plan.installedStart = lastFade.startSample
        sleepPlan = plan
        pendingFade = .sleepStop
    }

    /// Value of the 1 → 0 raised-cosine sleep curve at `date`, or nil outside the fade window.
    private func sleepCurveLevel(at date: Date) -> Float? {
        guard let plan = sleepPlan, date >= plan.fadeStart else { return nil }
        let total = plan.fadeEnd.timeIntervalSince(plan.fadeStart)
        guard total > 0 else { return 0 }
        let progress = min(1, max(0, date.timeIntervalSince(plan.fadeStart) / total))
        return Float(0.5 + 0.5 * cos(Double.pi * progress))
    }

    // MARK: - Gains

    /// `master` = masterVolume² × maxVolume (un-ducked); `bell` = bellGain of docs/03 mục 11.
    func setGains(master: Float, bell: Float) {
        masterGainFull = master
        bellGain = bell
        writeMasterGain()
        preview?.setMasterGain(master)
        graph?.bellRenderer.setTargetGain(bell)
    }

    private func writeMasterGain() {
        graph?.shared.setMasterGain(masterGainFull * powf(10, duckDb / 20))
    }

    /// Preview ducking (R-F02-7): the mix goes to −10 dB while a preview plays, back in 0.5 s.
    private func setDuck(targetDb: Float, seconds: Double) {
        duckTargetDb = targetDb
        if seconds <= 0 || abs(duckTargetDb - duckDb) < 0.01 {
            duckDb = targetDb
            duckTimer?.cancel()
            duckTimer = nil
            writeMasterGain()
            return
        }
        duckRateDbPerSecond = abs(duckTargetDb - duckDb) / Float(seconds)
        if duckTimer == nil {
            duckTimer = scheduler.repeating(every: Self.duckInterval, leeway: 0.005) { [weak self] in
                self?.duckTick()
            }
        }
    }

    private func duckTick() {
        let step = duckRateDbPerSecond * Float(Self.duckInterval)
        if abs(duckTargetDb - duckDb) <= step {
            duckDb = duckTargetDb
            duckTimer?.cancel()
            duckTimer = nil
        } else {
            duckDb += duckTargetDb > duckDb ? step : -step
        }
        writeMasterGain()
    }

    // MARK: - EQ

    func setEQ(_ eq: EQSettings) {
        eqSettings = eq
        eqController?.apply(eq)
    }

    // MARK: - Bells and cues (docs/03 mục 11)

    func scheduleBell(code: Int32, strikes: Int, firstDue: Date, interval: Double) {
        guard graph != nil, strikes > 0 else { return }
        bells.add(code: code, strikes: strikes, firstDue: firstDue, interval: interval)
        ensureAuxAlive()
        bellTick()
        updateTimers()
    }

    func cancelBells() {
        bells.removeAll()
        inFlightBells.removeAll()
        _ = graph?.bellQueue.push(AudioEvent(sampleTime: 0, type: AudioEvent.cancelAll, a: 0, b: 0))
        updateTimers()
    }

    func playCue(code: Int32) {
        guard let graph else { return }
        ensureAuxAlive()
        _ = graph.bellQueue.push(AudioEvent(sampleTime: 0, type: AudioEvent.cue, a: code, b: 1))
        lastCueAt = clock.now
        updateTimers()
    }

    private func bellTick() {
        guard let graph else { return }
        let now = clock.now
        let sampleNow = graph.shared.currentSampleTime
        let horizon = now.addingTimeInterval(Self.bellLookahead)
        while let item = bells.next, item.due <= horizon {
            let offset = max(0, item.due.timeIntervalSince(now)) * graph.sampleRate
            let event = AudioEvent(sampleTime: sampleNow + offset, type: AudioEvent.bell, a: item.code, b: item.velocity)
            guard graph.bellQueue.push(event) else { break }
            bells.removeFirst()
            inFlightBells.append(item)
            lastBellDue = max(lastBellDue ?? item.due, item.due)
        }
        inFlightBells.removeAll { $0.due < now.addingTimeInterval(-1) }
        updateTimers()
    }

    private func keepAlive(at now: Date) -> Bool {
        if bells.hasPending || preview != nil || !retiringPreviews.isEmpty { return true }
        if let due = lastBellDue, now.timeIntervalSince(due) < Self.bellKeepAliveSeconds { return true }
        if let cue = lastCueAt, now.timeIntervalSince(cue) < Self.cueKeepAliveSeconds { return true }
        if let ended = previewEndedAt, now.timeIntervalSince(ended) < Self.previewKeepAliveSeconds { return true }
        return false
    }

    /// Bells, cues and previews must sound even when the mix is off: run the engine with the mix silent.
    private func ensureAuxAlive() {
        switch state {
        case .playing, .starting, .pausing, .idleAlive, .unprepared, .interrupted:
            return
        case .ready, .paused, .stopped, .failed:
            break
        }
        stopToken &+= 1
        if currentLevel() > 0 || lastFade.to > 0 {
            scheduleFade(to: 0, seconds: 0.01, purpose: .transport)
        }
        do {
            try activateSession()
            try startEngine()
            state = .idleAlive
        } catch {
            EngineLog.engine.error("Cannot start engine for bells or preview: \(String(describing: error), privacy: .public)")
        }
        updateTimers()
    }

    // MARK: - Preview (docs/03 mục 15)

    func startPreview(_ player: PreviewPlayer) {
        guard let graph, state != .unprepared, player.graphGeneration == graph.generation else { return }
        let now = clock.now
        if let old = preview {
            old.requestStop(fadeSeconds: 0.2, sampleRate: graph.sampleRate)
            retiringPreviews.append(RetiringPreview(player: old, since: now))
        }
        graph.attachToLayerMixer(player.node)
        player.setMasterGain(masterGainFull)
        preview = player
        previewEndedAt = nil
        setDuck(targetDb: Self.previewDuckDb, seconds: Self.previewDuckDownSeconds)
        ensureAuxAlive()
        updateTimers()
    }

    func stopPreview(fadeSeconds: Double) {
        guard let graph, let player = preview else { return }
        player.requestStop(fadeSeconds: fadeSeconds, sampleRate: graph.sampleRate)
        endPreview(player)
    }

    private func endPreview(_ player: PreviewPlayer) {
        let now = clock.now
        retiringPreviews.append(RetiringPreview(player: player, since: now))
        preview = nil
        previewEndedAt = now
        setDuck(targetDb: 0, seconds: Self.previewDuckUpSeconds)
        updateTimers()
    }

    // MARK: - Spectrum (docs/03 mục 17)

    func setSpectrumEnabled(_ enabled: Bool) {
        spectrumRequested = enabled
        applySpectrum()
        updateIOBufferDuration()
    }

    private func applySpectrum() {
        guard let graph else { return }
        let wanted = spectrumRequested && !thermalThrottled && !perfThrottled
        if wanted && !tapInstalled {
            spectrum.install(on: graph.limiter, sampleRate: graph.sampleRate)
            tapInstalled = true
        } else if !wanted && tapInstalled {
            spectrum.remove(from: graph.limiter)
            tapInstalled = false
        }
    }

    private func updateIOBufferDuration() {
        #if os(iOS)
        guard let session else { return }
        let duration: Double
        if isInBackground || thermalThrottled {
            duration = 0.05
        } else if spectrumRequested {
            duration = 0.01
        } else {
            duration = 0.023
        }
        session.setPreferredIOBufferDuration(duration)
        #endif
    }

    // MARK: - Cleanup timer (4 Hz)

    private func cleanupTick() {
        guard let graph else { return }
        let now = clock.now
        cleanupTicks &+= 1
        _ = graph.shared.consumeReachedZero()

        switch pendingFade {
        case .pause where state == .pausing && lastFadeFinished:
            pendingFade = .none
            if keepAlive(at: now) {
                state = .idleAlive
            } else {
                pauseEngine()
                state = .paused
            }
        case .sleepStop where state == .playing && lastFade.purpose == .sleep && lastFadeFinished:
            pendingFade = .none
            sleepPlan = nil
            post(.playing(false))
            post(.event(.fadeOutCompleted))
            if keepAlive(at: now) {
                state = .idleAlive
            } else {
                state = .stopped
                if graph.engine.isRunning { graph.engine.stop() }
                deactivateSession()
                detachAllRetiring()
            }
        default:
            break
        }

        if canInstallSleepFade {
            installSleepFade()
        } else if pendingFade == .sleepStop, cleanupTicks % Self.sleepReanchorEveryTicks == 0 {
            reanchorSleepFadeIfDrifted(now: now)
        }

        for (key, item) in retiringLayers {
            if item.runtime.chain.isFinishedRemoving || now.timeIntervalSince(item.since) >= Self.forceDetachSeconds {
                graph.detach(item.runtime.node)
                retiringLayers[key] = nil
                releaseLater(item.runtime)
            }
        }
        if let player = preview, player.isFinished {
            endPreview(player)
        }
        retiringPreviews.removeAll { item in
            guard item.player.isFinished || now.timeIntervalSince(item.since) >= Self.forceDetachSeconds else { return false }
            graph.detach(item.player.node)
            return true
        }
        if state == .idleAlive && !keepAlive(at: now) {
            pauseEngine()
            state = .paused
        }
        if cleanupTicks % Self.perfLogEveryTicks == 0 {
            logPerf(graph)
        }
        updateTimers()
    }

    private func reanchorSleepFadeIfDrifted(now: Date) {
        guard let graph, let plan = sleepPlan, let installed = plan.installedStart else { return }
        let sampleNow = graph.shared.currentSampleTime
        guard sampleNow < installed - graph.sampleRate else { return }
        let desired = sampleNow + plan.fadeStart.timeIntervalSince(now) * graph.sampleRate
        if abs(desired - installed) > Self.sleepReanchorThresholdSeconds * graph.sampleRate {
            sleepPlan?.installedStart = nil
            installSleepFade()
        }
    }

    private func logPerf(_ graph: AudioGraph) {
        guard perf.isEnabled else { return }
        let snapshot = perf.takeSnapshot(sampleRate: graph.sampleRate)
        guard snapshot.calls > 0 else { return }
        EngineLog.perf.debug("render avg \(snapshot.averageCallMs) ms, max call \(snapshot.maxCallMs) ms, max cycle \(snapshot.maxCycleMs) ms, load \(snapshot.maxCycleLoad)")
        if snapshot.maxCycleLoad > 0.8 && !perfThrottled {
            perfThrottled = true
            EngineLog.perf.error("Render used more than 80% of a block; spectrum turned off")
            applySpectrum()
        }
    }

    private func updateTimers() {
        let running = graph?.engine.isRunning == true
        let needsCleanup = running || !retiringLayers.isEmpty || !retiringPreviews.isEmpty || preview != nil || pendingFade != .none
        if needsCleanup, cleanupTimer == nil {
            cleanupTimer = scheduler.repeating(every: Self.cleanupInterval, leeway: 0.05) { [weak self] in
                self?.cleanupTick()
            }
        } else if !needsCleanup, let timer = cleanupTimer {
            timer.cancel()
            cleanupTimer = nil
        }
        if bells.hasPending, bellTimer == nil {
            bellTimer = scheduler.repeating(every: Self.bellInterval, leeway: 0.01) { [weak self] in
                self?.bellTick()
            }
        } else if !bells.hasPending, let timer = bellTimer {
            timer.cancel()
            bellTimer = nil
        }
    }

    // MARK: - Rebuild (media services reset, sample-rate change, start failure)

    private func rebuildGraph(reason: RebuildReason, resume: Bool) {
        guard let old = graph else { return }
        let now = clock.now
        if tapInstalled {
            spectrum.remove(from: old.limiter)
            tapInstalled = false
        }
        if old.engine.isRunning {
            old.engine.stop()
        }
        // Bells already handed to the old BellNode but not yet due go back to the schedule.
        for item in inFlightBells where item.due > now {
            bells.add(item)
        }
        inFlightBells.removeAll()
        attachedLayers.removeAll()
        retiringLayers.removeAll()
        if preview != nil { previewEndedAt = now }
        preview = nil
        retiringPreviews.removeAll()
        setDuck(targetDb: 0, seconds: 0)
        pendingFade = .none
        sleepPlan?.installedStart = nil
        eqController = nil
        graph = nil
        #if os(iOS)
        if reason == .mediaReset { configureSessionCategory() }
        #endif
        let newGraph: AudioGraph
        do {
            newGraph = try makeGraph(generation: old.generation + 1)
        } catch {
            EngineLog.graph.error("Graph rebuild failed: \(String(describing: error), privacy: .public)")
            state = .failed
            post(.playing(false))
            post(.event(.failed(Self.startFailedMessage)))
            return
        }
        install(newGraph)
        state = .ready
        EngineLog.graph.notice("Graph rebuilt at \(newGraph.sampleRate) Hz")
        if reason == .mediaReset {
            post(.event(.mediaServicesReset))
        }
        post(.graphRebuilt(newGraph.context, resume: resume))
        if !resume && keepAlive(at: now) {
            ensureAuxAlive()
            bellTick()
        }
        updateTimers()
    }

    private func outputSampleRate(of graph: AudioGraph) -> Double {
        switch mode {
        case .live:
            return graph.engine.outputNode.outputFormat(forBus: 0).sampleRate
        case .offline:
            return offlineSampleRate
        }
    }

    /// `AVAudioEngineConfigurationChange` (docs/03 mục 13).
    func handleConfigurationChange() {
        guard let graph else { return }
        let rate = outputSampleRate(of: graph)
        let wasRunning = [State.playing, .starting, .pausing, .idleAlive].contains(state)
        if rate > 0 && abs(rate - graph.sampleRate) > 0.5 {
            rebuildGraph(reason: .sampleRateChange, resume: state == .playing || state == .starting)
        } else if wasRunning && !graph.engine.isRunning {
            do {
                try startEngine()
            } catch let error as EngineError {
                handleStartFailure(error)
                return
            } catch {
                handleStartFailure(.engineStartFailed(0))
                return
            }
            if state == .playing {
                sleepPlan?.installedStart = nil
                if pendingFade == .sleepStop {
                    pendingFade = .none
                }
                post(.event(.started))
            }
            updateTimers()
        }
    }

    // MARK: - System events (iOS; tests call them directly)

    func interruptionBegan(otherAudioPlaying: Bool) {
        switch state {
        case .playing, .starting, .pausing, .idleAlive:
            break
        default:
            return
        }
        wasPlayingBeforeInterruption = state == .playing || state == .starting
        // The system has already stopped I/O; pausing keeps our view (and offline tests) consistent.
        pauseEngine()
        state = .interrupted
        pendingFade = .none
        sleepPlan?.installedStart = nil
        post(.playing(false))
        post(.event(otherAudioPlaying ? .otherAudioTookOver : .interruptionBegan))
        updateTimers()
    }

    func interruptionEnded(shouldResume: Bool) {
        guard state == .interrupted else { return }
        if shouldResume && wasPlayingBeforeInterruption {
            post(.event(.interruptionEnded(shouldResume: true)))
            state = .paused
            play(fadeIn: Self.interruptionResumeFadeSeconds)
        } else {
            state = .paused
            post(.event(.interruptionEnded(shouldResume: false)))
        }
        wasPlayingBeforeInterruption = false
        if keepAlive(at: clock.now) {
            ensureAuxAlive()
        }
    }

    #if os(iOS)
    private func routeChanged(_ change: AudioSessionController.RouteChange) {
        if change.oldDeviceUnavailable && change.previousHadHeadphones {
            post(.requestPause(fadeOutSeconds: 0.3, followUp: .headphonesUnplugged))
        }
        post(.headphoneRoute(change.headphonesNow))
    }

    private func mediaServicesWereReset() {
        guard graph != nil else { return }
        let resume = state == .playing || state == .starting || (state == .interrupted && wasPlayingBeforeInterruption)
        rebuildGraph(reason: .mediaReset, resume: resume)
    }

    private func appDidBecomeActive() {
        isInBackground = false
        if state == .interrupted {
            interruptionEnded(shouldResume: false)
        }
        updateIOBufferDuration()
    }

    private func appDidEnterBackground() {
        isInBackground = true
        updateIOBufferDuration()
        if state == .paused && !keepAlive(at: clock.now) {
            graph?.engine.stop()
            deactivateSession()
            state = .stopped
            updateTimers()
        }
    }

    private func thermalStateChanged(serious: Bool) {
        thermalThrottled = serious
        applySpectrum()
        updateIOBufferDuration()
    }
    #endif

    // MARK: - Offline tests

    /// Renders one block offline. Appends silence when the engine is not running (as the device would).
    func renderOfflineBlock(frames: Int, left: inout [Float], right: inout [Float]) {
        let before = left.count
        if let graph, graph.isOffline, graph.renderOffline(frames: frames, left: &left, right: &right) {
            return
        }
        let missing = before + frames - left.count
        if missing > 0 {
            left.append(contentsOf: repeatElement(0, count: missing))
        }
        let missingRight = left.count - right.count
        if missingRight > 0 {
            right.append(contentsOf: repeatElement(0, count: missingRight))
        }
    }

    /// Pretends the output sample rate changed (offline mode), then handles it like a configuration change.
    func simulateConfigurationChange(sampleRate: Double) {
        offlineSampleRate = sampleRate
        handleConfigurationChange()
    }

    var attachedNodeCount: Int { graph?.engine.attachedNodes.count ?? 0 }
    /// Processing delay of the mix path (the limiter's look-ahead), in frames.
    var mixLatencyFrames: Int {
        guard let graph else { return 0 }
        return Int(((graph.limiter.latency + graph.masterEQ.latency) * graph.sampleRate).rounded())
    }
    var isEngineRunning: Bool { graph?.engine.isRunning ?? false }
    var attachedLayerCount: Int { attachedLayers.count }
    /// Generator of the preview playing now (tests).
    var previewGenerator: SoundGenerator? { preview?.generator }

    // MARK: - Notices

    private func post(_ notice: CoreNotice) {
        mailbox.post(notice)
    }
}
