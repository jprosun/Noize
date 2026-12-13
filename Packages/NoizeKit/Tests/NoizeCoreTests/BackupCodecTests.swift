import Foundation
import Testing
@testable import NoizeCore

@Suite struct BackupCodecTests {
    private func makeBackup(mixes: Int = 5) -> BackupFile {
        var settings = AppSettings()
        settings.theme = .light
        settings.maxVolume = 0.6
        settings.purposes = [.sleep, .baby]
        settings.onboardingDone = false
        return BackupFile(exportedAt: Date(timeIntervalSince1970: 1_800_000_000), settings: settings,
                          savedMixes: (0..<mixes).map(makeSaved), lastMix: makeMix())
    }

    @Test func testAC_F18_1_FiveMixesAndSettingsRoundTrip() throws {
        let backup = makeBackup()
        let data = try BackupCodec.encode(backup)
        let restored = try BackupCodec.decode(data)
        #expect(restored.savedMixes.count == 5)
        #expect(restored.savedMixes.map(\.name) == backup.savedMixes.map(\.name))
        #expect(restored.savedMixes == backup.savedMixes)
        #expect(restored.settings == backup.settings)
        #expect(restored.lastMix == backup.lastMix)
        #expect(restored.exportedAt == backup.exportedAt)
    }

    @Test func testAC_F18_1_FullFlowThroughStoreAfterWipe() throws {
        try withTempDirectory { dir in
            let store = FileStore(rootDirectory: dir.appendingPathComponent("a"))
            let backup = makeBackup()
            try store.save(backup.savedMixes, to: .savedMixes)
            let data = try BackupCodec.encode(BackupFile(settings: backup.settings, savedMixes: try #require(try store.load([SavedMix].self, from: .savedMixes)), lastMix: nil))
            try FileManager.default.removeItem(at: store.rootDirectory)   // xóa toàn bộ dữ liệu
            let fresh = FileStore(rootDirectory: dir.appendingPathComponent("a"))
            let restored = try BackupCodec.decode(data)
            try fresh.save(restored.savedMixes, to: .savedMixes)
            try fresh.save(BackupCodec.restoredSettings(from: restored), to: .settings)
            #expect(try fresh.load([SavedMix].self, from: .savedMixes)?.count == 5)
            #expect(try fresh.load(AppSettings.self, from: .settings)?.theme == .light)
        }
    }

    @Test func testAC_F18_2_GarbageIsInvalid() {
        #expect(throws: BackupError.invalid) { try BackupCodec.decode(Data("không phải json".utf8)) }
        #expect(throws: BackupError.invalid) { try BackupCodec.decode(Data("[1,2,3]".utf8)) }
        #expect(throws: BackupError.invalid) { try BackupCodec.decode(Data(#"{"schemaVersion":1,"foo":"bar"}"#.utf8)) }
        #expect(throws: BackupError.invalid) { try BackupCodec.decode(Data()) }
    }

    @Test func testR_F18_5_NewerSchemaIsRejectedAsTooNew() throws {
        let data = try BackupCodec.encode(BackupFile(schemaVersion: 2, settings: AppSettings(), savedMixes: [], lastMix: nil))
        #expect(throws: BackupError.tooNew) { try BackupCodec.decode(data) }
    }

    @Test func testFileOverFiveMegabytesIsRejected() {
        let big = Data(repeating: 0x20, count: BackupCodec.maxBytes + 1)
        #expect(throws: BackupError.invalid) { try BackupCodec.decode(big) }
    }

    @Test func testR_F18_6_RestoreKeepsOnboardingDone() throws {
        let backup = makeBackup()
        #expect(backup.settings.onboardingDone == false)
        #expect(BackupCodec.restoredSettings(from: backup).onboardingDone == true)
    }

    @Test func testR_F18_3_LayerOfMissingImportedSoundIsKept() throws {
        var mix = makeMix(layers: 1)
        let ghost = UUID()
        mix.layers.append(LayerState(soundID: LayerState.importedSoundID(ghost), volume: 0.5))
        let backup = BackupFile(settings: AppSettings(), savedMixes: [SavedMix(name: "A", symbol: "bell", colorHex: "#8C9BFF", mix: mix, sortIndex: 0)], lastMix: mix)
        let restored = try BackupCodec.decode(BackupCodec.encode(backup))
        #expect(restored.savedMixes[0].mix.layers[1].importedID == ghost)
        #expect(SavedMixRules.missingImportedCount(in: restored.savedMixes[0].mix, availableImportedIDs: []) == 1)
    }

    @Test func testBackupWithUnknownPurposeStillRestores() throws {
        let data = try BackupCodec.encode(makeBackup(mixes: 1))
        var object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        var settings = try #require(object["settings"] as? [String: Any])
        settings["purposes"] = ["sleep", "teleport"]
        object["settings"] = settings
        let patched = try JSONSerialization.data(withJSONObject: object)
        let restored = try BackupCodec.decode(patched)
        #expect(restored.settings.purposes == [.sleep])
        #expect(restored.savedMixes.count == 1)
    }

    @Test func testOutputUsesSortedPrettyJsonWithIsoDates() throws {
        let text = String(decoding: try BackupCodec.encode(makeBackup(mixes: 0)), as: UTF8.self)
        #expect(text.contains("\"exportedAt\" : \"2027-01-15T08:00:00Z\""))
        #expect(text.contains("\n"))
    }

    @Test func testFileNameUsesLocalDate() {
        let date = Date(timeIntervalSince1970: 1_800_000_000)   // 2027-01-15T08:00:00Z
        #expect(BackupCodec.fileName(for: date, timeZone: TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current) == "Noize-sao-luu-20270115.json")
        #expect(BackupCodec.fileName(for: date, timeZone: TimeZone(identifier: "Pacific/Pago_Pago") ?? .current) == "Noize-sao-luu-20270114.json")
    }
}
