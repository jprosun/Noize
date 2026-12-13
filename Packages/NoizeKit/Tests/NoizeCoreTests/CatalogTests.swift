// Test hợp đồng của lead. Agent khác không sửa file này.
import Testing
@testable import NoizeCore

@Suite struct CatalogTests {
    @Test func testBundledCatalogAndScenesLoad() throws {
        let (catalog, scenes) = try CatalogLoader.loadBundled()
        #expect(catalog.sounds.count == 89)
        #expect(catalog.categories.count == 10)
        #expect(scenes.count == 37)
        #expect(Set(catalog.sounds.map(\.id)).count == catalog.sounds.count, "id âm bị trùng")

        for sound in catalog.sounds {
            guard let engine = catalog.engines[sound.engine] else {
                Issue.record("\(sound.id): không có engine \(sound.engine)")
                continue
            }
            #expect(engine.variants.contains(sound.variant), "\(sound.id): variant sai")
            #expect(catalog.category(sound.category) != nil, "\(sound.id): nhóm lạ")
            for (key, value) in sound.params {
                guard let spec = engine.params[key] else {
                    Issue.record("\(sound.id): tham số lạ \(key)")
                    continue
                }
                #expect((spec.min...spec.max).contains(value), "\(sound.id): \(key) ngoài phạm vi")
            }
        }

        let ids = Set(catalog.sounds.map(\.id))
        let sceneIDs = Set(scenes.map(\.id))
        #expect(sceneIDs.count == scenes.count, "id bộ âm bị trùng")
        for scene in scenes {
            #expect(!scene.layers.isEmpty, "\(scene.id): không có lớp")
            #expect(scene.layers.count <= MixState.maxLayers)
            #expect(scene.gradient.count == 2)
            for layer in scene.layers {
                #expect(ids.contains(layer.sound), "\(scene.id): không có âm \(layer.sound)")
            }
            if let breakID = scene.timer?.pomodoro?.breakSceneID {
                #expect(sceneIDs.contains(breakID), "\(scene.id): bộ nghỉ \(breakID) không có")
            }
        }
    }

    @Test func testResolvedParamsMergeOrder() throws {
        let (catalog, _) = try CatalogLoader.loadBundled()
        let rain = try #require(catalog.sound("rain_light"))
        let params = catalog.resolvedParams(for: rain, overrides: ["intensity": 0.9])
        #expect(params["intensity"] == 0.9)
        #expect(params["distance"] == 0.3)
        #expect(params["resonanceHz"] == 0)
    }

    @Test func testPureToneHidesBeatParameter() throws {
        let (catalog, _) = try CatalogLoader.loadBundled()
        let tone = try #require(catalog.sound("pure_tone"))
        #expect(catalog.exposedParams(for: tone).map { $0.key } == ["carrierHz"])
    }
}
