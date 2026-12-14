// Owner: noize-qa. Always-on sanity tests for the tool helpers (no env var needed).
import Foundation
import Testing
import NoizeCore
import NoizeDSP

@Suite struct ToolsSupportTests {
    @Test func testGainRoundsToHalfDbAndClamps() {
        #expect(Calibration.gainDb(targetDb: -20, loudnessDb: -23.3) == 3.5)
        #expect(Calibration.gainDb(targetDb: -20, loudnessDb: -17.1) == -3)
        #expect(Calibration.gainDb(targetDb: -20, loudnessDb: -60) == 12)
        #expect(Calibration.gainDb(targetDb: -20, loudnessDb: 10) == -12)
        #expect(Calibration.gainDb(targetDb: -26, loudnessDb: -26) == 0)
    }

    @Test func testUnmeasurableLoudnessGivesNoGain() {
        #expect(Calibration.gainDb(targetDb: -20, loudnessDb: -.infinity) == nil)
        #expect(Calibration.gainDb(targetDb: -20, loudnessDb: -71) == nil)
        #expect(Calibration.gainDb(targetDb: -20, loudnessDb: .nan) == nil)
    }

    @Test func testPeakLimitedGainKeepsPeakUnderCeiling() {
        // Peak 0.5 (−6 dBFS): ceiling 0.89 allows up to +5.0 dB (floor to 0.5 dB steps).
        #expect(Calibration.peakLimitedGainDb(peak: 0.5) == 5)
        #expect(Calibration.peakLimitedGainDb(peak: 0.89) == 0)
        // −1.012 dB floors to −1.5: −1 dB would leave 0.891, above the 0.89 ceiling.
        #expect(Calibration.peakLimitedGainDb(peak: 1.0) == -1.5)
        #expect(Calibration.peakLimitedGainDb(peak: 0) == nil)
    }

    @Test func testTargetIsMinus26OnlyForFrequencySounds() throws {
        let (catalog, _) = try CatalogLoader.loadBundled()
        for sound in catalog.sounds {
            let expected = sound.category == "frequency" ? -26.0 : -20.0
            #expect(Calibration.targetDb(for: sound) == expected, "\(sound.id)")
        }
    }

    @Test func testSparseSoundsAreTheSevenFromTheSpec() throws {
        let (catalog, _) = try CatalogLoader.loadBundled()
        let sparse = catalog.sounds.filter(Calibration.isSparse).map(\.id).sorted()
        #expect(sparse == ["after_rain", "cave_drips", "gong", "owl", "singing_bowl", "temple_bell", "thunder_distant"])
    }

    @Test func testPatcherChangesOnlyGainDb() throws {
        let original = try String(contentsOf: ToolsPaths.catalogURL, encoding: .utf8)
        let (catalog, _) = try CatalogLoader.loadBundled()
        var gains: [String: Double] = [:]
        for (i, sound) in catalog.sounds.enumerated() { gains[sound.id] = Double(i % 7) - 3.5 }
        let patched = CatalogPatcher.patch(original, gains: gains)
        let reloaded = try JSONDecoder().decode(Catalog.self, from: Data(patched.utf8))
        #expect(reloaded.sounds.count == catalog.sounds.count)
        for sound in reloaded.sounds { #expect(sound.gainDb == gains[sound.id], "\(sound.id)") }
        // Reverting every gain to the original must give back the original text byte for byte.
        let restored = CatalogPatcher.patch(patched, gains: Dictionary(uniqueKeysWithValues: catalog.sounds.map { ($0.id, $0.gainDb) }))
        #expect(restored == original)
    }

    @Test func testBundledCatalogRendersEverySoundToFiniteAudio() throws {
        let (catalog, _) = try CatalogLoader.loadBundled()
        for sound in catalog.sounds {
            let audio = try #require(Calibration.render(catalog: catalog, sound: sound, seconds: 0.25), "\(sound.id): no generator")
            #expect(audio.left.allSatisfy { $0.isFinite } && audio.right.allSatisfy { $0.isFinite }, "\(sound.id): NaN or Inf")
        }
    }

    @Test func testWavWriterHeaderIsStereo16BitPCM() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("noize-qa-wav-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("t.wav")
        try WavWriter.write(left: [0, 0.5, -0.5, 1], right: [0, -0.5, 0.5, -1], sampleRate: 48_000, to: url)
        let data = try Data(contentsOf: url)
        #expect(data.count == 44 + 4 * 4)
        #expect(String(decoding: data[0..<4], as: UTF8.self) == "RIFF")
        #expect(String(decoding: data[8..<12], as: UTF8.self) == "WAVE")
    }
}
