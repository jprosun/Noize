import AVFoundation
import Foundation
import NoizeCore
import NoizeDSP

/// Offline configuration for tests: manual rendering, no audio session, manual clock (docs/03 mục 20).
enum EngineTestMode {
    case offline(sampleRate: Double, blockSize: Int)
}

/// Bộ máy phát âm thật trên AVAudioEngine (docs/03-AM-THANH.md). Mặt tiền trên main actor: giữ bản sao trạng thái
/// cho giao diện, tạo lớp âm và phát sự kiện; mọi lời gọi AVFoundation chạy trên hàng đợi điều khiển.
@MainActor
public final class NoizeAudioEngine: AudioEngineControlling {
    public private(set) var isPlaying = false
    public private(set) var isHeadphoneRoute = false
    public let events: AsyncStream<EngineEvent>

    private struct BuiltGenerator {
        let generator: SoundGenerator
        let seed: UInt64
        let calibrationDb: Float
        let defaultVolume: Double
        let resolvedParams: [String: Double]
        let tunableKeys: Set<String>
    }

    static let importedPreviewVolume = 0.7
    static let defaultPreviewSeconds = 6.0
    static let layerRemovalSeconds: Float = 1
    static let importedRemovalSeconds: Float = 0.3
    static let stopPreviewSeconds = 0.3
    static let remotePlayFadeSeconds = 1.0
    static let remotePauseFadeSeconds = 0.6

    private let continuation: AsyncStream<EngineEvent>.Continuation
    private let mode: EngineMode
    private let clock: EngineClock
    private let control: ControlScheduler
    private let manualScheduler: ManualScheduler?
    private let mailbox: NoticeMailbox
    private let core: EngineCore
    private let spectrum: SpectrumTap
    private let perf: PerfStats
    private let library: ImportedLibrary
    private let feeder: ImportedFeeder
    private let generatorOverride: ((String, GeneratorConfig) -> SoundGenerator?)?
    private let recordings: RecordingLibrary?
    private let traceClocks: Bool

    private var catalog: Catalog?
    private var context: GraphContext?
    private var layers: [UUID: LayerRuntime] = [:]
    private var retiring: [ObjectIdentifier: LayerRuntime] = [:]
    private var masterVolume: Double = 0.7
    private var maxVolume: Double = 0.85
    private var eq: EQSettings?
    private var mixWithOthers = false
    private var title = "Noize"
    private var nowPlayingProgress: (elapsed: Double, total: Double)?
    private var sleepSchedule: (scheduledAt: Date, end: Date)?
    private var isDraining = false
    private let recordsEvents: Bool
    /// Offline tests only: every emitted event with the clock time it was emitted.
    private(set) var recordedEvents: [(event: EngineEvent, time: Date)] = []
    /// Offline tests only: thread CPU seconds spent rendering blocks, and pumping control and feeder work.
    private(set) var offlineRenderCPUSeconds = 0.0
    private(set) var offlineControlCPUSeconds = 0.0
    #if os(iOS)
    private let nowPlaying = NowPlayingController()
    #endif

    /// Bộ máy thật, phát ra thiết bị âm thanh.
    public convenience init() {
        self.init(mode: .live,
                  clock: SystemEngineClock(),
                  control: QueueScheduler(label: "noize.engine.control", qos: .userInitiated),
                  feeder: QueueScheduler(label: "noize.engine.feeder", qos: .utility),
                  manualScheduler: nil,
                  generatorOverride: nil,
                  recordings: RecordingLibrary.bundled,
                  bellVoiceFactory: { rate in BellVoice(sampleRate: rate) },
                  traceClocks: false)
    }

    /// Offline engine for tests: control work runs inline, timers fire from `pumpControl`, time comes from `clock`.
    convenience init(testMode: EngineTestMode, clock: TestClock,
                     generatorOverride: ((String, GeneratorConfig) -> SoundGenerator?)? = nil,
                     bellVoice: BellVoicing? = nil, traceClocks: Bool = false, recordings: RecordingLibrary? = nil) {
        let manual = ManualScheduler(clock: clock)
        let factory: (Double) -> BellVoicing
        if let bellVoice {
            factory = { _ in bellVoice }
        } else {
            factory = { rate in BellVoice(sampleRate: rate) }
        }
        switch testMode {
        case .offline(let sampleRate, let blockSize):
            self.init(mode: .offline(sampleRate: sampleRate, blockSize: max(1, blockSize)), clock: clock, control: manual,
                      feeder: manual, manualScheduler: manual, generatorOverride: generatorOverride,
                      recordings: recordings, bellVoiceFactory: factory, traceClocks: traceClocks)
        }
    }

