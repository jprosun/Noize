// Owner: noize-sound-life. Thresholds: docs/04b-AM-SINH-VAT-VA-MAY.md (mục chung và mục "Test riêng" của từng engine).
//
// Biến môi trường:
//   NOIZE_LIFE_ONLY=a,b   chỉ chạy các âm có id trong danh sách (dev loop).
//   NOIZE_LIFE_REPORT=1   in bảng độ to / đỉnh / thời gian render của 29 âm.
//   NOIZE_AUDITIONS=1     testExportAuditions xuất build/auditions/<id>.wav (30 giây mỗi âm).
import Accelerate
import Foundation
import Testing
@testable import NoizeDSP

// MARK: - Catalog

private struct LifeSoundInfo {
    let id: String
    let kind: EngineKind
    let variant: String
    let params: [String: Float]
}

private enum LifeCatalog {
    /// Đọc catalog.json thật (NoizeDSPTests không phụ thuộc NoizeCore) theo đường dẫn tương đối từ file này.
    static let json: [String: Any] = {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let url = root.appendingPathComponent("Sources/NoizeCore/Resources/catalog.json")
        let data = try! Data(contentsOf: url)
        return try! JSONSerialization.jsonObject(with: data) as! [String: Any]
    }()

    static func sound(_ id: String) -> LifeSoundInfo {
        let sounds = json["sounds"] as! [[String: Any]]
        let engines = json["engines"] as! [String: [String: Any]]
        let entry = sounds.first { ($0["id"] as? String) == id }!
        let engineName = entry["engine"] as! String
        var params: [String: Float] = [:]
        let defaults = engines[engineName]!["params"] as! [String: [String: Any]]
        for (key, spec) in defaults { params[key] = (spec["default"] as! NSNumber).floatValue }
        for (key, value) in (entry["params"] as? [String: Any]) ?? [:] { params[key] = (value as! NSNumber).floatValue }
        return LifeSoundInfo(id: id, kind: EngineKind(rawValue: engineName)!,
                             variant: entry["variant"] as! String, params: params)
    }
}

// MARK: - Danh sách âm

private enum LifeMeter { case full, gated, peak }

private let lifeSounds: [(id: String, meter: LifeMeter)] = [
    ("crickets", .full), ("cicadas", .full), ("night_insects", .full),
    ("frogs", .gated),
    ("birds_morning", .gated), ("birds_forest", .gated), ("owl", .gated),
    ("cat_purr", .full),
    ("heartbeat", .gated), ("womb", .full),
    ("fan", .full), ("ceiling_fan", .full), ("ac", .full), ("fridge", .full), ("vacuum", .full),
    ("hair_dryer", .full), ("washer", .full), ("airplane", .full), ("car_ride", .full), ("spaceship", .full),
    ("train", .full),
    ("clock", .peak), ("typing", .peak),
    ("cafe", .full), ("library", .gated), ("crowd", .full),
    ("city_distant", .full), ("highway", .full),
    ("shush", .full),
]

/// Lọc theo NOIZE_LIFE_ONLY khi đang chỉnh một vài engine.
private let activeSounds: [(id: String, meter: LifeMeter)] = {
    guard let only = ProcessInfo.processInfo.environment["NOIZE_LIFE_ONLY"], !only.isEmpty else { return lifeSounds }
    let wanted = Set(only.split(separator: ",").map { String($0) })
    return lifeSounds.filter { wanted.contains($0.id) }
}()

private func isActive(_ id: String) -> Bool { activeSounds.contains { $0.id == id } }

private let soundIDs: [String] = activeSounds.map { $0.id }

private func meterOf(_ id: String) -> LifeMeter { lifeSounds.first { $0.id == id }!.meter }

#if DEBUG
private let isDebugBuild = true
#else
private let isDebugBuild = false
#endif

// MARK: - Render

/// Bản Debug chạy engine chậm hơn Release hàng chục lần: các phép đo thống kê ổn định sau vài chục giây thì rút còn một nửa (không dưới 20 giây).
private func dur(_ seconds: Double) -> Double { isDebugBuild ? max(seconds / 2, 20) : seconds }

private let fs = 48_000.0

private func lifeSeed(_ id: String, _ k: Int = 0) -> UInt64 {
    fnv1a64(id) &+ UInt64(k) &* 0x9E37_79B9_7F4A_7C15
}

private func makeGenerator(_ id: String, sampleRate: Double = fs, seedIndex: Int = 0,
                           overrides: [String: Float] = [:]) -> SoundGenerator {
    let info = LifeCatalog.sound(id)
    var params = info.params
    for (key, value) in overrides { params[key] = value }
    let config = GeneratorConfig(sampleRate: sampleRate, seed: lifeSeed(id, seedIndex),
                                 variant: info.variant, params: params)
    return GeneratorFactory.make(info.kind, config: config)
}

private func renderSound(_ id: String, seconds: Double, sampleRate: Double = fs, seedIndex: Int = 0,
                         blockSize: Int = 512, overrides: [String: Float] = [:]) -> (left: [Float], right: [Float]) {
    let generator = makeGenerator(id, sampleRate: sampleRate, seedIndex: seedIndex, overrides: overrides)
    return RenderHarness.render(generator, sampleRate: sampleRate, seconds: seconds, blockSize: blockSize)
}

/// Đổi tham số tại đầu khối đầu tiên sau `changeAt`; trả về mẫu thực sự đổi.
private func renderWithChange(_ id: String, seconds: Double, changeAt: Double, changes: [String: Float],
                              sampleRate: Double = fs, blockSize: Int = 512)
    -> (left: [Float], right: [Float], changeSample: Int) {
    let generator = makeGenerator(id, sampleRate: sampleRate)
    let changeBlock = Int((changeAt * sampleRate / Double(blockSize)).rounded(.up))
    let out = RenderHarness.render(generator, sampleRate: sampleRate, seconds: seconds, blockSize: blockSize) { block in
        if block == changeBlock {
            for (key, value) in changes { generator.setParameter(key, value: value) }
        }
    }
    return (out.left, out.right, changeBlock * blockSize)
}

// MARK: - Đo

private func tail(_ x: [Float], skipping seconds: Double, _ sr: Double = fs) -> [Float] {
    Array(x.dropFirst(Int(seconds * sr)))
}

private func mid(_ l: [Float], _ r: [Float]) -> [Float] {
    var out = [Float](repeating: 0, count: min(l.count, r.count))
    for i in 0..<out.count { out[i] = 0.5 * (l[i] + r[i]) }
    return out
}

/// RMS toàn phần: công suất trung bình hai kênh, bỏ 3 giây đầu.
private func fullRmsDb(_ l: [Float], _ r: [Float], _ sr: Double = fs) -> Float {
    let a = tail(l, skipping: 3, sr), b = tail(r, skipping: 3, sr)
    var sum = 0.0
    for i in 0..<min(a.count, b.count) { sum += Double(a[i]) * Double(a[i]) + Double(b[i]) * Double(b[i]) }
    return Float(10 * log10(max(sum / Double(2 * min(a.count, b.count)), 1e-30)))
}

/// RMS có cổng: khối 100 ms, cổng −50 dBFS, bỏ 3 giây đầu.
private func gatedRmsDb(_ l: [Float], _ r: [Float], _ sr: Double = fs) -> Float {
    SignalStats.gatedRmsDb(left: tail(l, skipping: 3, sr), right: tail(r, skipping: 3, sr), sampleRate: sr)
}

private func peakOf(_ l: [Float], _ r: [Float]) -> Float { max(SignalStats.peak(l), SignalStats.peak(r)) }

private func peakDb(_ p: Float) -> Float { 20 * log10f(max(p, 1e-9)) }

/// `maxSampleJump` trong 50 ms sau lúc đổi trừ `maxSampleJump` trong 1 giây trước đó (lấy kênh tệ nhất).
private func extraJump(_ l: [Float], _ r: [Float], at: Int, _ sr: Double = fs) -> Float {
    func jump(_ x: [Float], _ a: Int, _ b: Int) -> Float { SignalStats.maxSampleJump(Array(x[a..<min(b, x.count)])) }
    let window = Int(0.05 * sr), before = Int(sr)
    let after = max(jump(l, at - 1, at + window), jump(r, at - 1, at + window))
    let prior = max(jump(l, at - before, at), jump(r, at - before, at))
    return after - prior
}

/// RMS tuyến tính theo cửa sổ `windowMs`.
private func envelopeLinear(_ x: [Float], _ sr: Double, windowMs: Double) -> [Float] {
    let w = max(1, Int((windowMs * sr / 1000).rounded()))
    let n = x.count / w
    var out = [Float](repeating: 0, count: n)
    for k in 0..<n {
        var sum: Float = 0
        x.withUnsafeBufferPointer { vDSP_svesq($0.baseAddress! + k * w, 1, &sum, vDSP_Length(w)) }
        out[k] = (sum / Float(w)).squareRoot()
    }
    return out
}

private func removeMean(_ x: [Float]) -> [Float] {
    guard !x.isEmpty else { return x }
    let m = x.reduce(0, +) / Float(x.count)
    return x.map { $0 - m }
}

