import Foundation

/// Kiểm tra catalog và bộ âm theo docs/05 (CV-1…CV-18, CV-20). CV-5 và CV-19 cần NoizeDSP và UIKit nên nằm ở nơi khác.
public enum CatalogValidator {
    public static let expectedSoundCount = 89
    public static let expectedSceneCount = 37

    static let tonalEngines: Set<String> = ["bell", "chimes", "drone", "pluck", "tone"]
    static let allowedTags: Set<String> = ["sleep", "focus", "relax", "meditate", "mask", "baby"]
    static let allowedUnits: Set<String> = ["", "Hz", "giây", "giọt/giây", "lần/giây", "người", "nhịp/phút"]
    static let warmupChoices: Set<Int> = [0, 5, 10, 15, 30, 60]

    /// Trả danh sách lỗi dạng chữ; rỗng là hợp lệ.
    public static func validate(_ catalog: Catalog, scenes: [ScenePreset]) -> [String] {
        var errors: [String] = []
        validateCatalog(catalog, into: &errors)
        validateScenes(scenes, catalog: catalog, into: &errors)
        return errors
    }

    /// CV-20: biến thể engine không âm nào dùng (chỉ cảnh báo, không tính là lỗi).
    public static func warnings(_ catalog: Catalog) -> [String] {
        let used = Set(catalog.sounds.map { "\($0.engine)/\($0.variant)" })
        var result: [String] = []
        for (engine, spec) in catalog.engines.sorted(by: { $0.key < $1.key }) {
            for variant in spec.variants where !used.contains("\(engine)/\(variant)") {
                result.append("CV-20: biến thể \(engine)/\(variant) không âm nào dùng")
            }
        }
        return result
    }

    // MARK: Helpers

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    private static func validHex(_ s: String) -> Bool { matches(s, "^#[0-9A-F]{6}$") }
    private static func lengthOK(_ s: String, _ range: ClosedRange<Int>) -> Bool { range.contains(s.count) }

    // MARK: Catalog