    private init(mode: EngineMode, clock: EngineClock, control: ControlScheduler, feeder: ControlScheduler,
                 manualScheduler: ManualScheduler?, generatorOverride: ((String, GeneratorConfig) -> SoundGenerator?)?,
                 recordings: RecordingLibrary?, bellVoiceFactory: @escaping (Double) -> BellVoicing, traceClocks: Bool) {
        let (stream, continuation) = AsyncStream.makeStream(of: EngineEvent.self, bufferingPolicy: .bufferingNewest(32))
        events = stream
        self.continuation = continuation
        self.mode = mode
        self.clock = clock
        self.control = control
        self.manualScheduler = manualScheduler
        self.generatorOverride = generatorOverride
        self.recordings = recordings
        self.traceClocks = traceClocks
        recordsEvents = manualScheduler != nil
        let mailbox = NoticeMailbox()
        self.mailbox = mailbox
        let spectrum = SpectrumTap()
        self.spectrum = spectrum
        let perf = PerfStats.makeDefault()
        self.perf = perf
        let library = ImportedLibrary()
        self.library = library
        self.feeder = ImportedFeeder(scheduler: feeder, library: library)
        core = EngineCore(mode: mode, scheduler: control, clock: clock, mailbox: mailbox, spectrum: spectrum, perf: perf,
                          bellVoiceFactory: bellVoiceFactory)
        if case .live = mode {
            mailbox.setWaker { [weak self] in
                Task { @MainActor [weak self] in
                    self?.drainNotices()
                }
            }
        }
    }

    // MARK: - Lifecycle

    public func prepare(catalog: Catalog) throws {
        self.catalog = catalog
        guard context == nil else { return }
        do {
            // Runs once, before any other command, so nothing else touches the core yet.
            context = try core.buildInitialGraph(mixWithOthers: mixWithOthers)
        } catch {
            throw EngineError.graphBuildFailed
        }
        pushGains()
        #if os(iOS)
        if case .live = mode {
            let core = self.core
            control.async { core.startObservingSystem() }
            nowPlaying.activate(NowPlayingController.Commands(
                play: { [weak self] in Task { @MainActor [weak self] in self?.remotePlay() } },
                pause: { [weak self] in Task { @MainActor [weak self] in self?.remotePause() } },
                toggle: { [weak self] in Task { @MainActor [weak self] in self?.remoteToggle() } }
            ))
            updateNowPlaying()
        }
        #endif
        drainNotices()
    }

    // MARK: - Mix

    public func apply(_ mix: MixState) {
        guard context != nil, catalog != nil else { return }
        if mix.title != title {
            title = mix.title
            updateNowPlaying()
        }
        let wanted = Array(mix.layers.prefix(MixState.maxLayers))
        let wantedIDs = Set(wanted.map(\.id))
        for (id, runtime) in layers where !wantedIDs.contains(id) {
            retire(runtime, fadeSeconds: Self.layerRemovalSeconds)
        }
        for (index, layer) in wanted.enumerated() {
            if let runtime = layers[layer.id] {
                if runtime.soundID != layer.soundID {
                    retire(runtime, fadeSeconds: Self.layerRemovalSeconds)
                    addLayer(layer, slot: index)
                } else {
                    applySettings(layer, to: runtime, initial: false)
                }
            } else {
                addLayer(layer, slot: index)
            }
        }
        setMasterVolume(mix.masterVolume)
        setEQ(mix.eq)
        drainNotices()
    }

    public func updateLayer(_ layer: LayerState) {
        guard let runtime = layers[layer.id] else { return }
        if runtime.soundID != layer.soundID {
            let slot = runtime.slot
            retire(runtime, fadeSeconds: Self.layerRemovalSeconds)
            addLayer(layer, slot: slot)
        } else {
            applySettings(layer, to: runtime, initial: false)
        }
        drainNotices()
    }

    public func setLayerParameter(layerID: UUID, key: String, value: Double) {
        guard let runtime = layers[layerID], runtime.tunableKeys.contains(key), value.isFinite else { return }
        runtime.chain.setParameter(key, value: Float(value))
        runtime.resolvedParams[key] = value
        runtime.layerState.params[key] = value
    }