/// Phổ của bao hình (RMS theo cửa sổ, bỏ trung bình), Welch. Trả về (bin Hz, mảng dB theo bin).
private func envelopeSpectrum(_ x: [Float], _ sr: Double, windowMs: Double, fftSize: Int = 2048)
    -> (binHz: Double, db: [Float]) {
    let env = removeMean(envelopeLinear(x, sr, windowMs: windowMs))
    let rate = 1000 / windowMs
    return (rate / Double(fftSize), SpectrumAnalyzer.averageMagnitudesDb(env, sampleRate: rate, fftSize: fftSize))
}

/// Tần số đỉnh trong [lo, hi] Hz của phổ bao hình (nội suy parabol).
private func envelopePeakHz(_ x: [Float], _ sr: Double, windowMs: Double, lo: Double, hi: Double,
                            fftSize: Int = 2048) -> Double {
    let (binHz, db) = envelopeSpectrum(x, sr, windowMs: windowMs, fftSize: fftSize)
    let k0 = max(1, Int((lo / binHz).rounded(.up))), k1 = min(db.count - 2, Int((hi / binHz).rounded(.down)))
    var best = k0
    for k in k0...k1 where db[k] > db[best] { best = k }
    let a = Double(db[best - 1]), b = Double(db[best]), c = Double(db[best + 1])
    let denom = a - 2 * b + c
    let shift = denom == 0 ? 0 : 0.5 * (a - c) / denom
    return (Double(best) + shift) * binHz
}

/// Tự tương quan chuẩn hóa lớn nhất của bao hình trong khoảng trễ [lagFrom, lagTo] mẫu.
/// Trước khi đo, bỏ phần trôi chậm (trung bình trượt `detrend` mẫu) để chỉ còn cấu trúc lặp: sự trôi mức ngẫu nhiên
/// ±1–1,5 dB trong chu kỳ 5–20 giây là chủ ý (04b) và không phải nhịp máy.
private func envelopeAutocorrMax(_ env: [Float], lagFrom: Int, lagTo: Int, detrend: Int = 30) -> Float {
    var x = env
    if detrend > 1, env.count > detrend {
        var prefix = [Double](repeating: 0, count: env.count + 1)
        for i in 0..<env.count { prefix[i + 1] = prefix[i] + Double(env[i]) }
        let half = detrend / 2
        for i in 0..<env.count {
            let a = max(0, i - half), b = min(env.count, i + half + 1)
            x[i] = env[i] - Float((prefix[b] - prefix[a]) / Double(b - a))
        }
    }
    x = removeMean(x)
    var energy: Float = 0
    vDSP_svesq(x, 1, &energy, vDSP_Length(x.count))
    guard energy > 0, lagTo < x.count else { return 0 }
    var best: Float = 0
    for lag in lagFrom...lagTo {
        var dot: Float = 0
        var e1: Float = 0, e2: Float = 0
        let n = x.count - lag
        x.withUnsafeBufferPointer { p in
            vDSP_dotpr(p.baseAddress!, 1, p.baseAddress! + lag, 1, &dot, vDSP_Length(n))
            vDSP_svesq(p.baseAddress!, 1, &e1, vDSP_Length(n))
            vDSP_svesq(p.baseAddress! + lag, 1, &e2, vDSP_Length(n))
        }
        guard e1 > 0, e2 > 0 else { continue }
        best = max(best, dot / (e1 * e2).squareRoot())
    }
    return best
}

/// Dò lặp vòng bằng `SignalStats.literalRepeatMax`, có hai bước làm cứng phép đo:
/// 1. Nhấn cao tần (y[n] = x[n] − 0,97·x[n−1]): tín hiệu toàn tần số thấp (nhiễu nâu, tiếng ù) chỉ có vài bậc tự do trong cửa sổ
///    2048 mẫu, nên tìm được đoạn "giống hệt" thuần ngẫu nhiên (r ≈ 0,99) dù không có vòng lặp nào; làm trắng phổ thì đoạn lặp
///    thật vẫn cho r ≈ 1 còn nhiễu thì không.
/// 2. Cộng nhiễu nền xác định −100 dBFS: tương quan chéo bằng FFT Float32 của thư viện sai số lớn ở các cửa sổ gần như im
///    lặng (chân bao hình của âm thưa) và báo r = 1 giả (đã kiểm bằng tương quan trực tiếp: r thật ≈ 0,28).
private func literalRepeatMax(_ x: [Float]) -> Float {
    var y = [Float](repeating: 0, count: x.count)
    var rng = Rng(seed: 0x51AB_1E5)
    var previous: Float = 0
    for i in 0..<x.count {
        y[i] = x[i] - 0.97 * previous + 1e-5 * rng.bipolar()
        previous = x[i]
    }
    return SignalStats.literalRepeatMax(y, sampleRate: fs)
}

/// Trễ (tính bằng mẫu bao hình) của đỉnh cục bộ cao nhất của tự tương quan chuẩn hóa trong [from, to].
private func autocorrPeakLag(_ env: [Float], from: Int, to: Int) -> (lag: Int, value: Float) {
    var values = [Float](repeating: 0, count: to + 2)
    for lag in max(from - 1, 1)...(to + 1) {
        values[lag] = envelopeAutocorrMax(env, lagFrom: lag, lagTo: lag, detrend: 0)
    }
    var best = (lag: from, value: Float(-2))
    for lag in from...to where values[lag] >= values[lag - 1] && values[lag] >= values[lag + 1] {
        if values[lag] > best.value { best = (lag, values[lag]) }
    }
    return best
}

/// Chu kỳ khớp ray: tự tương quan của bao hình 5 ms (tín hiệu đã highpass 800 Hz, chỉ còn tiếng cạch) trong khoảng ±15% quanh
/// chu kỳ kỳ vọng. Khoảng hẹp để loại các trễ trong cùng một khớp (giá trước ↔ giá sau, Δ), vốn cố định và rất mạnh.
private func jointPeriod(_ x: [Float], expected: Double) -> Double {
    let env = envelopeLinear(highpassed(x, hz: 800), fs, windowMs: 5)
    let peak = autocorrPeakLag(env, from: Int(0.85 * expected / 0.005), to: Int(1.15 * expected / 0.005))
    return Double(peak.lag) * 0.005
}

/// Chỉ số mẫu của các lần gõ: nhóm các mẫu vượt `threshold` cách nhau hơn `minGap` mẫu; mỗi nhóm lấy mẫu vượt đầu tiên.
private func clickOnsets(_ x: [Float], threshold: Float, minGap: Int) -> [Int] {
    var result: [Int] = []
    var last = -minGap - 1
    for i in 0..<x.count where abs(x[i]) > threshold {
        if i - last > minGap { result.append(i) }
        last = i
    }
    return result
}

/// Bộ lọc highpass Biquad cho mảng (dùng trong test).
private func highpassed(_ x: [Float], hz: Float, sr: Double = fs) -> [Float] {
    var f = Biquad()
    f.setHighpass(hz, q: 0.707, sampleRate: sr)
    return x.map { f.process($0) }
}

private func bandFraction(_ x: [Float], _ lo: Float, _ hi: Float, _ sr: Double = fs) -> Float {
    SignalStats.bandEnergyFraction(x, sampleRate: sr, lowHz: lo, highHz: hi)
}

/// Mức (dB) của vạch cao nhất trong cửa sổ quanh `hz` trừ trung vị của vùng lân cận [0,7·hz; 1,4·hz].
private func lineProminenceDb(_ db: [Float], binHz: Double, hz: Double) -> (peakHz: Double, prominence: Float) {
    let lo = max(1, Int(((hz - 0.02 * hz) / binHz).rounded(.down)) - 1)
    let hi = min(db.count - 2, Int(((hz + 0.02 * hz) / binHz).rounded(.up)) + 1)
    var best = lo
    for k in lo...hi where db[k] > db[best] { best = k }
    let nlo = max(1, Int(0.7 * hz / binHz)), nhi = min(db.count - 1, Int(1.4 * hz / binHz))
    let neighborhood = Array(db[nlo...nhi]).sorted()
    let median = neighborhood[neighborhood.count / 2]
    return (Double(best) * binHz, db[best] - median)
}

// MARK: - Suite

@Suite struct LifeEngineTests {

    // MARK: Chung cho 29 âm (mỗi âm một test con để chạy song song)

    /// Độ to theo kiểu đo ở 04b: RMS toàn phần 60 s, RMS có cổng 120 s (owl 240 s), đỉnh −3 dBFS cho đồng hồ và gõ phím.
    @Test(arguments: soundIDs) func testLoudnessMatchesTarget(id: String) {
        switch meterOf(id) {
        case .full:
            let (l, r) = renderSound(id, seconds: dur(60))
            let level = fullRmsDb(l, r)
            #expect(abs(level + 20) <= 1.5, "\(id): RMS toàn phần \(level) dBFS, cần −20 ± 1,5")
        case .gated:
            let (l, r) = renderSound(id, seconds: id == "owl" ? 240 : 120)
            let level = gatedRmsDb(l, r)
            #expect(abs(level + 20) <= 1.5, "\(id): RMS có cổng \(level) dBFS, cần −20 ± 1,5")
        case .peak:
            for k in 0..<(isDebugBuild ? 1 : 3) {
                let (l, r) = renderSound(id, seconds: 120, seedIndex: k)
                let level = peakDb(peakOf(l, r))
                #expect(abs(level + 3) <= 1, "\(id) seed \(k): đỉnh \(level) dBFS, cần −3 ± 1")
            }
        }
    }

