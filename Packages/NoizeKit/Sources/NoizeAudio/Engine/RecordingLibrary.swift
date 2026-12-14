import AVFoundation
import Foundation

/// Facts about one recording file, read once (docs/10 §3 "Chọn nguồn").
struct RecordingFileInfo: Sendable, Equatable {
    let url: URL
    let frames: Int
    let sampleRate: Double
    let channels: Int

    var seconds: Double { Double(frames) / sampleRate }
}

/// A recorded sound, resolved against the manifest and checked: every file opens and decodes.
struct RecordedSoundPlan: Sendable {
    struct Source: Sendable {
        let recID: String
        let spec: RecordingSpec
        let file: RecordingFileInfo
    }

    struct Bed: Sendable {
        let source: Source
        let at: Double
    }

    let soundID: String
    /// Sorted by `at`.
    let beds: [Bed]
    /// Empty when the sound has no events. All share one sample rate.
    let events: [Source]
    let eventPan: (low: Double, high: Double)
    let eventRegularity: Double
    let overlay: [String: Double]?
    let controls: [ControlSpec]
}

/// The bundled recordings (`Resources/Recordings/recordings.json` and its files) and the choice between a recorded
/// and an algorithmic source for each catalog sound. Thread-safe; file checks are cached per recording.
final class RecordingLibrary: @unchecked Sendable {
    static let minimumBedSeconds = 2.0

    let manifest: RecordingManifest
    let directory: URL
    private let lock = NSLock()
    private var files: [String: RecordingFileInfo?] = [:]
    private var plans: [String: RecordedSoundPlan?] = [:]

    init(manifest: RecordingManifest, directory: URL) {
        self.manifest = manifest
        self.directory = directory
    }

    /// The library bundled in NoizeAudio, loaded once; nil (everything algorithmic) if the manifest is missing or invalid.
    static let bundled: RecordingLibrary? = {
        guard let url = Bundle.module.url(forResource: "recordings", withExtension: "json", subdirectory: "Recordings") else {
            EngineLog.recordings.error("recordings.json is missing from the bundle; every sound stays algorithmic")
            return nil
        }
        do {
            return try RecordingLibrary.load(manifestURL: url)
        } catch {
            EngineLog.recordings.error("recordings.json cannot be read: \(String(describing: error), privacy: .public)")
            return nil
        }
    }()

    /// Decodes a manifest; files are resolved next to it.
    static func load(manifestURL: URL) throws -> RecordingLibrary {
        let manifest = try JSONDecoder().decode(RecordingManifest.self, from: Data(contentsOf: manifestURL))
        return RecordingLibrary(manifest: manifest, directory: manifestURL.deletingLastPathComponent())
    }

    /// The plan of a sound that plays from recordings, or nil when it is not in the manifest or any of its files is
    /// missing, undecodable or of the wrong kind (the layer then uses its algorithmic engine).
    func plan(for soundID: String) -> RecordedSoundPlan? {
        lock.lock()
        defer { lock.unlock() }
        if let cached = plans[soundID] { return cached }
        guard let sound = manifest.sounds[soundID] else { return nil }
        let plan = makePlan(soundID: soundID, sound: sound)
        plans[soundID] = plan
        return plan
    }

    // MARK: - Private (lock held)

    private func makePlan(soundID: String, sound: RecordedSoundSpec) -> RecordedSoundPlan? {
        var beds: [RecordedSoundPlan.Bed] = []
        for bed in sound.beds {
            guard let source = source(bed.rec, soundID: soundID, kinds: [.texture, .cycles]) else { return nil }
            guard source.file.seconds >= Self.minimumBedSeconds else {
                return reject(soundID, "bed \(bed.rec) is shorter than \(Self.minimumBedSeconds) s")
            }
            beds.append(RecordedSoundPlan.Bed(source: source, at: bed.at.isFinite ? min(1, max(0, bed.at)) : 0))
        }
        beds.sort { $0.at < $1.at }
        var events: [RecordedSoundPlan.Source] = []
        for recID in sound.events?.recs ?? [] {
            guard let source = source(recID, soundID: soundID, kinds: [.oneshot]) else { return nil }
            if let first = events.first, first.file.sampleRate != source.file.sampleRate {
                return reject(soundID, "event recordings must share one sample rate")
            }
            events.append(source)
        }
        guard !beds.isEmpty || !events.isEmpty else { return reject(soundID, "no beds and no events") }
        let pan = sound.events?.pan ?? [-0.7, 0.7]
        let panLow = pan.count == 2 && pan[0].isFinite ? min(1, max(-1, pan[0])) : -0.7
        let panHigh = pan.count == 2 && pan[1].isFinite ? min(1, max(-1, pan[1])) : 0.7
        let regularity = sound.events?.regularity ?? 0
        return RecordedSoundPlan(soundID: soundID, beds: beds, events: events,
                                 eventPan: (low: min(panLow, panHigh), high: max(panLow, panHigh)),
                                 eventRegularity: regularity.isFinite ? min(1, max(0, regularity)) : 0,
                                 overlay: sound.overlay, controls: sound.controls)
    }

    private func source(_ recID: String, soundID: String, kinds: Set<RecordingKind>) -> RecordedSoundPlan.Source? {
        guard let spec = manifest.recordings[recID] else { return reject(soundID, "unknown recording \(recID)") }
        guard kinds.contains(spec.kind) else { return reject(soundID, "recording \(recID) has the wrong kind") }
        guard let file = fileInfo(recID, spec: spec) else { return reject(soundID, "recording \(recID) cannot be decoded") }
        return RecordedSoundPlan.Source(recID: recID, spec: spec, file: file)
    }

    private func fileInfo(_ recID: String, spec: RecordingSpec) -> RecordingFileInfo? {
        if let cached = files[recID] { return cached }
        let info = Self.inspect(directory.appendingPathComponent(spec.file))
        files[recID] = info
        return info
    }

    /// Opens the file and decodes its first frames.
    static func inspect(_ url: URL) -> RecordingFileInfo? {
        guard FileManager.default.fileExists(atPath: url.path), let file = try? AVAudioFile(forReading: url) else { return nil }
        let format = file.processingFormat
        let frames = Int(file.length)
        let channels = Int(format.channelCount)
        guard frames > 0, (1...2).contains(channels), format.sampleRate >= 8000, format.sampleRate <= 192_000,
              let probe = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024) else { return nil }
        do {
            try file.read(into: probe, frameCount: AVAudioFrameCount(min(1024, frames)))
        } catch {
            return nil
        }
        guard probe.frameLength > 0 else { return nil }
        return RecordingFileInfo(url: url, frames: frames, sampleRate: format.sampleRate, channels: channels)
    }

    private func reject<T>(_ soundID: String, _ reason: String) -> T? {
        EngineLog.recordings.error("Sound \(soundID, privacy: .public) falls back to its algorithmic engine: \(reason, privacy: .public)")
        return nil
    }
}