    public func setMasterVolume(_ value: Double) {
        let volume = Self.clamp(value, 0, 1)
        guard volume != masterVolume else { return }
        masterVolume = volume
        pushGains()
    }

    public func setMaxVolume(_ value: Double) {
        let volume = Self.clamp(value, 0, 1)
        guard volume != maxVolume else { return }
        maxVolume = volume
        pushGains()
    }

    public func setEQ(_ eq: EQSettings) {
        guard eq != self.eq else { return }
        self.eq = eq
        let core = self.core
        control.async { core.setEQ(eq) }
    }

    // MARK: - Transport

    public func play(fadeInSeconds: Double) throws {
        guard context != nil else { throw EngineError.notPrepared }
        guard !isPlaying else { return }
        isPlaying = true
        let core = self.core
        let fade = fadeInSeconds.isFinite ? max(0, fadeInSeconds) : 1
        control.async { core.play(fadeIn: fade) }
        updateNowPlaying()
        drainNotices()
    }

    public func pause(fadeOutSeconds: Double) {
        guard context != nil else { return }
        isPlaying = false
        emit(.paused)
        let core = self.core
        let fade = fadeOutSeconds.isFinite ? max(0, fadeOutSeconds) : 0.6
        control.async { core.pause(fadeOut: fade) }
        updateNowPlaying()
        drainNotices()
    }

    public func stop() {
        guard context != nil else { return }
        isPlaying = false
        sleepSchedule = nil
        emit(.stopped)
        let core = self.core
        control.async { core.stop() }
        updateNowPlaying()
        drainNotices()
    }

    // MARK: - Sleep timer

    public func scheduleFadeOut(afterSeconds: Double, durationSeconds: Double) {
        guard context != nil else { return }
        let now = clock.now
        let start = now.addingTimeInterval(afterSeconds.isFinite ? max(0, afterSeconds) : 0)
        let end = start.addingTimeInterval(durationSeconds.isFinite ? max(0, durationSeconds) : 0)
        sleepSchedule = (scheduledAt: now, end: end)
        let core = self.core
        control.async { core.scheduleSleep(fadeStart: start, fadeEnd: end) }
        updateNowPlaying()
        drainNotices()
    }

    public func cancelScheduledFadeOut() {
        guard context != nil else { return }
        sleepSchedule = nil
        let core = self.core
        control.async { core.cancelSleep() }
        updateNowPlaying()
        drainNotices()
    }

    // MARK: - Bells and cues

    public func scheduleBell(_ kind: BellKind, strikes: Int, afterSeconds: Double) {
        guard context != nil, strikes > 0 else { return }
        let due = clock.now.addingTimeInterval(afterSeconds.isFinite ? max(0, afterSeconds) : 0)
        let code = BellScheduler.code(for: kind)
        let interval = BellScheduler.interval(for: kind)
        let core = self.core
        control.async { core.scheduleBell(code: code, strikes: strikes, firstDue: due, interval: interval) }
        drainNotices()
    }

    public func cancelScheduledBells() {
        guard context != nil else { return }
        let core = self.core
        control.async { core.cancelBells() }
        drainNotices()
    }

    public func playCue(_ cue: CueSound) {
        guard context != nil else { return }
        let code = BellScheduler.code(for: cue)
        let core = self.core
        control.async { core.playCue(code: code) }
        drainNotices()
    }

    // MARK: - Now Playing

    public func setNowPlayingProgress(elapsedSeconds: Double?, totalSeconds: Double?) {
        if let elapsedSeconds, let totalSeconds {
            nowPlayingProgress = (elapsed: elapsedSeconds, total: totalSeconds)
        } else {
            nowPlayingProgress = nil
        }
        updateNowPlaying()
    }

    private func updateNowPlaying() {
        #if os(iOS)
        guard case .live = mode, context != nil else { return }
        var progress = nowPlayingProgress
        if progress == nil, let sleep = sleepSchedule {
            let now = clock.now
            progress = (elapsed: now.timeIntervalSince(sleep.scheduledAt), total: sleep.end.timeIntervalSince(sleep.scheduledAt))
        }
        nowPlaying.update(title: title, isPlaying: isPlaying, progress: progress)
        #endif
    }

    private func remotePlay() {
        do {
            try play(fadeInSeconds: Self.remotePlayFadeSeconds)
        } catch {
            EngineLog.engine.error("Remote play failed: \(String(describing: error), privacy: .public)")
        }
    }