    /// Đỉnh không quá −1 dBFS (0,891) qua 3 seed × 120 giây (Debug: 1 seed × 40 giây); không NaN/vô cực; không lệch DC.
    @Test(arguments: soundIDs) func testPeakNeverExceedsMinusOneDbAndSamplesAreFinite(id: String) {
        let seconds: Double = isDebugBuild ? 40 : 120
        for k in 0..<(isDebugBuild ? 1 : 3) {
            let (l, r) = renderSound(id, seconds: seconds, seedIndex: k)
            let peak = peakOf(l, r)
            #expect(peak <= 0.891 + 1e-6, "\(id) seed \(k): đỉnh \(peak)")
            let finite = !l.contains { !$0.isFinite } && !r.contains { !$0.isFinite }
            #expect(finite, "\(id) seed \(k): có NaN hoặc vô cực")
            #expect(abs(SignalStats.dcOffset(l)) < 0.01 && abs(SignalStats.dcOffset(r)) < 0.01, "\(id) seed \(k): lệch DC")
        }
    }

    /// Xác định theo seed (có reset giữa hai lần), khác seed thì khác, và không phụ thuộc cỡ khối.
    @Test(arguments: soundIDs) func testDeterministicPerSeedAndIndependentOfBlockSize(id: String) {
        let seconds = isDebugBuild ? 4.0 : 6.0
        let generator = makeGenerator(id)
        let first = RenderHarness.render(generator, sampleRate: fs, seconds: seconds, blockSize: 512)
        generator.reset()
        let second = RenderHarness.render(generator, sampleRate: fs, seconds: seconds, blockSize: 512)
        #expect(first.left == second.left && first.right == second.right, "\(id): reset() không đưa về trạng thái đầu")

        let other = renderSound(id, seconds: seconds, seedIndex: 1)
        var maxDiff: Float = 0
        for i in 0..<first.left.count { maxDiff = max(maxDiff, abs(first.left[i] - other.left[i])) }
        #expect(maxDiff > 0.01, "\(id): hai seed cho cùng một âm (sai khác lớn nhất \(maxDiff))")

        for block in [64, 4096] {
            let b = renderSound(id, seconds: seconds, blockSize: block)
            var d: Float = 0
            for i in 0..<first.left.count { d = max(d, abs(first.left[i] - b.left[i]), abs(first.right[i] - b.right[i])) }
            #expect(d < 1e-6, "\(id): khối \(block) khác khối 512 (\(d))")
        }
    }

    /// Không lặp vòng: tương quan chéo chuẩn hóa lớn nhất giữa đoạn dò giây 1–10 và giây 11–40 dưới 0,98.
    @Test(arguments: soundIDs) func testNoLiteralLoopRepeat(id: String) {
        let (l, _) = renderSound(id, seconds: 42)
        let r = literalRepeatMax(l)
        #expect(r < 0.98, "\(id): literalRepeatMax \(r)")
    }

    /// 44,1 kHz cho độ to lệch không quá 1,5 dB so với 48 kHz.
    @Test(arguments: soundIDs) func testLoudnessAt44100MatchesAt48000(id: String) {
        let meter = meterOf(id)
        let seconds = isDebugBuild ? 20.0 : 60.0
        let a = renderSound(id, seconds: seconds)
        let b = renderSound(id, seconds: seconds, sampleRate: 44_100)
        func level(_ x: (left: [Float], right: [Float]), _ sr: Double) -> Float {
            switch meter {
            case .full: return fullRmsDb(x.left, x.right, sr)
            case .gated: return gatedRmsDb(x.left, x.right, sr)
            case .peak: return peakDb(peakOf(x.left, x.right))
            }
        }
        let la = level(a, fs), lb = level(b, 44_100)
        let tolerance: Float = meter == .peak ? 2.0 : 1.5      // đỉnh đo trên ít sự kiện hơn nên rộng hơn một chút
        #expect(abs(la - lb) <= tolerance, "\(id): 48 kHz \(la) dB, 44,1 kHz \(lb) dB")
    }

    /// Tham số ở hai đầu phạm vi catalog, khóa lạ và giá trị NaN không làm hỏng âm: mọi mẫu hữu hạn, đỉnh ≤ 0,891, ở 22,05; 44,1; 96 kHz.
    @Test(arguments: soundIDs) func testExtremeParametersStayFinite(id: String) {
        let engines = LifeCatalog.json["engines"] as! [String: [String: Any]]
        let info = LifeCatalog.sound(id)
        let specs = engines[info.kind.rawValue]!["params"] as! [String: [String: Any]]
        for corner in ["min", "max"] {
            for rate in [22_050.0, 44_100.0, 96_000.0] {
                let generator = makeGenerator(id, sampleRate: rate)
                for (key, spec) in specs { generator.setParameter(key, value: (spec[corner] as! NSNumber).floatValue) }
                generator.setParameter("không-có-khóa-này", value: 3)
                generator.setParameter(specs.keys.first ?? "x", value: .nan)
                let (l, r) = RenderHarness.render(generator, sampleRate: rate, seconds: isDebugBuild ? 3 : 5, blockSize: 197)
                let finite = !l.contains { !$0.isFinite } && !r.contains { !$0.isFinite }
                #expect(finite, "\(id) \(corner) @\(rate): có NaN hoặc vô cực")
                #expect(peakOf(l, r) <= 0.891 + 1e-6, "\(id) \(corner) @\(rate): đỉnh \(peakOf(l, r))")
            }
        }
    }

    // MARK: MotorEngine (10 âm)

    /// Dải (lo, hi) của từng variant ở tham số catalog: highpass và lowpass của bảng 6.5.
    private static let motorBands: [(id: String, lo: Float, hi: Float)] = [
        ("fan", 180, 5500), ("ceiling_fan", 120, 2720), ("ac", 150, 3500), ("fridge", 60, 1500),
        ("vacuum", 300, 8100), ("hair_dryer", 400, 7100), ("washer", 200, 1200), ("airplane", 300, 3000),
        ("car_ride", 200, 1500), ("spaceship", 20, 2500),
    ]

    @Test func testMotorEnergyStaysInItsVariantBand() {
        for band in Self.motorBands where isActive(band.id) {
            let (l, r) = renderSound(band.id, seconds: dur(60))
            let fraction = bandFraction(tail(mid(l, r), skipping: 3), band.lo / 2, band.hi * 1.5)
            #expect(fraction >= 0.7, "\(band.id): chỉ \(fraction) năng lượng trong [\(band.lo / 2), \(band.hi * 1.5)] Hz")
        }
    }

    /// fridge, ac, car, airplane, spaceship: có vạch ù ở f_hum hoặc 2·f_hum, cao hơn vùng lân cận ≥ 10 dB.
    @Test func testMotorHumLineStandsOutOfTheNoise() {
        let hums: [(id: String, hz: Double)] = [("fridge", 50), ("ac", 50), ("car_ride", 40),
                                                ("airplane", 121.2), ("spaceship", 55)]
        for item in hums where isActive(item.id) {
            let (l, r) = renderSound(item.id, seconds: dur(60))
            let x = tail(mid(l, r), skipping: 3)
            let db = SpectrumAnalyzer.averageMagnitudesDb(x, sampleRate: fs, fftSize: 16_384)
            let binHz = fs / 16_384
            let a = lineProminenceDb(db, binHz: binHz, hz: item.hz)
            let b = lineProminenceDb(db, binHz: binHz, hz: 2 * item.hz)
            let best = max(a.prominence, b.prominence)
            #expect(best >= 10, "\(item.id): vạch ù chỉ nổi \(best) dB (f \(a.prominence), 2f \(b.prominence))")
        }
    }

    @Test func testVacuumTurbineWhineSitsBetween900And1600Hz() {
        guard isActive("vacuum") else { return }
        let (l, r) = renderSound("vacuum", seconds: dur(60))
        let db = SpectrumAnalyzer.averageMagnitudesDb(tail(mid(l, r), skipping: 3), sampleRate: fs, fftSize: 16_384)
        let binHz = fs / 16_384
        var best = Int(100 / binHz)
        for k in best..<db.count where db[k] > db[best] { best = k }
        let hz = Double(best) * binHz
        #expect(hz >= 900 && hz <= 1600, "vacuum: đỉnh phổ ở \(hz) Hz")
    }

    @Test func testSpaceshipHasNoHarshHighs() {
        guard isActive("spaceship") else { return }
        let (l, r) = renderSound("spaceship", seconds: dur(60))
        let above = bandFraction(tail(mid(l, r), skipping: 3), 3000, 20_000)
        #expect(above < 0.05, "spaceship: \(above) năng lượng trên 3 kHz")
    }

    /// Quạt trần: "vù" theo cánh ở 2,0 + 1,5·s Hz = 2,6 Hz (s = 0,4).
    @Test func testCeilingFanPulsesAtBladeRate() {
        guard isActive("ceiling_fan") else { return }
        let (l, r) = renderSound("ceiling_fan", seconds: 90)
        let hz = envelopePeakHz(tail(mid(l, r), skipping: 3), fs, windowMs: 20, lo: 0.5, hi: 8)
        #expect(abs(hz - 2.6) <= 0.2, "ceiling_fan: nhịp vù \(hz) Hz, cần 2,6 ± 0,2")
    }

