// Test hợp đồng của lead. Agent khác không sửa file này.
import Testing
import NoizeCore
import NoizeDSP
@testable import NoizeAudio

@Suite struct MockEngineTests {
    @MainActor
    @Test func testMockEnginePlaysAndPauses() throws {
        let engine = MockAudioEngine()
        try engine.play(fadeInSeconds: 1)
        #expect(engine.isPlaying)
        engine.pause(fadeOutSeconds: 1)
        #expect(!engine.isPlaying)
    }

    /// Tên engine trong catalog.json và EngineKind trong NoizeDSP phải khớp nhau hoàn toàn.
    @Test func testCatalogEnginesMatchEngineKinds() throws {
        let (catalog, _) = try CatalogLoader.loadBundled()
        for name in catalog.engines.keys {
            #expect(EngineKind(rawValue: name) != nil, "Thiếu EngineKind.\(name)")
        }
        for kind in EngineKind.allCases {
            #expect(catalog.engines[kind.rawValue] != nil, "catalog.json thiếu engine \(kind.rawValue)")
        }
    }
}
