// Owner: wave 5 BELLS. Bit-exact check that a change leaves other sounds alone: renders 20 s of every catalog sound
// (algorithmic engine, and the recorded engine when recordings.json lists it), with a parameter change at 10 s, and
// prints an FNV-1a hash of the samples. Run on two trees and diff the lines. Only runs with NOIZE_FINGERPRINT=1:
//   NOIZE_FINGERPRINT=1 tools/swift-test.sh <name>-release -c release --filter NoizeToolsTests.SoundFingerprint
// Uses only APIs that predate wave 5, so the same file runs on an older checkout.
import Foundation
import Testing
import NoizeCore
import NoizeDSP
@testable import NoizeAudio

@Suite struct SoundFingerprint {
    private static let enabled = ProcessInfo.processInfo.environment["NOIZE_FINGERPRINT"] == "1"

    private static func hash(_ left: [Float], _ right: [Float]) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for (l, r) in zip(left, right) {
            for bits in [l.bitPattern, r.bitPattern] {
                var v = bits
                for _ in 0..<4 {
                    h ^= UInt64(v & 0xFF)
                    h = h &* 0x0000_0100_0000_01B3
                    v >>= 8
                }
            }
        }
        return h
    }

    private static func render(_ generator: SoundGenerator, change: (key: String, value: Float)?, sampleRate: Double) -> (left: [Float], right: [Float]) {
        let recorded = generator as? RecordingGenerator
        recorded?.prefill()
        let total = Int(20 * sampleRate)
        var left = [Float](repeating: 0, count: total), right = [Float](repeating: 0, count: total)
        var done = 0, since = 0
        left.withUnsafeMutableBufferPointer { l in
            right.withUnsafeMutableBufferPointer { r in
                while done < total {
                    if let change, done == Int(10 * sampleRate) / 512 * 512 { generator.setParameter(change.key, value: change.value) }
                    let n = min(512, total - done)
                    generator.render(left: l.baseAddress! + done, right: r.baseAddress! + done, frameCount: n)
                    done += n
                    since += n
                    if since >= Int(0.1 * sampleRate) {
                        recorded?.feed(boosted: false)
                        since = 0
                    }
                }
            }
        }
        return (left, right)
    }

    @Test(.enabled(if: enabled))
    func testPrintFingerprintOfEverySound() throws {
        let fs = 48_000.0
        let catalog = try CatalogLoader.loadBundled().catalog
        let manifest = try JSONDecoder().decode(RecordingManifest.self, from: Data(contentsOf: RecordingPaths.manifestURL))
        let library = RecordingLibrary(manifest: manifest, directory: RecordingPaths.directory)
        for sound in catalog.sounds.sorted(by: { $0.id < $1.id }) {
            guard let kind = EngineKind(rawValue: sound.engine) else { continue }
            let resolved = catalog.resolvedParams(for: sound)
            let exposed = catalog.exposedParams(for: sound)
            let change = exposed.first.map { (key: $0.0, value: Float($0.1.min + 0.7 * ($0.1.max - $0.1.min))) }
            let seed = LayerSeed.make(soundID: sound.id, slot: 0)
            let algorithmic = GeneratorFactory.make(kind, config: GeneratorConfig(sampleRate: fs, seed: seed, variant: sound.variant,
                                                                                   params: resolved.mapValues { Float($0) }))
            let a = Self.render(algorithmic, change: change, sampleRate: fs)
            print("fp \(sound.id) algorithmic \(String(Self.hash(a.left, a.right), radix: 16))")
            if let plan = library.plan(for: sound.id) {
                let generator = NoizeAudioEngine.makeRecordedGenerator(plan: plan, kind: kind, variant: sound.variant, resolved: resolved,
                                                                       seed: seed, sampleRate: fs)
                let r = Self.render(generator, change: change, sampleRate: fs)
                print("fp \(sound.id) recorded \(String(Self.hash(r.left, r.right), radix: 16))")
            }
        }
    }
}