    /// Máy giặt: sóng sánh ở 0,5 + 0,5·s = 0,75 Hz và ít nhất 2 quãng dừng (sụt > 6 dB, dài ≥ 0,8 s) trong 60 giây.
    @Test func testWasherSloshesAtItsRateAndStopsToReverse() {
        guard isActive("washer") else { return }
        let (l, r) = renderSound("washer", seconds: 63)
        let x = tail(mid(l, r), skipping: 3)
        let hz = envelopePeakHz(x, fs, windowMs: 20, lo: 0.3, hi: 3)
        #expect(abs(hz - 0.75) <= 0.1, "washer: sóng sánh \(hz) Hz, cần 0,75 ± 0,1")
        let env = SignalStats.envelopeDb(x, sampleRate: fs, windowMs: 100)
        let median = env.sorted()[env.count / 2]
        var stops = 0, run = 0
        for value in env + [median] {
            if value < median - 6 { run += 1 } else {
                if run >= 8 { stops += 1 }
                run = 0
            }
        }
        #expect(stops >= 2, "washer: chỉ \(stops) quãng dừng")
    }

    /// Không đều như máy: tự tương quan bao hình 100 ms ở độ trễ 3–30 giây dưới 0,5 (quạt, máy lạnh, máy bay, phi thuyền).
    @Test func testMotorLoudnessDoesNotRepeatLikeAMachine() {
        for id in ["fan", "ac", "airplane", "spaceship"] where isActive(id) {
            let (l, r) = renderSound(id, seconds: 120)
            let env = SignalStats.envelopeDb(tail(mid(l, r), skipping: 3), sampleRate: fs, windowMs: 100)
            let corr = envelopeAutocorrMax(env, lagFrom: 30, lagTo: 300)
            #expect(corr < 0.5, "\(id): tự tương quan bao hình \(corr)")
        }
    }

    /// speed 0,5 → 0,9 và humHz 50 → 60 tại giây 10: không có bước nhảy mẫu thêm.
    @Test func testMotorParameterChangesDoNotClick() {
        for band in Self.motorBands where isActive(band.id) {
            let out = renderWithChange(band.id, seconds: 14, changeAt: 10, changes: ["speed": 0.9, "humHz": 60])
            let jump = extraJump(out.left, out.right, at: out.changeSample)
            #expect(jump <= 0.05, "\(band.id): bước nhảy thêm \(jump)")
        }
    }

    // MARK: ShushEngine

    @Test func testShushEnergyIsHissBetween1800And7000Hz() {
        guard isActive("shush") else { return }
        let (l, r) = renderSound("shush", seconds: 60)
        let fraction = bandFraction(tail(mid(l, r), skipping: 3), 1800, 7000)
        #expect(fraction >= 0.85, "shush: chỉ \(fraction) năng lượng trong 1,8–7 kHz")
    }

    /// Nhịp: tự tương quan bao hình 50 ms có đỉnh tại T ± 10% (rate 0,7 → 1,43 s; rate 1,2 → 0,83 s).
    @Test func testShushRepeatsAtItsCycle() {
        guard isActive("shush") else { return }
        for rate: Float in [0.7, 1.2] {
            let (l, r) = renderSound("shush", seconds: 90, overrides: ["rate": rate])
            let env = SignalStats.envelopeDb(tail(mid(l, r), skipping: 3), sampleRate: fs, windowMs: 50)
            let period = 1 / Double(rate)
            let lo = Int(0.5 * period / 0.05), hi = Int(1.6 * period / 0.05)
            var best = lo
            var bestValue: Float = -1
            for lag in lo...hi {
                let value = envelopeAutocorrMax(env, lagFrom: lag, lagTo: lag, detrend: 0)
                if value > bestValue { bestValue = value; best = lag }
            }
            let found = Double(best) * 0.05
            #expect(abs(found - period) <= 0.1 * period, "shush rate \(rate): chu kỳ \(found) s, cần \(period) ± 10%")
        }
    }

    /// Có quãng nghỉ: 20–40% khối 50 ms thấp hơn mức trung bình 15 dB.
    @Test func testShushHasBreathingPauses() {
        guard isActive("shush") else { return }
        let (l, r) = renderSound("shush", seconds: 63)
        let x = tail(mid(l, r), skipping: 3)
        let env = SignalStats.envelopeDb(x, sampleRate: fs, windowMs: 50)
        let mean = Float(10 * log10(x.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(x.count)))
        let quiet = Float(env.filter { $0 < mean - 15 }.count) / Float(env.count)
        #expect(quiet >= 0.2 && quiet <= 0.4, "shush: \(quiet) khối nghỉ, cần 20–40%")
    }

    @Test func testShushRateChangeDoesNotClick() {
        guard isActive("shush") else { return }
        let out = renderWithChange("shush", seconds: 14, changeAt: 10, changes: ["rate": 1.2])
        let jump = extraJump(out.left, out.right, at: out.changeSample)
        #expect(jump <= 0.05, "shush: bước nhảy thêm \(jump)")
    }

    // MARK: PurrEngine

    @Test func testPurrEnergyStaysBelow600Hz() {
        guard isActive("cat_purr") else { return }
        let (l, r) = renderSound("cat_purr", seconds: 60)
        let fraction = bandFraction(tail(mid(l, r), skipping: 3), 20, 600)
        #expect(fraction >= 0.85, "cat_purr: chỉ \(fraction) năng lượng trong 20–600 Hz")
    }

    /// Nhịp gừ: phổ bao hình 2 ms có đỉnh tại rateHz ± 1.
    @Test func testPurrPulsesAtItsRate() {
        guard isActive("cat_purr") else { return }
        for rate: Float in [25, 30] {
            let (l, r) = renderSound("cat_purr", seconds: 60, overrides: ["rateHz": rate])
            let hz = envelopePeakHz(tail(mid(l, r), skipping: 3), fs, windowMs: 2, lo: 15, hi: 40, fftSize: 4096)
            #expect(abs(hz - Double(rate)) <= 1, "cat_purr rateHz \(rate): đỉnh nhịp gừ \(hz) Hz")
        }
    }

    /// Nhịp thở: tự tương quan bao hình 200 ms có đỉnh trong trễ 2,6–4,2 giây.
    @Test func testPurrBreathesEveryThreeToFourSeconds() {
        guard isActive("cat_purr") else { return }
        let (l, r) = renderSound("cat_purr", seconds: 183)
        let env = SignalStats.envelopeDb(tail(mid(l, r), skipping: 3), sampleRate: fs, windowMs: 200)
        let peak = autocorrPeakLag(env, from: 8, to: 30)
        let seconds = Double(peak.lag) * 0.2
        #expect(seconds >= 2.6 && seconds <= 4.2, "cat_purr: nhịp thở \(seconds) s (r \(peak.value))")
    }

    @Test func testPurrRateChangeDoesNotClick() {
        guard isActive("cat_purr") else { return }
        let out = renderWithChange("cat_purr", seconds: 14, changeAt: 10, changes: ["rateHz": 30])
        let jump = extraJump(out.left, out.right, at: out.changeSample)
        #expect(jump <= 0.05, "cat_purr: bước nhảy thêm \(jump)")
    }

    // MARK: HeartbeatEngine

    /// Thời điểm (giây) của S1 và S2 mỗi nhịp: đỉnh của bao hình |x| làm mượt 15 ms (cao hơn nửa phân vị 99), cách nhau ≥ 100 ms;
    /// hai đỉnh liền nhau cách dưới 0,45·T là cặp S1–S2.
    private func beatOnsets(_ x: [Float], period: Double) -> (s1: [Double], s2: [Double]) {
        let w = Int(0.015 * fs)
        var smooth = [Float](repeating: 0, count: x.count)
        var running: Float = 0
        for i in 0..<x.count {
            running += abs(x[i])
            if i >= w { running -= abs(x[i - w]) }
            smooth[i] = running / Float(w)
        }
        let step = Int(0.005 * fs)
        let sampled = stride(from: 0, to: smooth.count, by: step).map { smooth[$0] }
        let threshold = 0.5 * sampled.sorted()[Int(Double(sampled.count) * 0.99)]
        var peaks: [(time: Double, value: Float)] = []
        let spacing = 20                                              // 100 ms
        var i = 1
        while i < sampled.count - 1 {
            if sampled[i] > threshold && sampled[i] >= sampled[i - 1] && sampled[i] >= sampled[i + 1] {
                if let last = peaks.last, Double(i) * 0.005 - last.time < Double(spacing) * 0.005 {
                    if sampled[i] > last.value { peaks[peaks.count - 1] = (Double(i) * 0.005, sampled[i]) }
                } else {
                    peaks.append((Double(i) * 0.005, sampled[i]))
                }
            }
            i += 1
        }
        var s1: [Double] = [], s2: [Double] = []
        var k = 0
        while k < peaks.count {
            if k + 1 < peaks.count, peaks[k + 1].time - peaks[k].time < 0.45 * period {
                s1.append(peaks[k].time)
                s2.append(peaks[k + 1].time)
                k += 2
            } else {
                k += 1
            }
        }
        return (s1, s2)
    }

