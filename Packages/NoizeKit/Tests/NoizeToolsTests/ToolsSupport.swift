// Owner: noize-qa. Shared helpers for the loudness calibration and audition export tools (docs/04-DSP-NEN-TANG.md, docs/08-KIEM-THU.md).
import Foundation
import NoizeCore
import NoizeDSP

/// Where the tools read and write. Everything is derived from this file's path so `swift test` works from any cwd.
enum ToolsPaths {
    /// `<repo>/Packages/NoizeKit`
    static let packageRoot: URL = {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { url.deleteLastPathComponent() }   // Tools → NoizeToolsTests → Tests → NoizeKit
        return url
    }()

    static var repoRoot: URL { packageRoot.deletingLastPathComponent().deletingLastPathComponent() }

    static var catalogURL: URL { packageRoot.appendingPathComponent("Sources/NoizeCore/Resources/catalog.json") }

    /// `NOIZE_OUTPUT_DIR` if set, else `<repo>/build/<name>`. The directory is created.
    static func outputDirectory(defaultName: String) -> URL {
        let env = ProcessInfo.processInfo.environment["NOIZE_OUTPUT_DIR"]
        let url: URL
        if let env, !env.isEmpty {
            url = URL(fileURLWithPath: env, isDirectory: true)
        } else {
            url = repoRoot.appendingPathComponent("build/\(defaultName)", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

/// Switches that make the tool suites run only on demand (plain `swift test` skips them).
enum ToolsGate {
    static func isOn(_ key: String) -> Bool {
        let value = ProcessInfo.processInfo.environment[key] ?? ""
        return !value.isEmpty && value != "0"
    }
}

/// Loudness calibration rules from docs/04-DSP-NEN-TANG.md ("Hiệu chỉnh độ to và file nghe thử").
enum Calibration {
    static let sampleRate = 48_000.0
    static let continuousTargetDb = -20.0
    static let tonalTargetDb = -26.0
    static let normalSeconds = 30.0
    static let sparseSeconds = 180.0
    static let maxGainDb = 12.0
    /// Flag a sound whose |gainDb| is above this.
    static let flagGainDb = 9.0
    /// Peak ceiling after gain (−1 dBFS).
    static let peakCeiling = 0.89
    /// Below this the sound is treated as unmeasurable and keeps gainDb = 0.
    static let unmeasurableDb: Float = -70

    /// Sparse sounds need a longer render to contain enough events: thunder, bell, drips and the owl variant of birds.
    static func isSparse(_ sound: SoundDefinition) -> Bool {
        ["thunder", "bell", "drips"].contains(sound.engine) || (sound.engine == "birds" && sound.variant == "owl")
    }

    static func renderSeconds(for sound: SoundDefinition) -> Double { isSparse(sound) ? sparseSeconds : normalSeconds }

    /// −26 dB for frequency sounds (category `frequency`, engine `tone`: pure, binaural, isochronic, Solfeggio), −20 dB for everything else.
    /// Bells, chimes, drones and plucks are `isTonal` but their engines are tuned to the −20 target (docs/04c), so they stay at −20.
    static func targetDb(for sound: SoundDefinition) -> Double { sound.category == "frequency" ? tonalTargetDb : continuousTargetDb }

    /// Largest gain (0.5 dB steps, rounded down) that keeps `peak` (linear) at or below the ceiling; nil when the peak is not measurable.
    static func peakLimitedGainDb(peak: Float) -> Double? {
        guard peak > 0, peak.isFinite else { return nil }
        let limit = 20 * log10(peakCeiling / Double(peak))
        return (limit * 2).rounded(.down) / 2
    }

    /// `clamp(round((target − L) × 2) / 2, −12, +12)`; nil when `L` is not measurable.
    static func gainDb(targetDb: Double, loudnessDb: Float) -> Double? {
        guard loudnessDb.isFinite, loudnessDb >= unmeasurableDb else { return nil }
        let raw = ((targetDb - Double(loudnessDb)) * 2).rounded() / 2
        return min(max(raw, -maxGainDb), maxGainDb)
    }

    /// Generator for a catalog sound at its default parameters, seed `fnv1a64(id)`.
    static func makeGenerator(catalog: Catalog, sound: SoundDefinition, sampleRate: Double = Calibration.sampleRate) -> SoundGenerator? {
        guard let kind = EngineKind(rawValue: sound.engine) else { return nil }
        let params = catalog.resolvedParams(for: sound).mapValues { Float($0) }
        let config = GeneratorConfig(sampleRate: sampleRate, seed: fnv1a64(sound.id), variant: sound.variant, params: params)
        return GeneratorFactory.make(kind, config: config)
    }

    static func render(catalog: Catalog, sound: SoundDefinition, seconds: Double) -> (left: [Float], right: [Float])? {
        guard let generator = makeGenerator(catalog: catalog, sound: sound) else { return nil }
        return RenderHarness.render(generator, sampleRate: sampleRate, seconds: seconds, blockSize: 512)
    }
}

/// Plain-number helpers for the reports.
enum Metrics {
    /// Mean power of both channels in dBFS (same definition as the engine tests).
    static func rmsDb(_ l: [Float], _ r: [Float]) -> Float {
        var sum = 0.0
        for x in l { sum += Double(x) * Double(x) }
        for x in r { sum += Double(x) * Double(x) }
        let power = sum / Double(max(1, l.count + r.count))
        return Float(10 * log10(max(power, 1e-30)))
    }

    static func peakLinear(_ l: [Float], _ r: [Float]) -> Float {
        max(SignalStats.peak(l), SignalStats.peak(r))
    }

    static func db(_ linear: Float) -> Float { Float(20 * log10(max(Double(linear), 1e-30))) }

    static func format(_ value: Float, digits: Int = 1) -> String {
        value.isFinite ? String(format: "%.\(digits)f", Double(value)) : "−∞"
    }

    static func format(_ value: Double, digits: Int = 1) -> String { format(Float(value), digits: digits) }
}

/// Rewrites only the `gainDb` of each sound in a catalog.json text, leaving every other byte as it was.
enum CatalogPatcher {
    static func patch(_ json: String, gains: [String: Double]) -> String {
        let ns = json as NSString
        guard let soundsRange = Optional(ns.range(of: "\"sounds\"")), soundsRange.location != NSNotFound,
              let idRegex = try? NSRegularExpression(pattern: "\"id\"\\s*:\\s*\"([^\"]+)\""),
              let gainRegex = try? NSRegularExpression(pattern: "\"gainDb\"\\s*:\\s*(-?[0-9]+(?:\\.[0-9]+)?(?:[eE][+-]?[0-9]+)?)") else { return json }
        let searchRange = NSRange(location: soundsRange.location, length: ns.length - soundsRange.location)
        let idMatches = idRegex.matches(in: json, range: searchRange)
        var replacements: [(range: NSRange, text: String)] = []
        for (index, match) in idMatches.enumerated() {
            let id = ns.substring(with: match.range(at: 1))
            guard let gain = gains[id] else { continue }
            let end = index + 1 < idMatches.count ? idMatches[index + 1].range.location : ns.length
            let window = NSRange(location: match.range.location, length: end - match.range.location)
            guard let gainMatch = gainRegex.firstMatch(in: json, range: window) else { continue }
            replacements.append((gainMatch.range(at: 1), number(gain)))
        }
        var result = json
        for item in replacements.reversed() {
            guard let range = Range(item.range, in: result) else { continue }
            result.replaceSubrange(range, with: item.text)
        }
        return result
    }

    static func number(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(value)
    }
}
