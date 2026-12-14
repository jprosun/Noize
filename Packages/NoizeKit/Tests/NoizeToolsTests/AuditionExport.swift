// Owner: noize-qa. Audition export (docs/04-DSP-NEN-TANG.md, "scripts/export-auditions.sh").
// Runs only with NOIZE_AUDITION=1; the plain `swift test` skips it. Use scripts/export-auditions.sh.
// Optional NOIZE_CATALOG_PATH=<catalog.json> takes the gainDb values from that catalog (e.g. build/calibration/catalog.calibrated.json).
import Foundation
import Testing
import NoizeCore
import NoizeDSP

@Suite struct AuditionExport {
    static let seconds = 30.0

    /// Longest stretch (seconds) where both channels stay below −100 dBFS.
    static func longestSilenceSeconds(_ left: [Float], _ right: [Float], sampleRate: Double) -> Double {
        var longest = 0, run = 0
        for i in 0..<min(left.count, right.count) {
            if abs(left[i]) < 1e-5 && abs(right[i]) < 1e-5 {
                run += 1
                longest = max(longest, run)
            } else {
                run = 0
            }
        }
        return Double(longest) / sampleRate
    }

    @Test(.enabled(if: ToolsGate.isOn("NOIZE_AUDITION")))
    func testExportAuditions() throws {
        let (catalog, _) = try CatalogLoader.loadBundled()
        var gainCatalog = catalog
        var gainSource = "catalog.json đóng gói"
        if let path = ProcessInfo.processInfo.environment["NOIZE_CATALOG_PATH"], !path.isEmpty {
            gainCatalog = try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
            gainSource = path
        }
        let outputDir = ToolsPaths.outputDirectory(defaultName: "auditions")

        var index = "# File nghe thử\n\n"
        index += "Mỗi âm render \(Int(Self.seconds)) giây, 48 kHz, tham số mặc định, seed `fnv1a64(id)`, nhân `gainDb` lấy từ: \(gainSource).\n"
        index += "Nghe bằng tai nghe tốt ở âm lượng vừa; tiêu chí ở `docs/08-KIEM-THU.md` mục 4.\n\n"
        index += "| file | tên | nhóm | mô tả | gainDb | L (dB) | đỉnh dBFS | bước nhảy | DC | lặp r | im lặng dài nhất (s) | ghi chú |\n|---|---|---|---|---:|---:|---:|---:|---:|---:|---:|---|\n"
        var csv = "id,gain_db,loudness_db,peak_db,max_jump,dc,repeat_r,longest_silence_s,flags\n"

        var written = 0
        for sound in catalog.sounds {
            let gain = gainCatalog.sound(sound.id)?.gainDb ?? sound.gainDb
            let audio = try #require(Calibration.render(catalog: catalog, sound: sound, seconds: Self.seconds), "cannot render \(sound.id)")
            let factor = Float(pow(10, gain / 20))
            let left = audio.left.map { $0 * factor }
            let right = audio.right.map { $0 * factor }
            let file = "\(sound.id).wav"
            try WavWriter.write(left: left, right: right, sampleRate: Calibration.sampleRate, to: outputDir.appendingPathComponent(file))
            written += 1

            let level = Loudness.kWeightedDb(left: left, right: right, sampleRate: Calibration.sampleRate)
            let peak = Metrics.peakLinear(left, right)
            let jump = max(SignalStats.maxSampleJump(left), SignalStats.maxSampleJump(right))
            let dc = max(abs(SignalStats.dcOffset(left)), abs(SignalStats.dcOffset(right)))
            let repeatR = SignalStats.literalRepeatMax(left, sampleRate: Calibration.sampleRate)
            let silence = Self.longestSilenceSeconds(left, right, sampleRate: Calibration.sampleRate)
            var notes: [String] = []
            // Objective stand-ins for "nghe thử" (docs/08 mục 4): no clicks, no loops, no DC, no long digital silence.
            if jump > 0.5 { notes.append("nhảy mẫu lớn (có thể lách cách)") }
            if dc > 0.01 { notes.append("DC cao") }
            if repeatR > 0.9 { notes.append("nghi lặp y hệt") }
            if silence > 5 { notes.append("im lặng số > 5 s") }
            if !(left.allSatisfy { $0.isFinite } && right.allSatisfy { $0.isFinite }) { notes.append("NaN/Inf") }
            if peak > 1 { notes.append("đỉnh vượt 0 dBFS, bị cắt") }
            else if Double(peak) > Calibration.peakCeiling { notes.append("đỉnh > −1 dBFS") }
            if sound.needsHeadphones { notes.append("cần tai nghe") }
            if Calibration.isSparse(sound) { notes.append("âm thưa: 30 s có thể chưa đủ sự kiện") }
            let category = catalog.category(sound.category)?.name ?? sound.category
            let description = sound.description.replacingOccurrences(of: "|", with: "/")
            index += "| \(file) | \(sound.name) | \(category) | \(description) | \(CatalogPatcher.number(gain)) | \(Metrics.format(level)) | \(Metrics.format(Metrics.db(peak))) | \(Metrics.format(jump, digits: 3)) | \(Metrics.format(dc, digits: 4)) | \(Metrics.format(repeatR, digits: 2)) | \(Metrics.format(silence)) | \(notes.joined(separator: "; ")) |\n"
            csv += "\(sound.id),\(CatalogPatcher.number(gain)),\(Metrics.format(level, digits: 2)),\(Metrics.format(Metrics.db(peak), digits: 2)),\(Metrics.format(jump, digits: 4)),\(Metrics.format(dc, digits: 5)),\(Metrics.format(repeatR, digits: 3)),\(Metrics.format(silence, digits: 2)),\(notes.joined(separator: ";"))\n"
        }
        try csv.write(to: outputDir.appendingPathComponent("analysis.csv"), atomically: true, encoding: .utf8)
        try index.write(to: outputDir.appendingPathComponent("index.md"), atomically: true, encoding: .utf8)
        #expect(written == catalog.sounds.count)
        print("AUDITIONS: \(written) files → \(outputDir.path)")
    }
}