    @Test func testHeartbeatKeepsItsBpmWithNaturalStretch() {
        for (id, bpm) in [("heartbeat", 60.0), ("womb", 72.0)] where isActive(id) {
            let (l, r) = renderSound(id, seconds: 123)
            let period = 60 / bpm
            let s1 = beatOnsets(tail(mid(l, r), skipping: 3), period: period).s1
            #expect(s1.count > 80, "\(id): chỉ thấy \(s1.count) nhịp")
            let intervals = zip(s1.dropFirst(), s1).map { $0 - $1 }
            let mean = intervals.reduce(0, +) / Double(intervals.count)
            #expect(abs(mean - period) <= 0.01 * period, "\(id): khoảng nhịp trung bình \(mean) s, cần \(period) ± 1%")
            let variance = intervals.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(intervals.count)
            let ratio = variance.squareRoot() / period
            #expect(ratio >= 0.004 && ratio <= 0.03, "\(id): độ co giãn \(ratio * 100)% của T, cần 0,4–3%")
        }
    }

    @Test func testHeartbeatSecondSoundSitsAtThirtyPercentOfThePeriod() {
        guard isActive("heartbeat") else { return }
        for bpm: Float in [60, 100] {
            let (l, r) = renderSound("heartbeat", seconds: 63, overrides: ["bpm": bpm])
            let period = Double(60 / bpm)
            let beats = beatOnsets(tail(mid(l, r), skipping: 3), period: period)
            var offsets: [Double] = []
            for (a, b) in zip(beats.s1, beats.s2) where b > a { offsets.append(b - a) }
            #expect(offsets.count > 20, "heartbeat bpm \(bpm): chỉ ghép được \(offsets.count) cặp S1–S2")
            let mean = offsets.reduce(0, +) / Double(max(offsets.count, 1))
            let expected = min(max(0.3 * period, 0.15), 0.33)
            #expect(abs(mean - expected) <= 0.1 * expected + 0.005, "heartbeat bpm \(bpm): S2 sau S1 \(mean) s, cần \(expected) ± 10%")
        }
    }

    /// calm nghe được trên loa điện thoại: ≥ 60% năng lượng dưới 250 Hz và ≥ 15% trong 120–400 Hz; womb trầm: ≥ 85% dưới 500 Hz.
    @Test func testHeartbeatSpectrumFitsPhoneSpeakerAndWomb() {
        if isActive("heartbeat") {
            let (l, r) = renderSound("heartbeat", seconds: 60)
            let x = tail(mid(l, r), skipping: 3)
            let low = bandFraction(x, 20, 250), body = bandFraction(x, 120, 400)
            #expect(low >= 0.6, "heartbeat: \(low) năng lượng dưới 250 Hz")
            #expect(body >= 0.15, "heartbeat: \(body) năng lượng trong 120–400 Hz")
        }
        if isActive("womb") {
            let (l, r) = renderSound("womb", seconds: 60)
            let low = bandFraction(tail(mid(l, r), skipping: 3), 20, 500)
            #expect(low >= 0.85, "womb: \(low) năng lượng dưới 500 Hz")
        }
    }

    /// bpm 60 → 100 tại giây 10: chu kỳ hội tụ trong 4 nhịp, không bước nhảy.
    @Test func testHeartbeatBpmChangeConvergesWithinFourBeats() {
        guard isActive("heartbeat") else { return }
        let out = renderWithChange("heartbeat", seconds: 40, changeAt: 10, changes: ["bpm": 100])
        let jump = extraJump(out.left, out.right, at: out.changeSample)
        #expect(jump <= 0.05, "heartbeat: bước nhảy thêm \(jump)")
        let s1 = beatOnsets(tail(mid(out.left, out.right), skipping: 3), period: 0.7).s1.map { $0 + 3 }
        let after = s1.filter { $0 > 10.2 }
        #expect(after.count > 10)
        let intervals = zip(after.dropFirst(), after).map { $0 - $1 }
        // tính từ nhịp đầu sau khi đổi: khoảng thứ 5 trở đi phải ở 0,6 s ± 5%
        for (i, v) in intervals.enumerated() where i >= 4 {
            #expect(abs(v - 0.6) <= 0.05 * 0.6 + 0.02, "heartbeat: khoảng nhịp thứ \(i) sau khi đổi là \(v) s")
        }
    }

    // MARK: TicksEngine

    /// Mẫu đầu tiên vượt ngưỡng của từng tiếng (tích/tắc).
    private func clockStrikes(_ x: [Float]) -> [Int] {
        clickOnsets(x, threshold: 0.05, minGap: Int(0.3 * fs))
    }

    @Test func testClockKeepsPerfectTime() {
        guard isActive("clock") else { return }
        let (l, r) = renderSound("clock", seconds: 123)
        let x = zip(l, r).map { max(abs($0), abs($1)) }
        let strikes = clockStrikes(x)
        #expect(strikes.count >= 118, "clock: \(strikes.count) tiếng trong 123 giây")
        let interval = fs                              // 60 bpm
        let mean = Double(strikes.last! - strikes.first!) / Double(strikes.count - 1)
        #expect(abs(mean - interval) <= 0.1e-3 * fs, "clock: khoảng nhịp trung bình \(mean / fs) s")
        var worst = 0.0
        for (k, n) in strikes.enumerated() { worst = max(worst, abs(Double(n - strikes[0]) - Double(k) * interval)) }
        #expect(worst <= 1 + 0.2e-3 * fs, "clock: lệch lưới tối đa \(worst) mẫu")
    }

    @Test func testClockTickIsBrighterThanTock() {
        guard isActive("clock") else { return }
        let (l, r) = renderSound("clock", seconds: 63)
        let x = mid(l, r)
        let strikes = clockStrikes(x.map { abs($0) * 2 })
        var even: [Float] = [], odd: [Float] = []
        for (k, n) in strikes.enumerated() where n + 1440 < x.count && k > 2 {
            let c = SpectrumAnalyzer.centroidHz(Array(x[n..<(n + 1440)]), sampleRate: fs)
            if k % 2 == 0 { even.append(c) } else { odd.append(c) }
        }
        let a = even.reduce(0, +) / Float(even.count), b = odd.reduce(0, +) / Float(odd.count)
        #expect(abs(a - b) / max(a, b) >= 0.1, "clock: trọng tâm phổ \(a) Hz và \(b) Hz")
    }

    @Test func testClockTicksAreNeverIdentical() {
        guard isActive("clock") else { return }
        let (l, r) = renderSound("clock", seconds: 63)
        let x = mid(l, r)
        let strikes = clockStrikes(x.map { abs($0) * 2 }).filter { $0 > 960 && $0 + 960 < x.count }
        var worst: Float = 0
        for k in 2..<strikes.count {
            let a = Array(x[(strikes[k - 2] - 48)..<(strikes[k - 2] + 912)])
            let b = Array(x[(strikes[k] - 48)..<(strikes[k] + 912)])
            worst = max(worst, SignalStats.maxNormalizedCrossCorrelation(a, b, maxLag: 12))
        }
        #expect(worst < 0.95, "clock: hai tiếng tích liên tiếp tương quan \(worst)")
    }

    /// bpm 60 → 90 tại giây 10: các khoảng sau đó bằng 0,6667 giây ± 1 mẫu (trung bình).
    @Test func testClockBpmChangeTakesEffectFromTheNextBeat() {
        guard isActive("clock") else { return }
        let out = renderWithChange("clock", seconds: 70, changeAt: 10, changes: ["bpm": 90])
        let x = zip(out.left, out.right).map { max(abs($0), abs($1)) }
        let strikes = clockStrikes(x).filter { Double($0) > 11.5 * fs }
        let mean = Double(strikes.last! - strikes.first!) / Double(strikes.count - 1)
        #expect(abs(mean - fs * 2 / 3) <= 1.0, "clock: khoảng nhịp sau khi đổi \(mean) mẫu, cần \(fs * 2 / 3)")
        let jump = extraJump(out.left, out.right, at: out.changeSample)
        #expect(jump <= 0.05, "clock: bước nhảy thêm \(jump)")
    }

    // MARK: TrainEngine

    @Test func testTrainIsMostlyLowRumbleWithNoHorn() {
        guard isActive("train") else { return }
        let (l, r) = renderSound("train", seconds: 63)
        let x = tail(mid(l, r), skipping: 3)
        let low = bandFraction(x, 20, 500)
        #expect(low >= 0.6, "train: \(low) năng lượng dưới 500 Hz")
        let run = SignalStats.narrowPeakRun(x, sampleRate: fs, lowHz: 300, highHz: 3000)
        #expect(run < 0.5, "train: vạch hẹp kéo dài \(run) s (nghe như còi)")
    }

    /// Chu kỳ khớp ray T_r = 25 / (v/3,6): tốc độ 0,5 → 1,5 s; 0,9 → 1,07 s (± 3%).
    @Test func testTrainJointCadenceFollowsSpeed() {
        guard isActive("train") else { return }
        for speed: Float in [0.5, 0.9] {
            let v = Double(30 + 60 * speed) / 3.6
            let expected = 25 / v
            let (l, r) = renderSound("train", seconds: 130, overrides: ["speed": speed])
            let found = jointPeriod(tail(mid(l, r), skipping: 10), expected: expected)
            #expect(abs(found - expected) <= 0.03 * expected, "train speed \(speed): chu kỳ khớp \(found) s, cần \(expected)")
        }
    }

