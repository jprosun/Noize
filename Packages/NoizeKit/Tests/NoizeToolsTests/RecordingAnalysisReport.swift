// Owner: noize-sound-recorded. Measures the 30 bundled recordings (docs/10-BAN-THU.md §2, §4).
// Runs only with NOIZE_ANALYZE_RECORDINGS=1; the plain `swift test` skips it. Use scripts/analyze-recordings.sh.
// Writes <out>/report.md, <out>/analysis.json and <out>/recordings.measured.json (the `recordings` object for recordings.json).
import Foundation
import Testing

@Suite struct RecordingAnalysisReport {
    @Test(.enabled(if: ToolsGate.isOn("NOIZE_ANALYZE_RECORDINGS")))
    func testAnalyzeBundledRecordings() throws {
        let data = try Data(contentsOf: RecordingPaths.manifestURL)
        let manifest = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let recordings = try #require(manifest["recordings"] as? [String: [String: Any]])
        let only = ProcessInfo.processInfo.environment["NOIZE_ANALYZE_ONLY"].map { Set($0.split(separator: ",").map(String.init)) }

        var results: [RecordingMeasurement] = []
        for id in recordings.keys.sorted() {
            if let only, !only.contains(id) { continue }
            let file = try #require(recordings[id]?["file"] as? String)
            let profile = try #require(RecordingProfiles.table[id], "no analysis profile for \(id)")
            let audio = try RecordingAudio.load(RecordingPaths.directory.appendingPathComponent(file))
            let measurement = RecordingAnalyzer.analyze(id: id, profile: profile, audio: audio)
            results.append(measurement)
            print("measured \(id): \(measurement.kind) \(measurement.duration) s, gain \(measurement.gainDb) dB")
        }

        let out = ToolsPaths.outputDirectory(defaultName: "recording-analysis")
        try RecordingReportWriter.markdown(results).write(to: out.appendingPathComponent("report.md"), atomically: true, encoding: .utf8)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(results).write(to: out.appendingPathComponent("analysis.json"))
        try RecordingReportWriter.measuredSpecs(results, files: recordings).write(to: out.appendingPathComponent("recordings.measured.json"))
        print("report: \(out.path)/report.md")
        #expect(!results.isEmpty)
    }
}

enum RecordingReportWriter {
    private static func f(_ value: Double, _ digits: Int = 1) -> String { String(format: "%.\(digits)f", value) }

    private static func list(_ values: [Double], _ digits: Int = 1) -> String { values.map { f($0, digits) }.joined(separator: " ") }

    static func markdown(_ results: [RecordingMeasurement]) -> String {
        var text = "# Số đo bản thu\n\n"
        text += "RMS và đỉnh là dBFS, RMS tính trung bình công suất hai kênh. `gainDb` theo docs/10 §4 "
        text += "(texture và cycles: RMS −20 trên vùng dùng được sau 0,5 giây đầu; oneshot: đỉnh −6).\n\n"
        text += "| rec | kind | dài s | RMS thô | đỉnh thô | centroid Hz | trim | loại (s) | dùng được s | gainDb | RMS sau | LUFS sau | đỉnh sau | cuts | rootHz |\n"
        text += "|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|\n"
        for m in results {
            let trim = m.trim.map { "\(f($0[0], 2))–\(f($0[1], 2))" } ?? "—"
            let excluded = m.exclude.reduce(0) { $0 + ($1[1] - $1[0]) }
            let cuts = m.cuts.map { "\($0.count)" } ?? "—"
            let root = m.rootHz.map { f($0) } ?? "—"
            text += "| \(m.id) | \(m.kind) | \(f(m.duration)) | \(f(m.rawRmsDb)) | \(f(m.rawPeakDb)) | \(f(m.centroidHz, 0)) | \(trim) "
            text += "| \(m.exclude.count)× \(f(excluded)) | \(f(m.usableSeconds)) | \(f(m.gainDb)) | \(f(m.rmsAfterGainDb)) | \(f(m.lufsAfterGainDb)) | \(f(m.peakAfterGainDb)) | \(cuts) | \(root) |\n"
        }
        text += "\n## Chi tiết\n"
        for m in results {
            text += "\n### \(m.id) (\(m.kind))\n\n"
            text += "- Động: 1 s p10/p50/p90 = \(f(m.levelP10Db)) / \(f(m.levelP50Db)) / \(f(m.levelP90Db)) dB\n"
            text += "- 10 dải octave 31,5 Hz…16 kHz: \(list(m.octaveBandsDb))\n"
            text += "- Đầu file (6×0,5 s, so với trung vị): \(list(m.headDb)); cuối file: \(list(m.tailDb))\n"
            let label = m.kind == "oneshot" ? "RMS hoạt động (cổng)" : "RMS vùng dùng (sau 0,5 s)"
            text += "- \(label) \(f(m.usableRmsDb)) dBFS; K-weighted \(f(m.usableLufsDb)); đỉnh \(f(m.usablePeakDb)) dBFS\n"
            if !m.exclude.isEmpty { text += "- exclude: \(m.exclude.map { "[\(f($0[0], 2)), \(f($0[1], 2))]" }.joined(separator: " "))\n" }
            if let cuts = m.cuts, !m.cycleLengths.isEmpty {
                let sorted = m.cycleLengths.sorted()
                text += "- cuts (\(cuts.count)): \(list(cuts, 2))\n"
                text += "- độ dài chu kỳ: min \(f(sorted.first ?? 0)) · trung vị \(f(Stats.median(sorted))) · max \(f(sorted.last ?? 0)) s; \(list(m.cycleLengths))\n"
            } else if let cuts = m.cuts {
                text += "- cuts (\(cuts.count)): \(list(cuts, 2))\n"
                if let rate = m.dripsPerMinute { text += "- sự kiện phát hiện: \(f(rate)) mỗi phút\n" }
            }
            if !m.spectralPeaks.isEmpty { text += "- đỉnh phổ (Hz, dB): \(m.spectralPeaks.map { "\(f($0[0]))/\(f($0[1]))" }.joined(separator: " "))\n" }
            for note in m.notes { text += "- ⚠ \(note)\n" }
        }
        return text
    }

    /// The `recordings` object: file and kind from the existing manifest (kind overridden by the profile), numbers from the measurement.
    static func measuredSpecs(_ results: [RecordingMeasurement], files: [String: [String: Any]]) throws -> Data {
        var specs: [String: [String: Any]] = [:]
        for m in results {
            var spec: [String: Any] = ["file": files[m.id]?["file"] as? String ?? "\(m.id).mp3", "kind": m.kind, "gainDb": m.gainDb]
            if let trim = m.trim { spec["trim"] = trim }
            if let profile = RecordingProfiles.table[m.id] {
                if let segment = profile.segmentSeconds { spec["segmentSeconds"] = segment }
                if let fade = profile.crossfadeSeconds { spec["crossfadeSeconds"] = fade }
            }
            if let cuts = m.cuts { spec["cuts"] = cuts }
            if !m.exclude.isEmpty { spec["exclude"] = m.exclude }
            if let root = m.rootHz { spec["rootHz"] = root }
            specs[m.id] = spec
        }
        return try JSONSerialization.data(withJSONObject: specs, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }
}
