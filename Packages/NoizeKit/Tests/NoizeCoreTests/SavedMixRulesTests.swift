import Foundation
import Testing
@testable import NoizeCore

@Suite struct SavedMixRulesTests {
    @Test func testR_F08_1_NameIsTrimmedAndLimitedTo40() {
        #expect(SavedMixRules.normalizedName("  Đêm mưa  ") == "Đêm mưa")
        #expect(SavedMixRules.normalizedName("   \n ") == nil)
        #expect(SavedMixRules.normalizedName("") == nil)
        #expect(SavedMixRules.normalizedName(String(repeating: "á", count: 40)) != nil)
        #expect(SavedMixRules.normalizedName(String(repeating: "á", count: 41)) == nil)
    }

    @Test func testR_F08_1_SuggestedNameDropsEditedSuffix() {
        #expect(SavedMixRules.suggestedName(fromTitle: "Mưa rừng (đã chỉnh)") == "Mưa rừng")
        #expect(SavedMixRules.suggestedName(fromTitle: "Mưa rừng") == "Mưa rừng")
        #expect(SavedMixRules.suggestedName(fromTitle: String(repeating: "x", count: 60)).count == 40)
    }

    @Test func testR_F08_2_UnknownSymbolFallsBackToWaveform() {
        #expect(SavedMixRules.symbols.count == 24)
        #expect(SavedMixRules.validSymbol("moon.zzz") == "moon.zzz")
        #expect(SavedMixRules.validSymbol("nope.symbol") == "waveform")
    }

    @Test func testR_F08_3_ColorMustBeOneOfEightElseDefault() {
        #expect(SavedMixRules.colors.count == 8)
        #expect(SavedMixRules.validColor("#a78bfa") == "#A78BFA")
        #expect(SavedMixRules.validColor("#123456") == "#8C9BFF")
    }

    @Test func testR_F08_4_MaxHundredSaved() {
        #expect(SavedMixRules.canSave(currentCount: 99))
        #expect(!SavedMixRules.canSave(currentCount: 100))
    }

    @Test func testR_F08_9_MoveReindexesContiguously() {
        let list = (0..<4).map(makeSaved)
        let moved = SavedMixRules.moved(list, from: 0, to: 2)
        #expect(moved.map(\.name) == ["Mix 1", "Mix 2", "Mix 0", "Mix 3"] || moved.map(\.name) == ["Mix 1", "Mix 0", "Mix 2", "Mix 3"])
        #expect(moved.map(\.sortIndex) == [0, 1, 2, 3])
    }

    @Test func testSortedFollowsSortIndex() {
        var list = (0..<3).map(makeSaved)
        list[0].sortIndex = 2
        list[2].sortIndex = 0
        #expect(SavedMixRules.sorted(list).map(\.name) == ["Mix 2", "Mix 1", "Mix 0"])
    }

    @Test func testAC_F08_2_UndoDeleteRestoresOriginalPosition() {
        let list = (0..<5).map(makeSaved)
        let removed = list[2]
        let after = SavedMixRules.reindexed(list.filter { $0.id != removed.id })
        #expect(after.count == 4)
        let restored = SavedMixRules.restored(removed, at: 2, into: after)
        #expect(restored.map(\.name) == list.map(\.name))
        #expect(restored.map(\.sortIndex) == [0, 1, 2, 3, 4])
    }

    @Test func testR_F08_10_CountsMissingImportedLayers() {
        let here = UUID(), gone = UUID()
        var mix = makeMix(layers: 1)
        mix.layers.append(LayerState(soundID: LayerState.importedSoundID(here), volume: 0.5))
        mix.layers.append(LayerState(soundID: LayerState.importedSoundID(gone), volume: 0.5))
        #expect(SavedMixRules.missingImportedCount(in: mix, availableImportedIDs: [here]) == 1)
        #expect(SavedMixRules.missingImportedCount(in: mix, availableImportedIDs: [here, gone]) == 0)
    }
}