    /// speed 0,5 → 0,9: không bước nhảy; chu kỳ khớp đạt giá trị mới trong 5 giây sau khi tốc độ làm mượt đã tới (giây 20 trở đi).
    @Test func testTrainSpeedChangeIsSmoothAndReachesNewCadence() {
        guard isActive("train") else { return }
        let out = renderWithChange("train", seconds: 100, changeAt: 10, changes: ["speed": 0.9])
        let jump = extraJump(out.left, out.right, at: out.changeSample)
        #expect(jump <= 0.05, "train: bước nhảy thêm \(jump)")
        let v = 84.0 / 3.6
        let x = Array(mid(out.left, out.right).dropFirst(Int(20 * fs)))
        let found = jointPeriod(x, expected: 25 / v)
        #expect(abs(found - 25 / v) <= 0.05 * 25 / v, "train: chu kỳ khớp sau khi đổi \(found) s, cần \(25 / v)")
    }

    // MARK: CityEngine

    @Test func testCityEnergyIsMostlyBelow2kHzAndHasNoHorn() {
        for id in ["city_distant", "highway"] where isActive(id) {
            let (l, r) = renderSound(id, seconds: 63)
            let x = tail(mid(l, r), skipping: 3)
            let low = bandFraction(x, 20, 2000)
            #expect(low >= 0.75, "\(id): \(low) năng lượng dưới 2 kHz")
            let run = SignalStats.narrowPeakRun(x, sampleRate: fs, lowHz: 300, highHz: 3000)
            #expect(run < 0.5, "\(id): vạch hẹp kéo dài \(run) s (nghe như còi)")
        }
    }

    /// Mật độ xe mỗi phút bằng λ·60 ± 30% (đo trung bình trên 10 phút để giảm dao động Poisson).
    @Test func testCityVehicleDensityMatchesTraffic() {
        for (id, lambda) in [("city_distant", Double(0.05 + 0.5 * 0.4)), ("highway", Double(0.3 + 1.5 * 0.8))] where isActive(id) {
            let generator = makeGenerator(id) as! CityEngine
            _ = RenderHarness.render(generator, sampleRate: fs, seconds: dur(600))
            let perMinute = Double(generator.debugVehicleCount) / (dur(600) / 60)
            #expect(abs(perMinute - lambda * 60) <= 0.3 * lambda * 60, "\(id): \(perMinute) xe/phút, cần \(lambda * 60) ± 30%")
        }
    }

    /// Xe chạy ngang: traffic 0 (λ 0,05/s), mỗi xe đứng riêng; cân bằng (L−R)/(L+R) ở 1/3 đầu và 1/3 cuối trái dấu theo hướng.
    @Test func testCityVehiclesDriveAcrossTheStereoField() {
        guard isActive("city_distant") else { return }
        let generator = makeGenerator("city_distant", overrides: ["traffic": 0]) as! CityEngine
        let (l, r) = RenderHarness.render(generator, sampleRate: fs, seconds: 600)
        let hl = highpassed(l, hz: 500), hr = highpassed(r, hz: 500)
        let log = generator.debugVehicleLog
        var good = 0, total = 0
        for (k, v) in log.enumerated() {
            // chỉ xét xe đứng riêng: xe liền trước và liền sau cách xa
            let end = Int(v.start) + v.duration
            if k > 0 && Int(log[k - 1].start) + log[k - 1].duration + Int(fs) > Int(v.start) { continue }
            if k + 1 < log.count && Int(log[k + 1].start) < end + Int(fs) { continue }
            if end >= hl.count { continue }
            func balance(_ a: Int, _ b: Int) -> Float {
                var el: Float = 0, er: Float = 0
                for i in a..<b { el += hl[i] * hl[i]; er += hr[i] * hr[i] }
                return (el - er) / max(el + er, 1e-12)
            }
            let third = v.duration / 3
            let first = balance(Int(v.start), Int(v.start) + third)
            let last = balance(end - third, end)
            total += 1
            if first * last < 0 && (first > 0) == (v.dir > 0) { good += 1 }
        }
        #expect(total >= 10, "city: chỉ có \(total) xe đứng riêng")
        #expect(Double(good) >= 0.8 * Double(total), "city: \(good)/\(total) xe có cân bằng trái–phải đổi dấu đúng hướng")
    }

    @Test func testCityTrafficChangeDoesNotClick() {
        for id in ["city_distant", "highway"] where isActive(id) {
            let out = renderWithChange(id, seconds: 14, changeAt: 10, changes: ["traffic": 1])
            let jump = extraJump(out.left, out.right, at: out.changeSample)
            #expect(jump <= 0.05, "\(id): bước nhảy thêm \(jump)")
        }
    }

    // MARK: InsectsEngine

    /// Dế: ≥ 80% năng lượng trong [0,8·p, 1,25·p] và đỉnh phổ trong ±8% của p, ở p = 4600 và 3000.
    @Test func testCricketsStayAroundTheirPitch() {
        guard isActive("crickets") else { return }
        for pitch: Float in [4600, 3000] {
            let (l, r) = renderSound("crickets", seconds: 63, overrides: ["pitchHz": pitch])
            let x = tail(mid(l, r), skipping: 3)
            let fraction = bandFraction(x, 0.8 * pitch, 1.25 * pitch)
            #expect(fraction >= 0.8, "crickets \(pitch) Hz: \(fraction) năng lượng quanh cao độ")
            let hz = SpectrumAnalyzer.peakFrequencyHz(x, sampleRate: fs, nearHz: pitch, searchHz: 0.3 * pitch)
            #expect(abs(hz - pitch) <= 0.08 * pitch, "crickets \(pitch) Hz: đỉnh phổ \(hz) Hz")
        }
    }

    /// Ve: ≥ 70% năng lượng trong [0,6·p, 1,6·p]; có đợt (độ lệch chuẩn RMS từng giây ≥ 2 dB).
    @Test func testCicadasHaveBandAndSwells() {
        guard isActive("cicadas") else { return }
        let (l, r) = renderSound("cicadas", seconds: 63)
        let x = tail(mid(l, r), skipping: 3)
        let fraction = bandFraction(x, 0.6 * 6000, 1.6 * 6000)
        #expect(fraction >= 0.7, "cicadas: \(fraction) năng lượng trong 3,6–9,6 kHz")
        let perSecond = SignalStats.envelopeDb(x, sampleRate: fs, windowMs: 1000)
        let mean = perSecond.reduce(0, +) / Float(perSecond.count)
        let sd = (perSecond.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Float(perSecond.count)).squareRoot()
        #expect(sd >= 2, "cicadas: độ lệch chuẩn mức từng giây \(sd) dB")
    }

    /// Mật độ chirp: crickets density 0,5 (N = 7) trong 60 giây: [N·1,4·60·0,85, N·2,8·60].
    @Test func testCricketChirpDensityMatchesCrowdSize() {
        guard isActive("crickets") else { return }
        let generator = makeGenerator("crickets") as! InsectsEngine
        _ = RenderHarness.render(generator, sampleRate: fs, seconds: 60)
        let count = Double(generator.debugChirpCount)
        let n = 7.0
        #expect(count >= n * 1.4 * 60 * 0.85 && count <= n * 2.8 * 60, "crickets: \(count) chirp trong 60 giây")
    }

    /// night đủ lớp: có chập rè và ri ri quanh 0,7·p (p = 4000 → 2800 Hz).
    @Test func testNightInsectsHaveBurstsAndHiss() {
        guard isActive("night_insects") else { return }
        let generator = makeGenerator("night_insects") as! InsectsEngine
        let (l, r) = RenderHarness.render(generator, sampleRate: fs, seconds: 63)
        #expect(generator.debugBurstCount > 0, "night: không có chập rè")
        let hiss = bandFraction(tail(mid(l, r), skipping: 3), 2600, 3000)
        #expect(hiss > 0.02, "night: \(hiss) năng lượng quanh 0,7·p")
    }

    @Test func testInsectsParameterChangesDoNotClick() {
        for id in ["crickets", "cicadas", "night_insects"] where isActive(id) {
            let out = renderWithChange(id, seconds: 14, changeAt: 10, changes: ["pitchHz": 3000, "density": 1])
            let jump = extraJump(out.left, out.right, at: out.changeSample)
            #expect(jump <= 0.05, "\(id): bước nhảy thêm \(jump)")
        }
    }

    // MARK: FrogsEngine

    /// Trọng tâm phổ nằm trong [0,8·p, 3·p] (p = 420 và 250).
    @Test func testFrogsCentroidStaysNearTheirPitch() {
        guard isActive("frogs") else { return }
        for pitch: Float in [420, 250] {
            let (l, r) = renderSound("frogs", seconds: 123, overrides: ["pitchHz": pitch])
            let c = SpectrumAnalyzer.centroidHz(tail(mid(l, r), skipping: 3), sampleRate: fs)
            #expect(c >= 0.8 * pitch && c <= 3 * pitch, "frogs \(pitch) Hz: trọng tâm phổ \(c) Hz")
        }
    }

    /// Mật độ lượt: trong [0,6; 1,6] × N·120/(G + 1,2) và ≥ 30% lượt bắt đầu trong vòng 1 giây sau khi một lượt khác kết thúc.
    @Test func testFrogsCallAndAnswer() {
        guard isActive("frogs") else { return }
        let generator = makeGenerator("frogs") as! FrogsEngine
        _ = RenderHarness.render(generator, sampleRate: fs, seconds: 120)
        let n = 6.0, gap = 8 - 6.5 * 0.5
        let expected = n * 120 / (gap + 1.2)
        let count = Double(generator.debugBoutCount)
        #expect(count >= 0.6 * expected && count <= 1.6 * expected, "frogs: \(count) lượt, cần \(0.6 * expected)–\(1.6 * expected)")
        let bouts = generator.debugBoutLog.sorted { $0.start < $1.start }
        var answers = 0
        for (i, b) in bouts.enumerated() {
            for (j, other) in bouts.enumerated() where j != i {
                let gapSamples = Double(b.start - other.end)
                if gapSamples >= 0 && gapSamples <= fs { answers += 1; break }
            }
        }
        #expect(Double(answers) >= 0.3 * Double(bouts.count), "frogs: chỉ \(answers)/\(bouts.count) lượt là gọi đáp")
    }

