// Test hợp đồng của lead. Agent khác không sửa file này.
import XCTest
import NoizeCore
import NoizeDSP
@testable import NoizeAudio

final class MockEngineTests: XCTestCase {
    @MainActor
    func testMockEnginePlaysAndPauses() throws {
        let engine = MockAudioEngine()
        try engine.play(fadeInSeconds: 1)
        XCTAssertTrue(engine.isPlaying)
        engine.pause(fadeOutSeconds: 1)
        XCTAssertFalse(engine.isPlaying)
    }

    /// Tên engine trong catalog.json và EngineKind trong NoizeDSP phải khớp nhau hoàn toàn.
    func testCatalogEnginesMatchEngineKinds() throws {
        let (catalog, _) = try CatalogLoader.loadBundled()
        for name in catalog.engines.keys {
            XCTAssertNotNil(EngineKind(rawValue: name), "Thiếu EngineKind.\(name)")
        }
        for kind in EngineKind.allCases {
            XCTAssertNotNil(catalog.engines[kind.rawValue], "catalog.json thiếu engine \(kind.rawValue)")
        }
    }
}
