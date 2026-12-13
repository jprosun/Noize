import Foundation
import Testing
@testable import NoizeCore

@Suite struct FileStoreTests {
    @Test func testRootAndImportedDirectoriesAreCreated() throws {
        try withTempDirectory { dir in
            let root = dir.appendingPathComponent("Noize")
            let store = FileStore(rootDirectory: root)
            var isDir: ObjCBool = false
            #expect(FileManager.default.fileExists(atPath: store.rootDirectory.path, isDirectory: &isDir) && isDir.boolValue)
            #expect(FileManager.default.fileExists(atPath: store.importedDirectory.path, isDirectory: &isDir) && isDir.boolValue)
            #expect(store.importedDirectory.lastPathComponent == "Imported")
        }
    }

    @Test func testMissingFileReturnsNil() throws {
        try withTempDirectory { dir in
            let store = FileStore(rootDirectory: dir)
            for file in StoreFile.allCases {
                let loaded = try store.load(AppSettings.self, from: file)
                #expect(loaded == nil)
            }
        }
    }

    @Test func testSettingsRoundTrip() throws {
        try withTempDirectory { dir in
            let store = FileStore(rootDirectory: dir)
            var settings = AppSettings()
            settings.theme = .light
            settings.maxVolume = 0.6
            settings.purposes = [.sleep, .focus]
            settings.lastSleepMinutes = 45
            settings.lastPomodoro = PomodoroConfig()
            settings.dismissedHints = ["highVolume"]
            try store.save(settings, to: .settings)
            #expect(try store.load(AppSettings.self, from: .settings) == settings)
        }
    }

    @Test func testAC_F08_1_SavedMixSurvivesRestart() throws {
        try withTempDirectory { dir in
            let saved = SavedMix(name: "Đêm mưa", symbol: "cloud.rain", colorHex: "#60A5FA", mix: makeMix(), createdAt: Date(timeIntervalSince1970: 1_800_000_000), updatedAt: Date(timeIntervalSince1970: 1_800_000_000), sortIndex: 0)
            try FileStore(rootDirectory: dir).save([saved], to: .savedMixes)
            // "Đóng hẳn app rồi mở lại": một FileStore mới trên cùng thư mục.
            let loaded = try #require(try FileStore(rootDirectory: dir).load([SavedMix].self, from: .savedMixes))
            #expect(loaded.count == 1)
            #expect(loaded[0].mix.layers.count == 3)
            #expect(loaded[0].mix.layers.map(\.volume) == saved.mix.layers.map(\.volume))
            #expect(loaded[0].mix.eq == saved.mix.eq)
            #expect(loaded[0] == saved)
        }
    }

    @Test func testAC_F08_3_LastMixRoundTrip() throws {
        try withTempDirectory { dir in
            var mix = makeMix()
            mix.sourceID = "scene:sleep_deep"
            mix.isEdited = true
            try FileStore(rootDirectory: dir).save(mix, to: .lastMix)
            #expect(try FileStore(rootDirectory: dir).load(MixState.self, from: .lastMix) == mix)
        }
    }

    @Test func testAC_DATA_1_LatestValueWinsAfterOverwrite() throws {
        try withTempDirectory { dir in
            let store = FileStore(rootDirectory: dir)
            var mix = makeMix()
            try store.save(mix, to: .lastMix)
            mix.layers[0].volume = 0.9
            try store.save(mix, to: .lastMix)
            let loaded = try #require(try FileStore(rootDirectory: dir).load(MixState.self, from: .lastMix))
            #expect(loaded.layers[0].volume == 0.9)
        }
    }

    @Test func testImportedSoundsAndDatesUseISO8601Utc() throws {
        try withTempDirectory { dir in
            let store = FileStore(rootDirectory: dir)
            let sound = ImportedSound(name: "mưa rừng", fileName: "\(UUID().uuidString).m4a", durationSeconds: 240,
                                      addedAt: Date(timeIntervalSince1970: 1_800_000_000))
            try store.save([sound], to: .importedSounds)
            let text = try String(contentsOf: dir.appendingPathComponent("imported-sounds.json"), encoding: .utf8)
            #expect(text.contains("\"schemaVersion\" : 1"))
            #expect(text.contains("\"addedAt\" : \"2027-01-15T08:00:00Z\""))
            #expect(try store.load([ImportedSound].self, from: .importedSounds) == [sound])
        }
    }

