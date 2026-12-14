// Owner: noize-sound-recorded. Static checks of recordings.json against the contract, the bundled files and catalog.json (docs/10-BAN-THU.md §2, §5).
// Decodes the manifest and opens files for their length only; no audio is analysed, so these tests are cheap and always run.
import AVFoundation
import Foundation
import Testing
import NoizeAudio
import NoizeCore

/// The control ranges the recording engine clamps to (docs/10 §2); a map output outside them is a typo.
private let controlRanges: [ControlKind: ClosedRange<Double>] = [
    .gainDb: -60...24, .bedPosition: 0...1, .lowpassHz: 20...20_000, .highpassHz: 20...20_000, .tilt: -1...1, .width: 0...2,
    .wet: 0...1, .motionDb: 0...12, .rate: 0.5...2, .cycleSeconds: 0...600, .eventsPerMinute: 0...600, .eventGainDb: -60...24,
    .overlayDb: -120...24, .space: 0...1,
]

/// Mirrors the engine's `ParamMap` evaluation: lin, log = interpolate log(output) linearly in the input,
/// or recip = k / input with k = output[0]·input[0] (input clamped to its range).
private func mapValue(_ input: Double, _ map: ParamMap) -> Double {
    let a = map.input[0], b = map.input[1], x = map.output[0], y = map.output[1]
    if map.curve == "recip" {
        let clamped = min(max(a, b), max(min(a, b), input))
        let k = x * a
        if min(a, b) > 0, k > 0, k.isFinite { return k / clamped }
    }
    let t = a == b ? (input >= b ? 1 : 0) : min(1, max(0, (input - a) / (b - a)))
    if map.curve == "log", x > 0, y > 0 { return exp(log(x) + t * (log(y) - log(x))) }
    return x + t * (y - x)
}

/// Control values of a sound at the given params, the way the engine sums and overrides them.
private func evaluate(_ sound: RecordedSoundSpec, params: [String: Double]) -> [ControlKind: Double] {
    var values: [ControlKind: Double] = [:]
    let additive: Set<ControlKind> = [.gainDb, .eventGainDb, .overlayDb, .motionDb]
    for control in sound.controls {
        var value = control.value
        if let map = control.map, let input = params[map.param] { value = mapValue(input, map) }
        guard let value else { continue }
        if additive.contains(control.control) { values[control.control, default: 0] += value } else { values[control.control] = value }
    }
    return values
}

@Suite struct RecordingManifestTests {
    private func loadManifest() throws -> RecordingManifest {
        try JSONDecoder().decode(RecordingManifest.self, from: Data(contentsOf: RecordingPaths.manifestURL))
    }

    private func fileDuration(_ spec: RecordingSpec) throws -> Double {
        let file = try AVAudioFile(forReading: RecordingPaths.directory.appendingPathComponent(spec.file))
        return Double(file.length) / file.processingFormat.sampleRate
    }

    @Test func testManifestDecodesAndCoversAllBundledRecordings() throws {
        let manifest = try loadManifest()
        #expect(manifest.schemaVersion == 1)
        #expect(manifest.recordings.count >= 30)   // 30 from wave 4; waves add their own files (home-…, travel-…, night-…, water-…, bell-…)
        #expect(!manifest.sounds.isEmpty)
        for (id, spec) in manifest.recordings {
            #expect(spec.file == "\(id).mp3", "\(id): file name must be the recID")
            #expect(FileManager.default.fileExists(atPath: RecordingPaths.directory.appendingPathComponent(spec.file).path), "\(id): missing \(spec.file)")
            #expect(spec.gainDb.isFinite && abs(spec.gainDb) <= 36, "\(id): gainDb \(spec.gainDb) outside ±36")   // quiet room recordings (fridge, quiet rooms) need +13…+31 dB
        }
        let onDisk = try FileManager.default.contentsOfDirectory(atPath: RecordingPaths.directory.path).filter { $0.hasSuffix(".mp3") }
        #expect(Set(onDisk) == Set(manifest.recordings.values.map(\.file)), "every mp3 must be declared and every declaration must exist")
    }

