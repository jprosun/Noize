// Owner: noize-qa. Loudness calibration (docs/04-DSP-NEN-TANG.md, "scripts/calibrate-loudness.sh").
// Runs only with NOIZE_CALIBRATE=1; the plain `swift test` skips it. Use scripts/calibrate-loudness.sh.
import Foundation
import Testing
import NoizeCore
import NoizeDSP

/// One measured sound.
struct SoundLoudness {
    let id: String
    let name: String
    let engine: String
    let seconds: Double
    let targetDb: Double
    let loudnessDb: Float        // K-weighted, gated (BS.1770-4)
    let rmsDb: Float             // plain RMS of both channels, dBFS
    let gatedRmsDb: Float        // SignalStats.gatedRmsDb
    let peakDb: Float            // dBFS before gain
    let currentGainDb: Double
    let proposedGainDb: Double   // formula result (before the peak cap)
    let cappedGainDb: Double     // proposedGainDb limited so that the peak stays at or below 0.89 (what goes into catalog.calibrated.json)
    let altTonalGainDb: Double?  // for isTonal sounds not in category frequency: gain if the −26 target were used
    let peakAfterGain: Float     // linear, with cappedGainDb
    let flags: [String]

    var deviationDb: Double { cappedGainDb - currentGainDb }
}

enum CalibrationRunner {
    static func measure(catalog: Catalog, sound: SoundDefinition) -> SoundLoudness? {
        let seconds = Calibration.renderSeconds(for: sound)
        guard let audio = Calibration.render(catalog: catalog, sound: sound, seconds: seconds) else { return nil }
        let loudness = Loudness.kWeightedDb(left: audio.left, right: audio.right, sampleRate: Calibration.sampleRate)
        let target = Calibration.targetDb(for: sound)
        let gain = Calibration.gainDb(targetDb: target, loudnessDb: loudness)
        let peak = Metrics.peakLinear(audio.left, audio.right)
        var flags: [String] = []
        var proposed = 0.0
        if let gain {
            proposed = gain
            if abs(gain) > Calibration.flagGainDb { flags.append("|gain|>9") }
        } else {
            flags.append("không đo được")
        }
        var capped = proposed
        if let limit = Calibration.peakLimitedGainDb(peak: peak), limit < proposed {
            capped = max(limit, -Calibration.maxGainDb)
            flags.append("đỉnh: kẹp \(CatalogPatcher.number(proposed))→\(CatalogPatcher.number(capped))")
        }
        let peakAfter = peak * Float(pow(10, capped / 20))
        var alt: Double?
        if sound.isTonal, sound.category != "frequency" {
            alt = Calibration.gainDb(targetDb: Calibration.tonalTargetDb, loudnessDb: loudness)
        }
        if Calibration.isSparse(sound) { flags.append("thưa(\(Int(seconds))s)") }
        return SoundLoudness(
            id: sound.id, name: sound.name, engine: sound.engine, seconds: seconds, targetDb: target,
            loudnessDb: loudness,
            rmsDb: Metrics.rmsDb(audio.left, audio.right),
            gatedRmsDb: SignalStats.gatedRmsDb(left: audio.left, right: audio.right, sampleRate: Calibration.sampleRate),
            peakDb: Metrics.db(peak), currentGainDb: sound.gainDb, proposedGainDb: proposed,
            cappedGainDb: capped, altTonalGainDb: alt, peakAfterGain: peakAfter, flags: flags)
    }