    /// density 0,3: ít nhất 10% khối 100 ms dưới −45 dBFS (có khoảng lặng thật sự).
    @Test func testFrogsLeaveRealSilences() {
        guard isActive("frogs") else { return }
        let (l, r) = renderSound("frogs", seconds: 123, overrides: ["density": 0.3])
        let env = SignalStats.envelopeDb(tail(mid(l, r), skipping: 3), sampleRate: fs, windowMs: 100)
        let quiet = Float(env.filter { $0 < -45 }.count) / Float(env.count)
        #expect(quiet >= 0.1, "frogs: \(quiet) khối dưới −45 dBFS")
    }

    @Test func testFrogsParameterChangesDoNotClick() {
        guard isActive("frogs") else { return }
        let out = renderWithChange("frogs", seconds: 14, changeAt: 10, changes: ["pitchHz": 700])
        let jump = extraJump(out.left, out.right, at: out.changeSample)
        #expect(jump <= 0.05, "frogs: bước nhảy thêm \(jump)")
    }

    // MARK: TypingEngine

    /// Số phím mỗi phút (debugKeyCount): pace 0,5 trong 180–320; pace 1,0 gấp ≥ 1,4 lần.
    @Test func testTypingPaceControlsKeysPerMinute() {
        guard isActive("typing") else { return }
        func keysPerMinute(_ pace: Float) -> Double {
            let generator = makeGenerator("typing", overrides: ["pace": pace]) as! TypingEngine
            _ = RenderHarness.render(generator, sampleRate: fs, seconds: dur(600))
            return Double(generator.debugKeyCount) / (dur(600) / 60)
        }
        let slow = keysPerMinute(0.5), fast = keysPerMinute(1.0)
        #expect(slow >= 180 && slow <= 320, "typing: pace 0,5 gõ \(slow) phím/phút")
        #expect(fast >= 1.4 * slow, "typing: pace 1,0 gõ \(fast) phím/phút so với \(slow)")
    }

    private func typingHits(_ x: [Float]) -> [Int] {
        let peak = x.map { abs($0) }.max() ?? 0
        return clickOnsets(x, threshold: 0.12 * peak, minGap: Int(0.03 * fs))
    }

    /// Có nghỉ nghĩ: khoảng giữa hai tiếng gõ > 1,5 giây ít nhất một lần mỗi 30 giây.
    @Test func testTypingPausesToThink() {
        guard isActive("typing") else { return }
        let (l, r) = renderSound("typing", seconds: 123)
        let hits = typingHits(tail(mid(l, r), skipping: 3))
        var pauses = 0
        for (a, b) in zip(hits, hits.dropFirst()) where Double(b - a) > 1.5 * fs { pauses += 1 }
        #expect(pauses >= 4, "typing: chỉ \(pauses) lần nghỉ dài trong 120 giây")
    }

    @Test func testTypingEnergySitsBetween700And5000Hz() {
        guard isActive("typing") else { return }
        let (l, r) = renderSound("typing", seconds: 63)
        let fraction = bandFraction(tail(mid(l, r), skipping: 3), 700, 5000)
        #expect(fraction >= 0.6, "typing: \(fraction) năng lượng trong 700–5000 Hz")
    }

    /// Hai lần nhấn liên tiếp không giống hệt nhau (tương quan cửa sổ 15 ms dưới 0,95).
    @Test func testTypingKeystrokesAreNeverIdentical() {
        guard isActive("typing") else { return }
        let (l, r) = renderSound("typing", seconds: 123)
        let x = tail(mid(l, r), skipping: 3)
        let hits = typingHits(x)
        let window = Int(0.015 * fs)
        var worst: Float = 0
        var pairs = 0
        for (a, b) in zip(hits, hits.dropFirst()) where b - a > Int(0.06 * fs) && b + window < x.count {
            let u = Array(x[a..<(a + window)]), v = Array(x[b..<(b + window)])
            worst = max(worst, SignalStats.maxNormalizedCrossCorrelation(u, v, maxLag: 24))
            pairs += 1
        }
        #expect(pairs > 100, "typing: chỉ ghép được \(pairs) cặp phím")
        #expect(worst < 0.95, "typing: hai lần nhấn liên tiếp tương quan \(worst)")
    }

    @Test func testTypingPaceChangeDoesNotClick() {
        guard isActive("typing") else { return }
        let out = renderWithChange("typing", seconds: 14, changeAt: 10, changes: ["pace": 1])
        let jump = extraJump(out.left, out.right, at: out.changeSample)
        #expect(jump <= 0.05, "typing: bước nhảy thêm \(jump)")
    }

    // MARK: BirdsEngine

    /// Phổ: morning ≥ 75% trong 1,8–7 kHz; forest ≥ 60% trong 0,4–6 kHz và < 10% trên 7 kHz; owl ≥ 80% trong 300–1200 Hz.
    @Test func testBirdsKeepToTheirBands() {
        if isActive("birds_morning") {
            let (l, r) = renderSound("birds_morning", seconds: 123)
            let f = bandFraction(tail(mid(l, r), skipping: 3), 1800, 7000)
            #expect(f >= 0.75, "birds_morning: \(f) năng lượng trong 1,8–7 kHz")
        }
        if isActive("birds_forest") {
            let (l, r) = renderSound("birds_forest", seconds: 123)
            let x = tail(mid(l, r), skipping: 3)
            let f = bandFraction(x, 400, 6000), high = bandFraction(x, 7000, 20_000)
            #expect(f >= 0.6, "birds_forest: \(f) năng lượng trong 0,4–6 kHz")
            #expect(high < 0.1, "birds_forest: \(high) năng lượng trên 7 kHz")
        }
        if isActive("owl") {
            let (l, r) = renderSound("owl", seconds: 243)
            let f = bandFraction(tail(mid(l, r), skipping: 3), 300, 1200)
            #expect(f >= 0.8, "owl: \(f) năng lượng trong 300–1200 Hz")
        }
    }

    /// Chim morning có quét tần số: tần số đỉnh theo cửa sổ 20 ms (trên các khối hoạt động) lệch chuẩn ≥ 300 Hz.
    @Test func testMorningBirdsSweepInFrequency() {
        guard isActive("birds_morning") else { return }
        let (l, r) = renderSound("birds_morning", seconds: 63)
        let x = tail(mid(l, r), skipping: 3)
        let window = Int(0.02 * fs)
        let analyzer = SpectrumAnalyzer(fftSize: 1024)
        var peaks: [Float] = []
        var start = 0
        while start + 1024 <= x.count {
            let block = Array(x[start..<(start + 1024)])
            let rms = SignalStats.rmsDb(block)
            if rms > -40 {
                let db = block.withUnsafeBufferPointer { analyzer.magnitudesDb($0.baseAddress!) }
                var best = 10
                for k in 10..<db.count where db[k] > db[best] { best = k }
                peaks.append(Float(Double(best) * fs / 1024))
            }
            start += window
        }
        #expect(peaks.count > 100, "birds_morning: chỉ \(peaks.count) cửa sổ hoạt động")
        let mean = peaks.reduce(0, +) / Float(peaks.count)
        let sd = (peaks.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Float(peaks.count)).squareRoot()
        #expect(sd >= 300, "birds_morning: độ lệch chuẩn tần số đỉnh \(sd) Hz")
    }