    private static func validateCatalog(_ catalog: Catalog, into errors: inout [String]) {
        if catalog.schemaVersion != 1 { errors.append("CV-1: catalog.schemaVersion = \(catalog.schemaVersion), cần 1") }

        // CV-2
        var categoryIDs = Set<String>()
        for category in catalog.categories {
            if !categoryIDs.insert(category.id).inserted { errors.append("CV-2: id nhóm trùng \(category.id)") }
            if !matches(category.id, "^[a-z_]+$") { errors.append("CV-2: id nhóm sai định dạng \(category.id)") }
            if !validHex(category.colorHex) { errors.append("CV-2: nhóm \(category.id) colorHex sai \(category.colorHex)") }
            if !lengthOK(category.name, 1...30) { errors.append("CV-2: tên nhóm \(category.id) phải 1–30 ký tự") }
            if !catalog.sounds.contains(where: { $0.category == category.id }) { errors.append("CV-2: nhóm \(category.id) không có âm nào") }
        }

        // CV-3, CV-4
        for (engineID, engine) in catalog.engines.sorted(by: { $0.key < $1.key }) {
            if engine.variants.isEmpty || Set(engine.variants).count != engine.variants.count {
                errors.append("CV-7: engine \(engineID) có variants rỗng hoặc trùng")
            }
            for (key, spec) in engine.params.sorted(by: { $0.key < $1.key }) {
                let id = "\(engineID).\(key)"
                if !(spec.min < spec.max) { errors.append("CV-3: \(id) min phải nhỏ hơn max") }
                if spec.defaultValue < spec.min || spec.defaultValue > spec.max { errors.append("CV-3: \(id) default ngoài min…max") }
                if let label = spec.label {
                    if !lengthOK(label, 1...30) { errors.append("CV-3: \(id) nhãn phải 1–30 ký tự") }
                    guard let unit = spec.unit else { errors.append("CV-3: \(id) có nhãn nhưng thiếu unit"); continue }
                    if !allowedUnits.contains(unit) { errors.append("CV-3: \(id) unit lạ \(unit)") }
                    if (spec.step ?? 0) <= 0 { errors.append("CV-3: \(id) có nhãn nhưng step không dương") }
                }
            }
            var seen = Set<String>()
            for key in engine.exposedOrder {
                if !seen.insert(key).inserted { errors.append("CV-4: \(engineID).exposedOrder trùng \(key)") }
                guard let spec = engine.params[key] else { errors.append("CV-4: \(engineID).exposedOrder có \(key) không thuộc params"); continue }
                if !spec.isExposed { errors.append("CV-4: \(engineID).exposedOrder có \(key) không có nhãn") }
            }
        }

        // CV-6…CV-12
        var soundIDs = Set<String>()
        for sound in catalog.sounds {
            let id = sound.id
            if !soundIDs.insert(id).inserted { errors.append("CV-6: id âm trùng \(id)") }
            if !matches(id, "^[a-z0-9_]+$") { errors.append("CV-6: id âm sai định dạng \(id)") }
            if id.hasPrefix("user") { errors.append("CV-6: id âm \(id) không được bắt đầu bằng user") }
            if !categoryIDs.contains(sound.category) { errors.append("CV-7: \(id) nhóm lạ \(sound.category)") }

            let engine = catalog.engines[sound.engine]
            if engine == nil { errors.append("CV-7: \(id) engine lạ \(sound.engine)") }
            if let engine, !engine.variants.contains(sound.variant) { errors.append("CV-7: \(id) variant lạ \(sound.variant)") }

            if let engine {
                for (key, value) in sound.params.sorted(by: { $0.key < $1.key }) {
                    guard let spec = engine.params[key] else { errors.append("CV-8: \(id) tham số lạ \(key)"); continue }
                    if value < spec.min || value > spec.max { errors.append("CV-8: \(id).\(key) = \(value) ngoài \(spec.min)…\(spec.max)") }
                }
                // CV-12
                for key in sound.hiddenParams ?? [] where !engine.exposedOrder.contains(key) {
                    errors.append("CV-12: \(id) hiddenParams \(key) không thuộc exposedOrder")
                }
            }

            // CV-9
            let volumeCap = sound.engine == "tone" ? 0.6 : 1.0
            if sound.defaultVolume <= 0 || sound.defaultVolume > volumeCap { errors.append("CV-9: \(id) defaultVolume \(sound.defaultVolume) ngoài (0, \(volumeCap)]") }
            if sound.gainDb < -24 || sound.gainDb > 24 { errors.append("CV-9: \(id) gainDb ngoài −24…+24") }

            // CV-10
            if !lengthOK(sound.name, 1...30) { errors.append("CV-10: \(id) tên phải 1–30 ký tự") }
            if !lengthOK(sound.description, 1...120) { errors.append("CV-10: \(id) mô tả phải 1–120 ký tự") }
            for tag in sound.tags where !allowedTags.contains(tag) { errors.append("CV-10: \(id) tag lạ \(tag)") }

            // CV-11
            let binaural = sound.engine == "tone" && sound.variant == "binaural"
            if sound.needsHeadphones != binaural { errors.append("CV-11: \(id) needsHeadphones phải \(binaural)") }
            let tonal = tonalEngines.contains(sound.engine)
            if sound.isTonal != tonal { errors.append("CV-11: \(id) isTonal phải \(tonal)") }
        }

        // CV-13
        if catalog.sounds.count != expectedSoundCount { errors.append("CV-13: có \(catalog.sounds.count) âm, cần \(expectedSoundCount)") }
    }

    // MARK: Scenes