    private func remotePause() {
        pause(fadeOutSeconds: Self.remotePauseFadeSeconds)
    }

    private func remoteToggle() {
        if isPlaying {
            remotePause()
        } else {
            remotePlay()
        }
    }

    // MARK: - Spectrum

    public func setSpectrumEnabled(_ enabled: Bool) {
        guard context != nil else { return }
        let core = self.core
        control.async { core.setSpectrumEnabled(enabled) }
    }

    public func currentSpectrum() -> [Float] {
        spectrum.current()
    }

    // MARK: - Preview

    public func preview(soundID: String, seconds: Double) {
        guard let context, let catalog,
              let built = makeGenerator(soundID: soundID, slot: LayerSeed.previewSlot, overrides: [:], context: context, catalog: catalog) else {
            EngineLog.engine.error("Preview: unknown sound \(soundID, privacy: .public)")
            return
        }
        let staticGain = powf(10, built.calibrationDb / 20) * Float(built.defaultVolume * built.defaultVolume)
        let master = Float(masterVolume * masterVolume * maxVolume)
        let length = seconds.isFinite && seconds > 0 ? seconds : Self.defaultPreviewSeconds
        let player = PreviewPlayer(soundID: soundID, generator: built.generator, staticGain: staticGain, seconds: length,
                                   context: context, masterGain: master)
        let core = self.core
        let control = self.control
        if let client = player.feederClient {
            feeder.start(client) {
                control.async { core.startPreview(player) }
            }
        } else {
            control.async { core.startPreview(player) }
        }
        drainNotices()
    }

    public func stopPreview() {
        guard context != nil else { return }
        let core = self.core
        control.async { core.stopPreview(fadeSeconds: Self.stopPreviewSeconds) }
        drainNotices()
    }

    // MARK: - Imported sounds

    @discardableResult
    public func registerImported(_ sound: ImportedSound, fileURL: URL) throws -> TimeInterval {
        let duration = try ImportedLibrary.inspect(fileURL)
        library.register(id: sound.id, url: fileURL, duration: duration)
        feeder.measureLoudness(id: sound.id, url: fileURL)
        return duration
    }

    public func unregisterImported(_ id: UUID) {
        for runtime in layers.values where runtime.importedGenerator?.importedID == id {
            retire(runtime, fadeSeconds: Self.importedRemovalSeconds)
        }
        library.remove(id)
        drainNotices()
    }

    public func setMixWithOthers(_ enabled: Bool) {
        mixWithOthers = enabled
        let core = self.core
        control.async { core.setMixWithOthers(enabled) }
    }

    // MARK: - Layers

    @discardableResult
    private func addLayer(_ layer: LayerState, slot: Int) -> LayerRuntime? {
        guard let context, let catalog, layers.count < MixState.maxLayers else { return nil }
        guard let built = makeGenerator(soundID: layer.soundID, slot: slot, overrides: layer.params, context: context, catalog: catalog) else {
            EngineLog.engine.error("Layer skipped: unknown sound \(layer.soundID, privacy: .public)")
            return nil
        }
        let runtime = LayerRuntime(layer: layer, slot: slot, seed: built.seed, generator: built.generator,
                                   calibrationGainDb: built.calibrationDb, context: context, perf: perf,
                                   traceClocks: traceClocks, resolvedParams: built.resolvedParams, tunableKeys: built.tunableKeys)
        applySettings(layer, to: runtime, initial: true)
        layers[layer.id] = runtime
        let core = self.core
        let control = self.control
        if let client = runtime.feederClient {
            feeder.start(client) {
                control.async { core.attachLayer(runtime) }
            }
        } else {
            control.async { core.attachLayer(runtime) }
        }
        return runtime
    }

    private func retire(_ runtime: LayerRuntime, fadeSeconds: Float) {
        if layers[runtime.layerID] === runtime {
            layers[runtime.layerID] = nil
        }
        runtime.phase = .retiring
        retiring[ObjectIdentifier(runtime)] = runtime
        runtime.chain.beginRemoval(fadeSeconds: fadeSeconds)
        let core = self.core
        control.async { core.retireLayer(runtime) }
    }