    @Test func testAC_DATA_2_GarbageFileIsRenamedBrokenAndThrowsCorrupted() throws {
        try withTempDirectory { dir in
            let store = FileStore(rootDirectory: dir)
            let url = dir.appendingPathComponent("saved-mixes.json")
            try Data("{{ không phải json".utf8).write(to: url)
            #expect {
                try store.load([SavedMix].self, from: .savedMixes)
            } throws: { error in
                if case StoreError.corrupted(.savedMixes) = error { return true }
                return false
            }
            #expect(!FileManager.default.fileExists(atPath: url.path))
            #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("saved-mixes.json.broken").path))
            // Lần đọc sau: file chưa có -> nil, không phải lỗi.
            #expect(try store.load([SavedMix].self, from: .savedMixes) == nil)
        }
    }

    @Test func testBrokenCopyIsOverwrittenByNewerBrokenFile() throws {
        try withTempDirectory { dir in
            let store = FileStore(rootDirectory: dir)
            let url = dir.appendingPathComponent("last-mix.json")
            let broken = dir.appendingPathComponent("last-mix.json.broken")
            try Data("cũ".utf8).write(to: broken)
            try Data("mới".utf8).write(to: url)
            _ = try? store.load(MixState.self, from: .lastMix)
            #expect(try String(contentsOf: broken, encoding: .utf8) == "mới")
        }
    }

    @Test func testWrongStructureIsCorrupted() throws {
        try withTempDirectory { dir in
            let store = FileStore(rootDirectory: dir)
            try Data(#"{"schemaVersion":1,"savedAt":"2026-12-14T00:00:00Z","data":"oops"}"#.utf8)
                .write(to: dir.appendingPathComponent("last-mix.json"))
            #expect(throws: StoreError.self) { try store.load(MixState.self, from: .lastMix) }
        }
    }

    @Test func testNewerSchemaVersionIsTreatedAsCorrupted() throws {
        try withTempDirectory { dir in
            let store = FileStore(rootDirectory: dir)
            let valid = try JSONEncoder().encode(AppSettings())
            let json = #"{"schemaVersion":99,"savedAt":"2026-12-14T00:00:00Z","data":"# + String(decoding: valid, as: UTF8.self) + "}"
            try Data(json.utf8).write(to: dir.appendingPathComponent("settings.json"))
            #expect {
                try store.load(AppSettings.self, from: .settings)
            } throws: { error in
                if case StoreError.corrupted(.settings) = error { return true }
                return false
            }
        }
    }

    @Test func testDiskReadErrorIsUnreadableAndFileIsNotRenamed() throws {
        try withTempDirectory { dir in
            let store = FileStore(rootDirectory: dir)
            // Một thư mục nằm đúng chỗ file: tồn tại nhưng không đọc được như file.
            let url = dir.appendingPathComponent("settings.json")
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            #expect {
                try store.load(AppSettings.self, from: .settings)
            } throws: { error in
                if case StoreError.unreadable(.settings, _) = error { return true }
                return false
            }
            #expect(FileManager.default.fileExists(atPath: url.path))
            #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("settings.json.broken").path))
        }
    }

    @Test func testSaveFailureIsUnreadableAndKeepsOldData() throws {
        try withTempDirectory { dir in
            let store = FileStore(rootDirectory: dir)
            try store.save(makeMix(), to: .lastMix)
            let before = try Data(contentsOf: dir.appendingPathComponent("last-mix.json"))
            // Ghi đè vào chỗ là thư mục -> lỗi; dữ liệu của file khác không bị ảnh hưởng.
            try FileManager.default.createDirectory(at: dir.appendingPathComponent("settings.json"), withIntermediateDirectories: true)
            #expect {
                try store.save(AppSettings(), to: .settings)
            } throws: { error in
                if case StoreError.unreadable(.settings, _) = error { return true }
                return false
            }
            #expect(try Data(contentsOf: dir.appendingPathComponent("last-mix.json")) == before)
        }
    }

    @Test func testAtomicWriteLeavesNoTemporaryFiles() throws {
        try withTempDirectory { dir in
            let store = FileStore(rootDirectory: dir)
            for i in 0..<5 { try store.save([makeSaved(i)], to: .savedMixes) }
            let names = try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted()
            #expect(names == ["Imported", "saved-mixes.json"])
        }
    }

    @Test func testSettingsMissingKeysFallBackToDefaults() throws {
        try withTempDirectory { dir in
            let store = FileStore(rootDirectory: dir)
            try Data(#"{"schemaVersion":1,"savedAt":"2026-12-14T00:00:00Z","data":{"theme":"light","maxVolume":0.5}}"#.utf8)
                .write(to: dir.appendingPathComponent("settings.json"))
            let loaded = try #require(try store.load(AppSettings.self, from: .settings))
            #expect(loaded.theme == .light)
            #expect(loaded.maxVolume == 0.5)
            #expect(loaded.fadeInSeconds == AppSettings().fadeInSeconds)
            #expect(loaded.haptics == true)
        }
    }

    @Test func testR_D_4_UnknownPurposeIsDroppedNotFatal() throws {
        try withTempDirectory { dir in
            let store = FileStore(rootDirectory: dir)
            try Data(#"{"schemaVersion":1,"savedAt":"2026-12-14T00:00:00Z","data":{"theme":"hologram","purposes":["sleep","teleport","focus","sleep"],"maxVolume":0.7}}"#.utf8)
                .write(to: dir.appendingPathComponent("settings.json"))
            let loaded = try #require(try store.load(AppSettings.self, from: .settings))
            #expect(loaded.purposes == [.sleep, .focus])
            #expect(loaded.theme == .dark, "enum đơn lạ thì dùng mặc định")
            #expect(loaded.maxVolume == 0.7)
            #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("settings.json.broken").path))
        }
    }

    @Test func testOptionalFieldsAddedLaterAreAbsentInOldFiles() throws {
        try withTempDirectory { dir in
            let store = FileStore(rootDirectory: dir)
            try store.save(AppSettings(), to: .settings)
            let url = dir.appendingPathComponent("settings.json")
            let text = try String(contentsOf: url, encoding: .utf8)
            #expect(!text.contains("lastPomodoro"), "Optional nil thì bỏ khóa")
            #expect(try store.load(AppSettings.self, from: .settings)?.lastPomodoro == nil)
        }
    }

    @Test func testConcurrentSavesDoNotCorruptFile() throws {
        try withTempDirectory { dir in
            let store = FileStore(rootDirectory: dir)
            DispatchQueue.concurrentPerform(iterations: 40) { i in
                var mix = makeMix()
                mix.masterVolume = Double(i) / 100
                try? store.save(mix, to: .lastMix)
            }
            let loaded = try store.load(MixState.self, from: .lastMix)
            #expect(loaded != nil)
        }
    }
}