    /// Mật độ câu: morning 50–160 mỗi phút, forest 8–30 mỗi phút, owl 5–15 lần kêu trong 240 giây; có biến tấu câu.
    @Test func testBirdPhraseDensityAndVariation() {
        for (id, seconds, lo, hi) in [("birds_morning", dur(300), 50.0, 160.0), ("birds_forest", dur(300), 8.0, 30.0)] where isActive(id) {
            let generator = makeGenerator(id) as! BirdsEngine
            _ = RenderHarness.render(generator, sampleRate: fs, seconds: seconds)
            let perMinute = Double(generator.debugPhraseCount) / (seconds / 60)
            #expect(perMinute >= lo && perMinute <= hi, "\(id): \(perMinute) câu mỗi phút, cần \(lo)–\(hi)")
            if id == "birds_morning" { #expect(generator.debugPhraseRegenCount > 0, "birds_morning: không có câu mới sau 300 giây") }
        }
        if isActive("owl") {
            let generator = makeGenerator("owl") as! BirdsEngine
            _ = RenderHarness.render(generator, sampleRate: fs, seconds: 240)
            #expect(generator.debugPhraseCount >= 5 && generator.debugPhraseCount <= 15, "owl: \(generator.debugPhraseCount) lần kêu trong 240 giây")
        }
    }

    /// Cú im giữa các lần kêu: khối 100 ms cách mọi tiếng cú quá 3 giây có RMS < −55 dBFS.
    @Test func testOwlIsSilentBetweenCalls() {
        guard isActive("owl") else { return }
        let generator = makeGenerator("owl") as! BirdsEngine
        let (l, r) = RenderHarness.render(generator, sampleRate: fs, seconds: 243)
        let calls = generator.debugPhraseLog
        let m = mid(l, r)
        let block = Int(0.1 * fs)
        var checked = 0
        var worst: Float = -200
        var worstAt = 0.0
        // một câu đang dở lúc kết thúc chưa được ghi vào nhật ký: bỏ qua phần cuối
        let usable = generator.debugPhraseCount > calls.count ? Int(Double(calls.last?.end ?? 0)) + Int(3 * fs) : m.count
        var b = Int(3 * fs)
        while b + block <= min(m.count, usable) {
            let center = b + block / 2
            let near = calls.contains { Int64(center) > $0.start - Int64(3 * fs) && Int64(center) < $0.end + Int64(3 * fs) }
            if !near {
                let level = SignalStats.rmsDb(Array(m[b..<(b + block)]))
                if level > worst { worst = level; worstAt = Double(b) / fs }
                checked += 1
            }
            b += block
        }
        #expect(checked > 100, "owl: chỉ có \(checked) khối yên lặng để đo")
        #expect(worst < -55, "owl: khối yên lặng ồn nhất \(worst) dBFS lúc \(worstAt) s (các lần kêu: \(calls.map { Double($0.start) / fs }))")
    }

    @Test func testBirdsParameterChangesDoNotClick() {
        for id in ["birds_morning", "birds_forest", "owl"] where isActive(id) {
            let out = renderWithChange(id, seconds: 14, changeAt: 10, changes: ["density": 1])
            let jump = extraJump(out.left, out.right, at: out.changeSample)
            #expect(jump <= 0.05, "\(id): bước nhảy thêm \(jump)")
        }
    }

    // MARK: BabbleEngine

    /// Phổ: cafe, crowd ≥ 70% trong 150–3500 Hz; library ≥ 60% trong 900–6000 Hz.
    @Test func testBabbleSpectrumByVariant() {
        for (id, lo, hi, need) in [("cafe", 150.0, 3500.0, 0.7), ("crowd", 150.0, 3500.0, 0.7), ("library", 900.0, 6000.0, 0.6)] where isActive(id) {
            let (l, r) = renderSound(id, seconds: 63)
            let f = bandFraction(tail(mid(l, r), skipping: 3), Float(lo), Float(hi))
            #expect(Double(f) >= need, "\(id): \(f) năng lượng trong \(lo)–\(hi) Hz")
        }
    }

    /// Nhịp âm tiết: cafe với 2 người, phổ bao hình 10 ms có đỉnh trong 2,5–7 Hz.
    @Test func testBabbleSyllableRateIsHumanLike() {
        guard isActive("cafe") else { return }
        let (l, r) = renderSound("cafe", seconds: 123, overrides: ["people": 2])
        let hz = envelopePeakHz(tail(mid(l, r), skipping: 3), fs, windowMs: 10, lo: 1.5, hi: 12, fftSize: 1024)
        #expect(hz >= 2.5 && hz <= 7, "cafe (2 người): nhịp âm tiết \(hz) Hz")
    }

    /// Đám đông dày: phổ bao hình không có đỉnh nổi (đỉnh cao hơn nền không quá 6 dB trong 1–12 Hz).
    @Test func testCrowdEnvelopeHasNoStandoutRhythm() {
        guard isActive("crowd") else { return }
        let (l, r) = renderSound("crowd", seconds: 123)
        let (binHz, db) = envelopeSpectrum(tail(mid(l, r), skipping: 3), fs, windowMs: 10, fftSize: 512)
        let k0 = Int((1 / binHz).rounded(.up)), k1 = Int((12 / binHz).rounded(.down))
        let band = Array(db[k0...k1])
        let median = band.sorted()[band.count / 2]
        let peak = band.max() ?? 0
        #expect(peak - median <= 6, "crowd: đỉnh phổ bao hình cao hơn nền \(peak - median) dB")
    }

    /// Ly tách (cafe): 6–25 tiếng mỗi phút.
    @Test func testCafeClinksCupsAtANaturalRate() {
        guard isActive("cafe") else { return }
        let generator = makeGenerator("cafe") as! BabbleEngine
        _ = RenderHarness.render(generator, sampleRate: fs, seconds: dur(600))
        let perMinute = Double(generator.debugClinkCount) / (dur(600) / 60)
        #expect(perMinute >= 6 && perMinute <= 25, "cafe: \(perMinute) tiếng ly tách mỗi phút")
    }

    /// Không có cao độ: không vạch hẹp kéo dài trong 80–400 Hz (không nghe ra giọng có cao độ).
    @Test func testBabbleHasNoPitchedLine() {
        for id in ["cafe", "library", "crowd"] where isActive(id) {
            let (l, r) = renderSound(id, seconds: 63)
            let run = SignalStats.narrowPeakRun(tail(mid(l, r), skipping: 3), sampleRate: fs, lowHz: 80, highHz: 400)
            #expect(run < 0.5, "\(id): vạch hẹp kéo dài \(run) s trong 80–400 Hz")
        }
    }

    /// people 12 → 30 tại giây 10: không bước nhảy.
    @Test func testBabblePeopleChangeDoesNotClick() {
        for id in ["cafe", "crowd", "library"] where isActive(id) {
            let out = renderWithChange(id, seconds: 14, changeAt: 10, changes: ["people": 30])
            let jump = extraJump(out.left, out.right, at: out.changeSample)
            #expect(jump <= 0.05, "\(id): bước nhảy thêm \(jump)")
        }
    }

    // MARK: Báo cáo

    @Test func testPrintLifeReport() {
        guard ProcessInfo.processInfo.environment["NOIZE_LIFE_REPORT"] == "1" else { return }
        var lines = ["id            full    gated   peak(dBFS)  render60s"]
        for (id, _) in activeSounds {
            let clock = ContinuousClock()
            var out: (left: [Float], right: [Float]) = ([], [])
            let t = clock.measure { out = renderSound(id, seconds: id == "owl" ? 240 : 60) }
            let comps = t.components
            let seconds = Double(comps.seconds) + Double(comps.attoseconds) / 1e18
            let full = fullRmsDb(out.left, out.right), gated = gatedRmsDb(out.left, out.right)
            let pk = peakDb(peakOf(out.left, out.right))
            lines.append(String(format: "%-13@ %7.2f %7.2f %7.2f %9.3f", id as NSString, full, gated, pk, seconds))
        }
        print(lines.joined(separator: "\n"))
    }

    // MARK: Nghe thử

    /// Xuất 30 giây mỗi âm vào build/auditions/<id>.wav (chạy khi NOIZE_AUDITIONS=1).
    @Test func testExportAuditions() throws {
        guard ProcessInfo.processInfo.environment["NOIZE_AUDITIONS"] == "1" else { return }
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let directory = root.appendingPathComponent("build/auditions")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for (id, _) in activeSounds {
            let (l, r) = renderSound(id, seconds: 30)
            try WavWriter.write(left: l, right: r, sampleRate: fs, to: directory.appendingPathComponent("\(id).wav"))
        }
    }
}

// MARK: - Benchmark

/// Thời gian CPU đã dùng của luồng hiện tại (không bị sai lệch khi máy đang bận build).
private func threadCPUSeconds() -> Double {
    var ts = timespec()
    clock_gettime(CLOCK_THREAD_CPUTIME_ID, &ts)
    return Double(ts.tv_sec) + Double(ts.tv_nsec) * 1e-9
}

extension LifeEngineTests {
    /// Hiệu năng: 60 giây stereo, 48 kHz, khối 512, tham số catalog; yêu cầu dưới 0,15 giây (Release, Mac Apple Silicon).
    @Suite(.serialized) struct Benchmarks {
        @Test(.enabled(if: !isDebugBuild)) func testBenchmarkRenderSixtySecondsUnderBudget() {
            let frames = 512
            let blocks = Int(60 * fs) / frames
            let left = UnsafeMutablePointer<Float>.allocate(capacity: frames)
            let right = UnsafeMutablePointer<Float>.allocate(capacity: frames)
            defer { left.deallocate(); right.deallocate() }
            var report = ["benchmark 60 s stereo @48 kHz (giây; đo bằng CPU của luồng test, tốt nhất trong 3 lần; trong ngoặc là đồng hồ tường):"]
            for (id, _) in activeSounds {
                var bestCPU = Double.infinity, bestWall = Double.infinity
                for _ in 0..<3 {
                    let generator = makeGenerator(id)
                    let clock = ContinuousClock()
                    let cpu0 = threadCPUSeconds()
                    let elapsed = clock.measure {
                        for _ in 0..<blocks { generator.render(left: left, right: right, frameCount: frames) }
                    }
                    let cpu = threadCPUSeconds() - cpu0
                    let c = elapsed.components
                    bestCPU = min(bestCPU, cpu)
                    bestWall = min(bestWall, Double(c.seconds) + Double(c.attoseconds) / 1e18)
                }
                report.append(String(format: "  %-14@ %.4f (%.4f)", id as NSString, bestCPU, bestWall))
                #expect(bestCPU < 0.15, "\(id): 60 giây render tốn \(bestCPU) giây CPU (cần < 0,15)")
            }
            print(report.joined(separator: "\n"))
        }
    }
}
