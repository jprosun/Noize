import Foundation
import Testing
@testable import NoizeCore

@Suite struct CatalogValidatorTests {
    private func bundled() throws -> (catalog: Catalog, scenes: [ScenePreset]) { try CatalogLoader.loadBundled() }

    /// Sửa catalog và scenes qua JSON (model không có init công khai cho từng trường).
    private func mutated(_ edit: (inout [String: Any], inout [[String: Any]]) -> Void) throws -> (Catalog, [ScenePreset]) {
        let (catalog, scenes) = try bundled()
        let encoder = JSONEncoder()
        var catalogObject = try #require(try JSONSerialization.jsonObject(with: encoder.encode(catalog)) as? [String: Any])
        var sceneObjects = try #require(try JSONSerialization.jsonObject(with: encoder.encode(ScenesFileProxy(scenes: scenes))) as? [String: Any])["scenes"] as? [[String: Any]] ?? []
        edit(&catalogObject, &sceneObjects)
        let decoder = JSONDecoder()
        let newCatalog = try decoder.decode(Catalog.self, from: JSONSerialization.data(withJSONObject: catalogObject))
        let newScenes = try decoder.decode([ScenePreset].self, from: JSONSerialization.data(withJSONObject: sceneObjects))
        return (newCatalog, newScenes)
    }

    private struct ScenesFileProxy: Encodable { var scenes: [ScenePreset] }

    private func sounds(_ c: inout [String: Any]) -> [[String: Any]] { c["sounds"] as? [[String: Any]] ?? [] }

    @Test func testBundledCatalogHasNoErrors() throws {
        let (catalog, scenes) = try bundled()
        #expect(CatalogValidator.validate(catalog, scenes: scenes) == [])
    }

    @Test func testBundledWarningsAreOnlyAdvisory() throws {
        let (catalog, _) = try bundled()
        let warnings = CatalogValidator.warnings(catalog)
        #expect(warnings.allSatisfy { $0.hasPrefix("CV-20") })
    }

    @Test func testCV13_WrongSoundCountIsReported() throws {
        let (catalog, scenes) = try mutated { c, _ in
            var s = c["sounds"] as? [[String: Any]] ?? []
            s.removeLast()
            c["sounds"] = s
        }
        // Bộ âm có thể trỏ tới âm đã bỏ, nên chỉ cần có lỗi CV-13.
        let errors = CatalogValidator.validate(catalog, scenes: scenes)
        #expect(errors.contains { $0.hasPrefix("CV-13") && $0.contains("88") })
    }

    @Test func testCV6_DuplicateAndReservedIDs() throws {
        let (catalog, scenes) = try mutated { c, _ in
            var s = c["sounds"] as? [[String: Any]] ?? []
            s[1]["id"] = s[0]["id"]
            s[2]["id"] = "user_x"
            c["sounds"] = s
        }
        let errors = CatalogValidator.validate(catalog, scenes: scenes)
        #expect(errors.contains { $0.hasPrefix("CV-6") && $0.contains("trùng") })
        #expect(errors.contains { $0.hasPrefix("CV-6") && $0.contains("user") })
    }

    @Test func testCV9_ToneVolumeCapAndNonPositiveVolume() throws {
        let (catalog, scenes) = try mutated { c, _ in
            var s = c["sounds"] as? [[String: Any]] ?? []
            if let i = s.firstIndex(where: { $0["engine"] as? String == "tone" }) { s[i]["defaultVolume"] = 0.9 }
            s[0]["defaultVolume"] = 0.0
            s[1]["gainDb"] = 40.0
            c["sounds"] = s
        }
        let errors = CatalogValidator.validate(catalog, scenes: scenes).filter { $0.hasPrefix("CV-9") }
        #expect(errors.count == 3)
    }

    @Test func testCV7_UnknownCategoryEngineVariant() throws {
        let (catalog, scenes) = try mutated { c, _ in
            var s = c["sounds"] as? [[String: Any]] ?? []
            s[0]["category"] = "khong_co"
            s[1]["engine"] = "khong_co"
            s[2]["variant"] = "khong_co"
            c["sounds"] = s
        }
        let errors = CatalogValidator.validate(catalog, scenes: scenes).filter { $0.hasPrefix("CV-7") }
        #expect(errors.count >= 3)
    }

