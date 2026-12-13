// Test hợp đồng của lead. Agent khác không sửa file này.
import XCTest
@testable import NoizeCore

final class CatalogTests: XCTestCase {
    func testBundledCatalogAndScenesLoad() throws {
        let (catalog, scenes) = try CatalogLoader.loadBundled()
        XCTAssertEqual(catalog.sounds.count, 89)
        XCTAssertEqual(catalog.categories.count, 10)
        XCTAssertEqual(scenes.count, 37)
        XCTAssertEqual(Set(catalog.sounds.map(\.id)).count, catalog.sounds.count, "id âm bị trùng")

        for sound in catalog.sounds {
            guard let engine = catalog.engines[sound.engine] else {
                XCTFail("\(sound.id): không có engine \(sound.engine)")
                continue
            }
            XCTAssertTrue(engine.variants.contains(sound.variant), "\(sound.id): variant sai")
            XCTAssertNotNil(catalog.category(sound.category), "\(sound.id): nhóm lạ")
            for (key, value) in sound.params {
                guard let spec = engine.params[key] else {
                    XCTFail("\(sound.id): tham số lạ \(key)")
                    continue
                }
                XCTAssertTrue((spec.min...spec.max).contains(value), "\(sound.id): \(key) ngoài phạm vi")
            }
        }

        let ids = Set(catalog.sounds.map(\.id))
        let sceneIDs = Set(scenes.map(\.id))
        XCTAssertEqual(sceneIDs.count, scenes.count, "id bộ âm bị trùng")
        for scene in scenes {
            XCTAssertFalse(scene.layers.isEmpty, "\(scene.id): không có lớp")
            XCTAssertLessThanOrEqual(scene.layers.count, MixState.maxLayers)
            XCTAssertEqual(scene.gradient.count, 2)
            for layer in scene.layers {
                XCTAssertTrue(ids.contains(layer.sound), "\(scene.id): không có âm \(layer.sound)")
            }
            if let breakID = scene.timer?.pomodoro?.breakSceneID {
                XCTAssertTrue(sceneIDs.contains(breakID), "\(scene.id): bộ nghỉ \(breakID) không có")
            }
        }
    }

    func testResolvedParamsMergeOrder() throws {
        let (catalog, _) = try CatalogLoader.loadBundled()
        let rain = try XCTUnwrap(catalog.sound("rain_light"))
        let params = catalog.resolvedParams(for: rain, overrides: ["intensity": 0.9])
        XCTAssertEqual(params["intensity"], 0.9)
        XCTAssertEqual(params["distance"], 0.3)
        XCTAssertEqual(params["resonanceHz"], 0)
    }

    func testPureToneHidesBeatParameter() throws {
        let (catalog, _) = try CatalogLoader.loadBundled()
        let tone = try XCTUnwrap(catalog.sound("pure_tone"))
        XCTAssertEqual(catalog.exposedParams(for: tone).map { $0.key }, ["carrierHz"])
    }
}