    static func markdown(_ rows: [SoundLoudness], catalogSounds: Int) -> String {
        var out = "# Báo cáo hiệu chỉnh độ to\n\n"
        out += "Tạo bởi `scripts/calibrate-loudness.sh` (test `NoizeToolsTests.CalibrationReport`). \(rows.count)/\(catalogSounds) âm, 48 kHz, tham số mặc định, seed `fnv1a64(id)`.\n"
        out += "L = độ to K-weighted có cổng (BS.1770-4). `gainDb = clamp(round((mục tiêu − L)·2)/2, −12, +12)`; mục tiêu −20 (âm thường), −26 (âm tần số: nhóm `frequency`, engine `tone`).\n"
        out += "Cột `gainDb` là kết quả công thức; cột `gainDb kẹp đỉnh` là giá trị đưa vào `catalog.calibrated.json` (giảm gain nếu đỉnh sau gain vượt 0,89). Cột `nếu −26` chỉ cho âm `isTonal` ngoài nhóm tần số (chuông, chime, drone, pluck): gain nếu cũng lấy mục tiêu −26.\n\n"
        let off = rows.filter { abs($0.deviationDb) > 1 }
        let flagged = rows.filter { !$0.flags.filter { !$0.hasPrefix("thưa") }.isEmpty }
        out += "- Lệch quá ±1 dB so với `gainDb` hiện có: **\(off.count)** âm.\n"
        out += "- Có cờ (|gain|>9, đỉnh>0,89 hoặc không đo được): **\(flagged.count)** âm.\n\n"
        out += "| id | engine | s | mục tiêu | L (dB) | RMS dBFS | RMS có cổng | đỉnh dBFS | gainDb | gainDb kẹp đỉnh | nếu −26 | đỉnh sau gain | cờ |\n"
        out += "|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|\n"
        for row in rows {
            out += "| \(row.id) | \(row.engine) | \(Int(row.seconds)) | \(Int(row.targetDb)) | \(Metrics.format(row.loudnessDb)) | \(Metrics.format(row.rmsDb)) | \(Metrics.format(row.gatedRmsDb)) | \(Metrics.format(row.peakDb)) | \(CatalogPatcher.number(row.proposedGainDb)) | \(CatalogPatcher.number(row.cappedGainDb)) | \(row.altTonalGainDb.map { CatalogPatcher.number($0) } ?? "") | \(Metrics.format(row.peakAfterGain, digits: 2)) | \(row.flags.joined(separator: ", ")) |\n"
        }
        return out
    }

    static func csv(_ rows: [SoundLoudness]) -> String {
        var out = "id,engine,seconds,target_db,loudness_db,rms_db,gated_rms_db,peak_db,current_gain_db,proposed_gain_db,capped_gain_db,alt_minus26_gain_db,peak_after_gain,flags\n"
        for row in rows {
            let fields: [String] = [
                row.id, row.engine, String(Int(row.seconds)), String(Int(row.targetDb)),
                Metrics.format(row.loudnessDb, digits: 2), Metrics.format(row.rmsDb, digits: 2),
                Metrics.format(row.gatedRmsDb, digits: 2), Metrics.format(row.peakDb, digits: 2),
                CatalogPatcher.number(row.currentGainDb), CatalogPatcher.number(row.proposedGainDb),
                CatalogPatcher.number(row.cappedGainDb), row.altTonalGainDb.map { CatalogPatcher.number($0) } ?? "",
                Metrics.format(row.peakAfterGain, digits: 3), row.flags.joined(separator: ";"),
            ]
            out += fields.joined(separator: ",") + "\n"
        }
        return out
    }
}

@Suite struct CalibrationReport {
    @Test(.enabled(if: ToolsGate.isOn("NOIZE_CALIBRATE")))
    func testCalibrateAll() throws {
        let (catalog, _) = try CatalogLoader.loadBundled()
        let outputDir = ToolsPaths.outputDirectory(defaultName: "calibration")
        var rows: [SoundLoudness] = []
        for sound in catalog.sounds {
            let row = try #require(CalibrationRunner.measure(catalog: catalog, sound: sound), "cannot render \(sound.id) (engine \(sound.engine))")
            rows.append(row)
        }
        #expect(rows.count == catalog.sounds.count)

        try CalibrationRunner.markdown(rows, catalogSounds: catalog.sounds.count)
            .write(to: outputDir.appendingPathComponent("report.md"), atomically: true, encoding: .utf8)
        try CalibrationRunner.csv(rows)
            .write(to: outputDir.appendingPathComponent("report.csv"), atomically: true, encoding: .utf8)

        let original = try String(contentsOf: ToolsPaths.catalogURL, encoding: .utf8)
        let gains = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0.cappedGainDb) })
        let patched = CatalogPatcher.patch(original, gains: gains)
        try patched.write(to: outputDir.appendingPathComponent("catalog.calibrated.json"), atomically: true, encoding: .utf8)

        // The calibrated file must still be a valid catalog that differs from the original only in gainDb.
        let reloaded = try JSONDecoder().decode(Catalog.self, from: Data(patched.utf8))
        #expect(reloaded.sounds.count == catalog.sounds.count)
        for sound in reloaded.sounds {
            #expect(sound.gainDb == gains[sound.id], "\(sound.id): gainDb not applied")
        }
        print("CALIBRATION: \(rows.count) sounds → \(outputDir.path)")
    }
}