    @Test func testCV3_ParamSpecMinMaxDefault() throws {
        let (catalog, scenes) = try mutated { c, _ in
            var engines = c["engines"] as? [String: Any] ?? [:]
            guard let key = engines.keys.sorted().first, var engine = engines[key] as? [String: Any],
                  var params = engine["params"] as? [String: Any], let pk = params.keys.sorted().first,
                  var spec = params[pk] as? [String: Any] else { return }
            spec["min"] = 5.0
            spec["max"] = 1.0
            spec["default"] = 9.0
            params[pk] = spec
            engine["params"] = params
            engines[key] = engine
            c["engines"] = engines
        }
        let errors = CatalogValidator.validate(catalog, scenes: scenes).filter { $0.hasPrefix("CV-3") }
        #expect(errors.count >= 2)
    }

    @Test func testCV4_ExposedOrderPointsToMissingParam() throws {
        let (catalog, scenes) = try mutated { c, _ in
            var engines = c["engines"] as? [String: Any] ?? [:]
            guard let key = engines.keys.sorted().first, var engine = engines[key] as? [String: Any] else { return }
            var order = engine["exposedOrder"] as? [String] ?? []
            order.append("khongCo")
            engine["exposedOrder"] = order
            engines[key] = engine
            c["engines"] = engines
        }
        #expect(CatalogValidator.validate(catalog, scenes: scenes).contains { $0.hasPrefix("CV-4") && $0.contains("khongCo") })
    }

    @Test func testCV11_HeadphonesAndTonalFlags() throws {
        let (catalog, scenes) = try mutated { c, _ in
            var s = c["sounds"] as? [[String: Any]] ?? []
            s[0]["needsHeadphones"] = true
            s[0]["isTonal"] = true
            c["sounds"] = s
        }
        #expect(CatalogValidator.validate(catalog, scenes: scenes).filter { $0.hasPrefix("CV-11") }.count == 2)
    }

    @Test func testCV15_SceneWithUnknownSoundAndTooManyLayers() throws {
        let (catalog, scenes) = try mutated { _, scenes in
            var layers = scenes[0]["layers"] as? [[String: Any]] ?? []
            layers[0]["sound"] = "khong_co"
            scenes[0]["layers"] = layers
            scenes[1]["layers"] = []
        }
        let errors = CatalogValidator.validate(catalog, scenes: scenes).filter { $0.hasPrefix("CV-15") }
        #expect(errors.contains { $0.contains("khong_co") })
        #expect(errors.contains { $0.contains("0 lớp") })
    }

    @Test func testCV17_SceneEqOutOfRange() throws {
        let (catalog, scenes) = try mutated { _, scenes in
            scenes[0]["eq"] = ["lowCutHz": 600.0, "highCutHz": 1000.0, "tilt": 2.0, "bands": [0, 0, 0], "notch": ["enabled": false, "frequencyHz": 4000.0, "widthOctaves": 1.0]] as [String: Any]
        }
        let errors = CatalogValidator.validate(catalog, scenes: scenes).filter { $0.hasPrefix("CV-17") }
        #expect(errors.count >= 3)
    }

    @Test func testCV18_TimerRules() throws {
        let (catalog, scenes) = try mutated { _, scenes in
            scenes[0]["timer"] = ["kind": "sleep", "minutes": 3, "fadeOutSeconds": 600] as [String: Any]
            scenes[1]["timer"] = ["kind": "pomodoro"] as [String: Any]
            scenes[2]["timer"] = ["kind": "pomodoro", "pomodoro": ["focusMinutes": 25, "shortBreakMinutes": 5, "longBreakMinutes": 15, "cyclesBeforeLongBreak": 4, "totalCycles": 4, "autoStartNext": true, "breakSceneID": "khong_co", "chime": "chime"]] as [String: Any]
        }
        let errors = CatalogValidator.validate(catalog, scenes: scenes).filter { $0.hasPrefix("CV-18") }
        #expect(errors.contains { $0.contains("minutes ngoài 5…720") })
        #expect(errors.contains { $0.contains("nhỏ hơn thời lượng") })
        #expect(errors.contains { $0.contains("thiếu cấu hình") })
        #expect(errors.contains { $0.contains("breakSceneID") })
    }

    @Test func testCV14_DuplicateSceneID() throws {
        let (catalog, scenes) = try mutated { _, scenes in scenes[1]["id"] = scenes[0]["id"] }
        #expect(CatalogValidator.validate(catalog, scenes: scenes).contains { $0.hasPrefix("CV-14") && $0.contains("trùng") })
    }

    @Test func testCV1_SchemaVersion() throws {
        let (catalog, scenes) = try mutated { c, _ in c["schemaVersion"] = 2 }
        #expect(CatalogValidator.validate(catalog, scenes: scenes).contains { $0.hasPrefix("CV-1") })
    }
}
