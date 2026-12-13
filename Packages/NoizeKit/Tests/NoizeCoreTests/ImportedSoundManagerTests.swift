import Foundation
import Testing
@testable import NoizeCore

@Suite struct ImportedSoundManagerTests {
    private func makeSource(_ dir: URL, _ name: String, bytes: Int = 64) throws -> URL {
        let url = dir.appendingPathComponent(name)
        try Data(repeating: 1, count: bytes).write(to: url)
        return url
    }

    private func files(in dir: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).sorted()
    }

    @Test func testAC_F15_1_ImportCopiesIntoImportedWithUuidName() throws {
        try withTempDirectory { dir in
            let store = FileStore(rootDirectory: dir.appendingPathComponent("Noize"))
            let manager = ImportedSoundManager(store: store)
            let source = try makeSource(dir, "mưa rừng.M4A")
            let id = UUID()
            let sound = try manager.importFile(from: source, existing: [], id: id) { _ in 240 }
            #expect(sound.id == id)
            #expect(sound.name == "mưa rừng")
            #expect(sound.fileName == "\(id.uuidString).m4a")
            #expect(sound.durationSeconds == 240)
            #expect(FileManager.default.fileExists(atPath: manager.fileURL(for: sound).path))
            #expect(FileManager.default.fileExists(atPath: source.path), "file gốc không bị đụng")
        }
    }

    @Test func testAC_F15_3_UnopenableFileLeavesNoStrayCopy() throws {
        try withTempDirectory { dir in
            let store = FileStore(rootDirectory: dir.appendingPathComponent("Noize"))
            let manager = ImportedSoundManager(store: store)
            let fake = try makeSource(dir, "ghi chú.mp3")
            #expect(throws: ImportError.unsupported) { try manager.importFile(from: fake, existing: []) { _ in nil } }
            #expect(files(in: store.importedDirectory).isEmpty)
        }
    }

    @Test func testUnsupportedExtensionIsRejectedBeforeCopy() throws {
        try withTempDirectory { dir in
            let manager = ImportedSoundManager(directory: dir.appendingPathComponent("Imported"))
            let source = try makeSource(dir, "tai-lieu.txt")
            #expect(throws: ImportError.unsupported) { try manager.importFile(from: source, existing: []) { _ in 100 } }
        }
    }

    @Test func testMissingSourceIsUnsupported() throws {
        try withTempDirectory { dir in
            let manager = ImportedSoundManager(directory: dir.appendingPathComponent("Imported"))
            #expect(throws: ImportError.unsupported) {
                try manager.importFile(from: dir.appendingPathComponent("khong-co.wav"), existing: []) { _ in 100 }
            }
        }
    }

    @Test func testDurationLimits() throws {
        try withTempDirectory { dir in
            let store = FileStore(rootDirectory: dir.appendingPathComponent("Noize"))
            let manager = ImportedSoundManager(store: store)
            let source = try makeSource(dir, "a.wav")
            #expect(throws: ImportError.tooShort) { try manager.importFile(from: source, existing: []) { _ in 3.9 } }
            #expect(throws: ImportError.tooLong) { try manager.importFile(from: source, existing: []) { _ in 3600.5 } }
            #expect(files(in: store.importedDirectory).isEmpty)
            #expect((try manager.importFile(from: source, existing: []) { _ in 4 }).durationSeconds == 4)
            #expect((try manager.importFile(from: source, existing: []) { _ in 3600 }).durationSeconds == 3600)
        }
    }

    @Test func testAC_F15_2_FortyFiveMinuteFileIsAccepted() throws {
        try withTempDirectory { dir in
            let manager = ImportedSoundManager(directory: dir.appendingPathComponent("Imported"))
            let source = try makeSource(dir, "dai.mp3")
            #expect((try manager.importFile(from: source, existing: []) { _ in 45 * 60 }).durationSeconds == 2700)
        }
    }

    @Test func testFileOver200MBIsTooLargeAndNotCopied() throws {
        try withTempDirectory { dir in
            let store = FileStore(rootDirectory: dir.appendingPathComponent("Noize"))
            let manager = ImportedSoundManager(store: store)
            let url = dir.appendingPathComponent("khong-lo.wav")
            FileManager.default.createFile(atPath: url.path, contents: nil)
            let handle = try FileHandle(forWritingTo: url)
            try handle.truncate(atOffset: UInt64(ImportedSoundManager.maxFileBytes) + 1)   // file thưa, không tốn đĩa
            try handle.close()
            #expect(throws: ImportError.tooLarge) { try manager.importFile(from: url, existing: []) { _ in 100 } }
            #expect(files(in: store.importedDirectory).isEmpty)
        }
    }

    @Test func testFiftySoundLimit() throws {
        try withTempDirectory { dir in
            let manager = ImportedSoundManager(directory: dir.appendingPathComponent("Imported"))
            let source = try makeSource(dir, "a.wav")
            let existing = (0..<50).map { ImportedSound(name: "Âm \($0)", fileName: "\(UUID().uuidString).wav", durationSeconds: 10) }
            #expect(throws: ImportError.limitReached) { try manager.importFile(from: source, existing: existing) { _ in 10 } }
        }
    }

    @Test func testR_F15_5_DuplicateNamesGetNumberSuffix() {
        #expect(ImportedSoundManager.uniqueName(base: "mưa", existingNames: []) == "mưa")
        #expect(ImportedSoundManager.uniqueName(base: "mưa", existingNames: ["mưa"]) == "mưa (2)")
        #expect(ImportedSoundManager.uniqueName(base: "mưa", existingNames: ["mưa", "mưa (2)"]) == "mưa (3)")
    }

    @Test func testR_F15_5_LongNamesAreTruncatedTo40IncludingSuffix() {
        let long = String(repeating: "a", count: 60)
        let first = ImportedSoundManager.uniqueName(base: long, existingNames: [])
        #expect(first.count == 40)
        let second = ImportedSoundManager.uniqueName(base: long, existingNames: [first])
        #expect(second.count == 40)
        #expect(second.hasSuffix(" (2)"))
    }

    @Test func testEmptyBaseNameGetsPlaceholder() {
        #expect(ImportedSoundManager.uniqueName(base: "   ", existingNames: []) == "Âm của bạn")
    }

    @Test func testRenameValidation() {
        #expect(ImportedSoundManager.normalizedName("  mưa  ") == "mưa")
        #expect(ImportedSoundManager.normalizedName("   ") == nil)
        #expect(ImportedSoundManager.normalizedName(String(repeating: "x", count: 41)) == nil)
        #expect(ImportedSoundManager.normalizedName(String(repeating: "x", count: 40)) != nil)
    }

    @Test func testBatchOfTwelveOnlyProcessesTenAndReportsFailures() throws {
        try withTempDirectory { dir in
            let manager = ImportedSoundManager(directory: dir.appendingPathComponent("Imported"))
            var sources = (0..<11).map { try? makeSource(dir, "ok\($0).wav") }.compactMap { $0 }
            sources.insert(try makeSource(dir, "bad.mp3", bytes: 7), at: 3)
            let result = manager.importFiles(sources, existing: []) { url in ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.intValue == 7 ? nil : 30 }
            #expect(result.imported.count == 9)
            #expect(result.failures.count == 1)
            #expect(result.failures.first?.error == .unsupported)
            #expect(Set(result.imported.map(\.name)).count == 9)
            #expect(files(in: manager.directory).count == 9)
        }
    }

    @Test func testBatchDuplicateStemsGetDistinctNames() throws {
        try withTempDirectory { dir in
            let manager = ImportedSoundManager(directory: dir.appendingPathComponent("Imported"))
            let a = try makeSource(dir, "gio.wav")
            let sub = dir.appendingPathComponent("sub")
            try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
            let b = try makeSource(sub, "gio.mp3")
            let result = manager.importFiles([a, b], existing: []) { _ in 20 }
            #expect(result.imported.map(\.name) == ["gio", "gio (2)"])
        }
    }

    @Test func testR_F15_8_PruneRemovesEntriesWithMissingFiles() throws {
        try withTempDirectory { dir in
            let manager = ImportedSoundManager(directory: dir.appendingPathComponent("Imported"))
            let source = try makeSource(dir, "a.wav")
            let kept = try manager.importFile(from: source, existing: []) { _ in 10 }
            let lost = ImportedSound(name: "mất", fileName: "\(UUID().uuidString).wav", durationSeconds: 10)
            #expect(manager.pruningMissing([kept, lost]) == [kept])
        }
    }

    @Test func testR_F15_7_DeleteRemovesFileFromDisk() throws {
        try withTempDirectory { dir in
            let manager = ImportedSoundManager(directory: dir.appendingPathComponent("Imported"))
            let sound = try manager.importFile(from: try makeSource(dir, "a.wav"), existing: []) { _ in 10 }
            manager.delete(sound)
            #expect(!FileManager.default.fileExists(atPath: manager.fileURL(for: sound).path))
        }
    }

    @Test func testRebuildListFromDirectoryNamesSoundsSequentially() throws {
        try withTempDirectory { dir in
            let manager = ImportedSoundManager(directory: dir.appendingPathComponent("Imported"))
            _ = try manager.importFile(from: try makeSource(dir, "a.wav"), existing: []) { _ in 10 }
            _ = try manager.importFile(from: try makeSource(dir, "b.mp3"), existing: []) { _ in 10 }
            try Data([1]).write(to: manager.directory.appendingPathComponent("rac.txt"))
            let rebuilt = manager.rebuildList { _ in 12 }
            #expect(rebuilt.map(\.name) == ["Âm của bạn 1", "Âm của bạn 2"])
            #expect(rebuilt.allSatisfy { $0.durationSeconds == 12 })
        }
    }
}