    private func applySettings(_ layer: LayerState, to runtime: LayerRuntime, initial: Bool) {
        let old = runtime.layerState
        let chain = runtime.chain
        if initial || old.volume != layer.volume { chain.setVolume(Float(Self.clamp(layer.volume, 0, 1))) }
        if initial || old.pan != layer.pan { chain.setPan(Float(Self.clamp(layer.pan, -1, 1))) }
        if initial || old.muted != layer.muted { chain.setMuted(layer.muted) }
        if initial || old.lowCutHz != layer.lowCutHz { chain.setLowCut(Float(Self.clamp(layer.lowCutHz, 20, 2000))) }
        if initial || old.highCutHz != layer.highCutHz { chain.setHighCut(Float(Self.clamp(layer.highCutHz, 200, 20_000))) }
        if initial || old.animate != layer.animate { chain.setAnimate(Float(Self.clamp(layer.animate, 0, 1))) }
        if !initial, old.params != layer.params, let catalog, let sound = catalog.sound(runtime.soundID) {
            let resolved = catalog.resolvedParams(for: sound, overrides: layer.params)
            for (key, value) in resolved where runtime.tunableKeys.contains(key) && runtime.resolvedParams[key] != value && value.isFinite {
                chain.setParameter(key, value: Float(value))
            }
            runtime.resolvedParams = resolved
        }
        runtime.layerState = layer
    }

    private func makeGenerator(soundID: String, slot: Int, overrides: [String: Double], context: GraphContext,
                               catalog: Catalog) -> BuiltGenerator? {
        let seed = LayerSeed.make(soundID: soundID, slot: slot)
        if soundID.hasPrefix("user:") {
            guard let id = UUID(uuidString: String(soundID.dropFirst(5))), let entry = library.entry(id) else { return nil }
            let generator = FileLoopGenerator(importedID: id, url: entry.url, engineFormat: context.format,
                                              gainDb: entry.gainDb ?? ImportedLibrary.defaultGainDb)
            return BuiltGenerator(generator: generator, seed: seed, calibrationDb: 0, defaultVolume: Self.importedPreviewVolume,
                                  resolvedParams: [:], tunableKeys: [])
        }
        guard let sound = catalog.sound(soundID), let kind = EngineKind(rawValue: sound.engine) else { return nil }
        let resolved = catalog.resolvedParams(for: sound, overrides: overrides)
        let config = GeneratorConfig(sampleRate: context.sampleRate, seed: seed, variant: sound.variant,
                                     params: resolved.mapValues { Float($0) })
        let generator: SoundGenerator
        if let override = generatorOverride?(soundID, config) {
            generator = override
        } else if let plan = recordings?.plan(for: soundID) {
            generator = Self.makeRecordedGenerator(plan: plan, kind: kind, variant: sound.variant, resolved: resolved,
                                                   seed: seed, sampleRate: context.sampleRate)
        } else {
            generator = GeneratorFactory.make(kind, config: config)
        }
        let tunable = Set(catalog.engines[sound.engine]?.params.keys.map { $0 } ?? [])
        return BuiltGenerator(generator: generator, seed: seed, calibrationDb: Float(sound.gainDb),
                              defaultVolume: Self.clamp(sound.defaultVolume, 0, 1), resolvedParams: resolved, tunableKeys: tunable)
    }

    /// A sound from bundled recordings (docs/10 §3), with its algorithmic overlay and fallback.
    nonisolated static func makeRecordedGenerator(plan: RecordedSoundPlan, kind: EngineKind, variant: String, resolved: [String: Double],
                                      seed: UInt64, sampleRate: Double, logStreams: Bool = false) -> RecordingGenerator {
        let algorithmic: ([String: Double]) -> SoundGenerator = { params in
            GeneratorFactory.make(kind, config: GeneratorConfig(sampleRate: sampleRate, seed: seed, variant: variant,
                                                                params: params.mapValues { Float($0) }))
        }
        let overlay = plan.overlay.map { overrides in
            algorithmic(resolved.merging(overrides) { _, override in override })
        }
        return RecordingGenerator(plan: plan, sampleRate: sampleRate, seed: seed, params: resolved, overlay: overlay,
                                  fallbackFactory: algorithmic, logStreams: logStreams)
    }

    private func pushGains() {
        let curve = masterVolume * masterVolume
        let master = Float(curve * maxVolume)
        let bell = Float(min(maxVolume, max(0.15, 1.2 * curve * maxVolume)))
        let core = self.core
        control.async { core.setGains(master: master, bell: bell) }
    }

    private static func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double {
        guard value.isFinite else { return low }
        return min(high, max(low, value))
    }

