import AVFoundation
import Foundation

/// Imported sounds registered with the engine (docs/03 mục 16). Thread-safe: the main actor registers,
/// the feeder queue stores the measured loudness, generators read entries.
final class ImportedLibrary: @unchecked Sendable {
    struct Entry: Sendable {
        let id: UUID
        let url: URL
        let duration: TimeInterval
        let gainDb: Float?
    }

    static let minimumSeconds = 4.0
    static let maximumSeconds = 3600.0
    /// Gain used until the loudness measurement is done.
    static let defaultGainDb: Float = -6

    private let lock = NSLock()
    private var entries: [UUID: Entry] = [:]

    /// Opens the file with `AVAudioFile` and decodes a few frames. Returns the duration in seconds.
    static func inspect(_ url: URL) throws -> TimeInterval {
        let file: AVAudioFile
        do {
            file = try AVAudioFile(forReading: url)
        } catch {
            throw EngineError.unsupportedAudioFile
        }
        let format = file.processingFormat
        guard format.channelCount > 0, format.sampleRate > 0, file.length > 0 else {
            throw EngineError.unsupportedAudioFile
        }
        let duration = Double(file.length) / format.sampleRate
        if duration < minimumSeconds { throw EngineError.audioFileTooShort }
        if duration > maximumSeconds { throw EngineError.audioFileTooLong }
        guard let probe = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024) else {
            throw EngineError.unsupportedAudioFile
        }
        do {
            try file.read(into: probe, frameCount: 1024)
        } catch {
            throw EngineError.unsupportedAudioFile
        }
        guard probe.frameLength > 0 else { throw EngineError.unsupportedAudioFile }
        return duration
    }

    /// Adds or replaces an entry. The loudness is measured again for a replaced entry.
    func register(id: UUID, url: URL, duration: TimeInterval) {
        lock.lock()
        entries[id] = Entry(id: id, url: url, duration: duration, gainDb: nil)
        lock.unlock()
    }

    func entry(_ id: UUID) -> Entry? {
        lock.lock()
        defer { lock.unlock() }
        return entries[id]
    }

    /// Stores the measured gain if the entry still points at `url`. Returns false if it was removed or replaced.
    @discardableResult
    func setGain(_ gainDb: Float, for id: UUID, url: URL) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let current = entries[id], current.url == url else { return false }
        entries[id] = Entry(id: id, url: url, duration: current.duration, gainDb: gainDb)
        return true
    }

    func remove(_ id: UUID) {
        lock.lock()
        entries[id] = nil
        lock.unlock()
    }
}