    private static func validateScenes(_ scenes: [ScenePreset], catalog: Catalog, into errors: inout [String]) {
        // CV-13
        if scenes.count != expectedSceneCount { errors.append("CV-13: có \(scenes.count) bộ âm, cần \(expectedSceneCount)") }
        let sceneIDs = Set(scenes.map(\.id))
        var seenScenes = Set<String>()

        for scene in scenes {
            let id = scene.id
            // CV-14
            if !seenScenes.insert(id).inserted { errors.append("CV-14: id bộ âm trùng \(id)") }
            if !matches(id, "^[a-z0-9_]+$") { errors.append("CV-14: id bộ âm sai định dạng \(id)") }
            if scene.gradient.count != 2 || !scene.gradient.allSatisfy(validHex) { errors.append("CV-14: \(id) gradient phải đúng 2 mã #RRGGBB") }
            if !lengthOK(scene.name, 1...30) { errors.append("CV-14: \(id) tên phải 1–30 ký tự") }
            if let note = scene.note, note.count > 100 { errors.append("CV-14: \(id) note quá 100 ký tự") }

            // CV-15, CV-16
            if !(1...MixState.maxLayers).contains(scene.layers.count) { errors.append("CV-15: \(id) có \(scene.layers.count) lớp, cần 1…8") }
            var usedSounds = Set<String>()
            for layer in scene.layers {
                let tag = "\(id)/\(layer.sound)"
                if !usedSounds.insert(layer.sound).inserted { errors.append("CV-15: \(id) có âm trùng \(layer.sound)") }
                let definition = catalog.sound(layer.sound)
                if definition == nil { errors.append("CV-15: \(tag) âm không có trong catalog") }
                let cap = definition?.engine == "tone" ? 0.6 : 1.0
                if layer.volume <= 0 || layer.volume > cap { errors.append("CV-15: \(tag) volume \(layer.volume) ngoài (0, \(cap)]") }

                if let params = layer.params, let definition, let engine = catalog.engines[definition.engine] {
                    for (key, value) in params.sorted(by: { $0.key < $1.key }) {
                        guard let spec = engine.params[key], spec.isExposed else { errors.append("CV-16: \(tag) tham số \(key) không có nhãn hoặc không thuộc engine"); continue }
                        if value < spec.min || value > spec.max { errors.append("CV-16: \(tag).\(key) ngoài min…max") }
                    }
                }
                if let pan = layer.pan, pan < -1 || pan > 1 { errors.append("CV-16: \(tag) pan ngoài −1…1") }
                let low = layer.lowCutHz ?? 20
                let high = layer.highCutHz ?? 20_000
                if low < 20 || low > 2000 { errors.append("CV-16: \(tag) lowCutHz ngoài 20…2000") }
                if high < 200 || high > 20_000 { errors.append("CV-16: \(tag) highCutHz ngoài 200…20000") }
                if high < 2 * low { errors.append("CV-16: \(tag) highCutHz phải ≥ 2 × lowCutHz") }
                if let animate = layer.animate, animate < 0 || animate > 1 { errors.append("CV-16: \(tag) animate ngoài 0…1") }
            }

            // CV-17
            if let eq = scene.eq {
                if eq.bands.count != 10 { errors.append("CV-17: \(id) eq cần đúng 10 dải") }
                if eq.bands.contains(where: { !EQSettings.gainRange.contains($0) }) { errors.append("CV-17: \(id) dải eq ngoài −18…+6") }
                if !EQSettings.lowCutRange.contains(eq.lowCutHz) { errors.append("CV-17: \(id) eq.lowCutHz ngoài 20…1000") }
                if !EQSettings.highCutRange.contains(eq.highCutHz) { errors.append("CV-17: \(id) eq.highCutHz ngoài 1000…20000") }
                if eq.highCutHz < 2 * eq.lowCutHz { errors.append("CV-17: \(id) eq.highCutHz phải ≥ 2 × lowCutHz") }
                if eq.tilt < -1 || eq.tilt > 1 { errors.append("CV-17: \(id) eq.tilt ngoài −1…1") }
            }

            // CV-18
            if let timer = scene.timer { validateTimer(timer, sceneID: id, sceneIDs: sceneIDs, into: &errors) }
        }
    }