    private func emit(_ event: EngineEvent) {
        continuation.yield(event)
        if recordsEvents {
            recordedEvents.append((event: event, time: clock.now))
        }
    }

    // MARK: - Notices from the control queue

    /// Processes everything the control queue posted. Re-entrant calls return at once; the outer loop picks up
    /// notices posted while handling.
    func drainNotices() {
        guard !isDraining else { return }
        isDraining = true
        defer { isDraining = false }
        while true {
            let notices = mailbox.drain()
            if notices.isEmpty { break }
            for notice in notices {
                handle(notice)
            }
        }
    }

    private func handle(_ notice: CoreNotice) {
        switch notice {
        case .event(let event):
            emit(event)
        case .playing(let playing):
            if isPlaying != playing {
                isPlaying = playing
                updateNowPlaying()
            }
        case .headphoneRoute(let headphones):
            if headphones != isHeadphoneRoute {
                isHeadphoneRoute = headphones
                emit(.routeChanged(headphones: headphones))
            }
        case .releaseLayer(let runtime):
            retiring[ObjectIdentifier(runtime)] = nil
            if layers[runtime.layerID] === runtime {
                layers[runtime.layerID] = nil
            }
        case .graphRebuilt(let newContext, let resume):
            rebuildLayers(for: newContext, resume: resume)
        case .requestPause(let fadeOutSeconds, let followUp):
            if isPlaying {
                pause(fadeOutSeconds: fadeOutSeconds)
                if let followUp { emit(followUp) }
            }
        }
    }

    /// Recreates every active layer for the new graph with the same slot (so the same seed), then resumes.
    private func rebuildLayers(for newContext: GraphContext, resume: Bool) {
        context = newContext
        let previous = layers.values.sorted { $0.slot < $1.slot }
        layers.removeAll()
        retiring.removeAll()
        for runtime in previous {
            addLayer(runtime.layerState, slot: runtime.slot)
        }
        if resume && isPlaying {
            let core = self.core
            control.async { core.resumeAfterRebuild() }
        }
    }

    // MARK: - Offline test support (test mode only; everything runs inline on the main actor)

    /// Advances the manual clock, firing control and feeder timers that fall due, then handles notices.
    func pumpControl(advance seconds: Double) {
        manualScheduler?.advance(by: seconds)
        drainNotices()
    }

    /// Renders `seconds` of output block by block, pumping the control timers after each block.
    /// While the engine is not running the output is silence and time still passes.
    func renderOffline(seconds: Double) -> (left: [Float], right: [Float]) {
        guard case .offline(_, let blockSize) = mode else { return ([], []) }
        let rate = context?.sampleRate ?? 48_000
        var remaining = Int((seconds * rate).rounded())
        var left: [Float] = []
        var right: [Float] = []
        left.reserveCapacity(remaining)
        right.reserveCapacity(remaining)
        while remaining > 0 {
            let frames = min(blockSize, remaining)
            let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            core.renderOfflineBlock(frames: frames, left: &left, right: &right)
            let rendered = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            pumpControl(advance: Double(frames) / (context?.sampleRate ?? rate))
            let pumped = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            offlineRenderCPUSeconds += Double(rendered - start) * 1e-9
            offlineControlCPUSeconds += Double(pumped - rendered) * 1e-9
            remaining -= frames
        }
        return (left, right)
    }

    func simulateConfigurationChange(sampleRate: Double) {
        core.simulateConfigurationChange(sampleRate: sampleRate)
        drainNotices()
    }

    func simulateInterruptionBegan(otherAudioPlaying: Bool) {
        core.interruptionBegan(otherAudioPlaying: otherAudioPlaying)
        drainNotices()
    }

    func simulateInterruptionEnded(shouldResume: Bool) {
        core.interruptionEnded(shouldResume: shouldResume)
        drainNotices()
    }

    var engineState: EngineCore.State { core.state }
    var attachedNodeCount: Int { core.attachedNodeCount }
    var attachedLayerCount: Int { core.attachedLayerCount }
    var mixLatencyFrames: Int { core.mixLatencyFrames }
    var isEngineRunning: Bool { core.isEngineRunning }
    var graphContext: GraphContext? { context }
    var retiringLayerCount: Int { retiring.count }
    func layerRuntime(for id: UUID) -> LayerRuntime? { layers[id] }
    var previewGenerator: SoundGenerator? { core.previewGenerator }
}