    @Test func testBedsUseTextureOrCyclesAndEventsUseOneshot() throws {
        let manifest = try loadManifest()
        var used = Set<String>()
        for (soundID, sound) in manifest.sounds {
            #expect(!sound.beds.isEmpty || sound.events != nil, "\(soundID): needs beds or events")
            for bed in sound.beds {
                let spec = try #require(manifest.recordings[bed.rec], "\(soundID): unknown bed rec \(bed.rec)")
                #expect(spec.kind == .texture || spec.kind == .cycles, "\(soundID): bed \(bed.rec) is \(spec.kind)")
                used.insert(bed.rec)
            }
            for rec in sound.events?.recs ?? [] {
                let spec = try #require(manifest.recordings[rec], "\(soundID): unknown event rec \(rec)")
                #expect(spec.kind == .oneshot, "\(soundID): event rec \(rec) is \(spec.kind)")
                used.insert(rec)
            }
            #expect(sound.beds.map(\.at) == sound.beds.map(\.at).sorted(), "\(soundID): beds must ascend on the bed axis")
            #expect(sound.beds.allSatisfy { (0...1).contains($0.at) }, "\(soundID): bed position outside 0…1")
            if let events = sound.events {
                #expect(!events.recs.isEmpty, "\(soundID): events without recs")
                if let pan = events.pan { #expect(pan.count == 2 && pan[0] <= pan[1] && pan.allSatisfy { (-1...1).contains($0) }, "\(soundID): bad pan") }
                if let regularity = events.regularity { #expect((0...1).contains(regularity), "\(soundID): bad regularity") }
            }
        }
        #expect(used == Set(manifest.recordings.keys), "unused recordings: \(Set(manifest.recordings.keys).subtracting(used).sorted())")
    }

    @Test func testEveryMappedParamBelongsToTheEngineOfItsSound() throws {
        let manifest = try loadManifest()
        let (catalog, _) = try CatalogLoader.loadBundled()
        for (soundID, sound) in manifest.sounds {
            let definition = try #require(catalog.sound(soundID), "\(soundID) is not in catalog.json")
            let engine = try #require(catalog.engines[definition.engine], "\(soundID): engine \(definition.engine) missing")
            for control in sound.controls {
                #expect(control.value != nil || control.map != nil, "\(soundID): \(control.control) has neither value nor map")
                guard let map = control.map else { continue }
                #expect(engine.params[map.param] != nil, "\(soundID): \(control.control) maps param \(map.param) which engine \(definition.engine) lacks")
            }
            for key in (sound.overlay ?? [:]).keys {
                #expect(engine.params[key] != nil, "\(soundID): overlay overrides unknown param \(key)")
            }
        }
    }

    @Test func testParamMapsAreWellFormedAndStayInsideTheControlRange() throws {
        let manifest = try loadManifest()
        for (soundID, sound) in manifest.sounds {
            for control in sound.controls {
                let range = try #require(controlRanges[control.control])
                if let value = control.value { #expect(range.contains(value), "\(soundID): \(control.control) constant \(value) outside \(range)") }
                guard let map = control.map else { continue }
                #expect(map.input.count == 2 && map.output.count == 2, "\(soundID): \(control.control) map needs two input and two output numbers")
                guard map.input.count == 2, map.output.count == 2 else { continue }
                #expect(map.input[0] < map.input[1], "\(soundID): \(control.control) input must ascend")
                #expect(map.curve == nil || map.curve == "lin" || map.curve == "log" || map.curve == "recip",
                        "\(soundID): unknown curve \(map.curve ?? "")")
                if map.curve == "log" { #expect(map.output.allSatisfy { $0 > 0 }, "\(soundID): log curve needs positive outputs") }
                if map.curve == "recip" {
                    // output[1] is not used by the engine: it must agree with k / input[1] so the manifest reads true.
                    #expect(map.input[0] > 0 && map.output[0] > 0, "\(soundID): recip curve needs positive input and output")
                    let k = map.output[0] * map.input[0]
                    #expect(abs(k / map.input[1] - map.output[1]) <= 1e-6 * max(1, abs(map.output[1])),
                            "\(soundID): recip output[1] \(map.output[1]) is not k / input[1] = \(k / map.input[1])")
                }
                for out in map.output {
                    // dB kinds add up, so one entry may sit outside the range as long as the sum stays inside (checked at the default below).
                    if [.gainDb, .eventGainDb, .overlayDb, .motionDb].contains(control.control) { continue }
                    #expect(range.contains(out), "\(soundID): \(control.control) output \(out) outside \(range)")
                }
            }
        }
    }

    @Test func testEveryLabelledParamChangesAControl() throws {
        let manifest = try loadManifest()
        let (catalog, _) = try CatalogLoader.loadBundled()
        for (soundID, sound) in manifest.sounds {
            let definition = try #require(catalog.sound(soundID))
            let defaults = catalog.resolvedParams(for: definition)
            for (key, spec) in catalog.exposedParams(for: definition) {
                // Some control must move when the param goes from its minimum to its maximum, and `tempo`-like params may drive an overlay.
                var low = defaults, high = defaults
                low[key] = spec.min
                high[key] = spec.max
                let a = evaluate(sound, params: low), b = evaluate(sound, params: high)
                let moved = Set(a.keys).union(b.keys).filter { abs((a[$0] ?? 0) - (b[$0] ?? 0)) > 1e-9 }
                #expect(!moved.isEmpty, "\(soundID): labelled param \(key) (\(spec.label ?? "")) changes no control between \(spec.min) and \(spec.max)")
            }
        }
    }

    @Test func testDefaultsAreNeutralSoTheSoundStartsAtItsReferenceLevel() throws {
        let manifest = try loadManifest()
        let (catalog, _) = try CatalogLoader.loadBundled()
        for (soundID, sound) in manifest.sounds {
            let definition = try #require(catalog.sound(soundID))
            let values = evaluate(sound, params: catalog.resolvedParams(for: definition))
            let mixesBedAndEvents = sound.events != nil && !sound.beds.isEmpty   // the bed sits under the events: layer gain is negative on purpose
            if !mixesBedAndEvents { #expect(abs(values[.gainDb] ?? 0) <= 6, "\(soundID): layer gainDb at defaults is \(values[.gainDb] ?? 0)") }
            if let rate = values[.rate] { #expect((0.7...1.45).contains(rate), "\(soundID): rate at defaults is \(rate)") }
            if let lowpass = values[.lowpassHz] { #expect(lowpass >= 1500, "\(soundID): lowpass at defaults is \(lowpass) Hz") }
            if sound.events != nil {
                #expect((values[.eventsPerMinute] ?? 0) > 0, "\(soundID): event sound without eventsPerMinute at defaults")
                let net = (values[.eventGainDb] ?? 0) + (values[.gainDb] ?? 0)
                #expect(net <= 12, "\(soundID): net event gain at defaults is \(net) dB (events are normalised to a −6 dBFS peak)")
            }
        }
    }

    @Test func testTrimExcludeAndCutsAreConsistentWithEachFile() throws {
        let manifest = try loadManifest()
        for (id, spec) in manifest.recordings {
            let duration = try fileDuration(spec)
            var lower = 0.0, upper = duration
            if let trim = spec.trim {
                #expect(trim.count == 2 && trim[0] >= 0 && trim[0] < trim[1] && trim[1] <= duration + 0.001, "\(id): bad trim \(trim) for a \(duration) s file")
                if trim.count == 2 { lower = trim[0]; upper = trim[1] }
            }
            var previousEnd = lower
            for span in spec.exclude ?? [] {
                #expect(span.count == 2 && span[0] < span[1], "\(id): bad exclude \(span)")
                guard span.count == 2 else { continue }
                #expect(span[0] >= previousEnd - 1e-9 && span[1] <= upper + 1e-9, "\(id): exclude \(span) must ascend, not overlap, and stay inside trim")
                previousEnd = span[1]
            }
            if let cuts = spec.cuts {
                #expect(spec.kind != .texture, "\(id): texture recordings take no cuts")
                #expect(cuts.count >= 2, "\(id): cuts need at least two points")
                #expect(zip(cuts, cuts.dropFirst()).allSatisfy { $0 < $1 }, "\(id): cuts must strictly ascend")
                #expect(cuts.allSatisfy { $0 >= lower - 1e-9 && $0 <= upper + 1e-9 }, "\(id): cuts must lie inside trim [\(lower), \(upper)]")
            } else {
                #expect(spec.kind != .cycles, "\(id): cycles recordings need cuts")
            }
            if spec.kind == .cycles, let cuts = spec.cuts {
                #expect(zip(cuts, cuts.dropFirst()).allSatisfy { $1 - $0 >= 3.9 }, "\(id): cycles shorter than 4 s")
            }
            if let segment = spec.segmentSeconds {
                #expect(spec.kind == .texture && segment.count == 2 && segment[0] > 0 && segment[0] <= segment[1], "\(id): bad segmentSeconds \(segment)")
                #expect(segment[0] <= (upper - lower) / 2, "\(id): segments longer than the usable file")
            }
            if let fade = spec.crossfadeSeconds, let segment = spec.segmentSeconds {
                #expect(fade > 0 && fade * 4 <= segment[0], "\(id): crossfade \(fade) too long for segments of \(segment[0]) s")
            }
        }
    }

    @Test func testPitchedRecordingsDeclareRootHz() throws {
        let manifest = try loadManifest()
        for id in ["tanpura", "bell-bowl-1", "bell-bowl-2", "bell-bowl-3", "chimes", "night-crickets-tree", "night-crickets-field"] {
            let spec = try #require(manifest.recordings[id])
            #expect((spec.rootHz ?? 0) > 40, "\(id): rootHz missing")
        }
        // Oneshots of tonal sounds (bowls, bells) overlap: their speed spread must stay ≤ ±0.3 % (≈ 5 cents), wave 5.
        // Creature calls (owl) may declare rootHz for pitch mapping and keep the natural ±3 % spread.
        let (catalog, _) = try CatalogLoader.loadBundled()
        let tonal = Set(catalog.sounds.filter(\.isTonal).map(\.id))
        for (soundID, sound) in manifest.sounds where tonal.contains(soundID) {
            for id in sound.events?.recs ?? [] {
                let spec = try #require(manifest.recordings[id])
                #expect((spec.speedSpread ?? 0.03) <= 0.003, "\(soundID)/\(id): tonal oneshot with speed spread \(spec.speedSpread ?? 0.03)")
            }
        }
    }
}