    private static func validateTimer(_ timer: TimerSpec, sceneID: String, sceneIDs: Set<String>, into errors: inout [String]) {
        let id = sceneID
        switch timer.kind {
        case .sleep:
            guard let minutes = timer.minutes, let fade = timer.fadeOutSeconds else {
                errors.append("CV-18: \(id) timer sleep thiếu minutes hoặc fadeOutSeconds"); return
            }
            if !(5...720).contains(minutes) { errors.append("CV-18: \(id) sleep minutes ngoài 5…720") }
            if !(10...600).contains(fade) { errors.append("CV-18: \(id) sleep fadeOutSeconds ngoài 10…600") }
            if fade >= minutes * 60 { errors.append("CV-18: \(id) fadeOutSeconds phải nhỏ hơn thời lượng") }
        case .pomodoro:
            guard let p = timer.pomodoro else { errors.append("CV-18: \(id) timer pomodoro thiếu cấu hình"); return }
            if !(1...90).contains(p.focusMinutes) { errors.append("CV-18: \(id) focusMinutes ngoài 1…90") }
            if !(1...30).contains(p.shortBreakMinutes) { errors.append("CV-18: \(id) shortBreakMinutes ngoài 1…30") }
            if !(1...60).contains(p.longBreakMinutes) { errors.append("CV-18: \(id) longBreakMinutes ngoài 1…60") }
            if !(2...8).contains(p.cyclesBeforeLongBreak) { errors.append("CV-18: \(id) cyclesBeforeLongBreak ngoài 2…8") }
            if !(1...12).contains(p.totalCycles) { errors.append("CV-18: \(id) totalCycles ngoài 1…12") }
            if let breakID = p.breakSceneID, !sceneIDs.contains(breakID) { errors.append("CV-18: \(id) breakSceneID \(breakID) không tồn tại") }
        case .meditation:
            guard let m = timer.meditation else { errors.append("CV-18: \(id) timer meditation thiếu cấu hình"); return }
            if !(1...120).contains(m.minutes) { errors.append("CV-18: \(id) meditation minutes ngoài 1…120") }
            if !warmupChoices.contains(m.warmupSeconds) { errors.append("CV-18: \(id) warmupSeconds không thuộc 0, 5, 10, 15, 30, 60") }
            if m.intervalMinutes != 0 && !((1...30).contains(m.intervalMinutes) && m.intervalMinutes < m.minutes) {
                errors.append("CV-18: \(id) intervalMinutes phải là 0 hoặc 1…30 và nhỏ hơn minutes")
            }
            if !(1...3).contains(m.startStrikes) { errors.append("CV-18: \(id) startStrikes ngoài 1…3") }
            if !(1...5).contains(m.endStrikes) { errors.append("CV-18: \(id) endStrikes ngoài 1…5") }
        case .breathing:
            guard let b = timer.breathing else { errors.append("CV-18: \(id) timer breathing thiếu cấu hình"); return }
            if !(1...30).contains(b.minutes) { errors.append("CV-18: \(id) breathing minutes ngoài 1…30") }
            if b.pattern.cycleSeconds <= 0 { errors.append("CV-18: \(id) mẫu thở có chu kỳ 0") }
            if b.pattern.id == "custom" {
                let p = b.pattern
                if !(2...10).contains(p.inhale) || !(0...10).contains(p.holdIn) || !(2...12).contains(p.exhale) || !(0...10).contains(p.holdOut) {
                    errors.append("CV-18: \(id) mẫu thở tùy chỉnh ngoài phạm vi")
                }
            } else if !BreathingPattern.presets.contains(where: { $0.id == b.pattern.id }) {
                errors.append("CV-18: \(id) mẫu thở lạ \(b.pattern.id)")
            }
        }
    }
}
