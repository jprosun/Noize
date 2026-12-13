import Foundation
@testable import NoizeCore

/// Thư mục tạm riêng cho mỗi test; tự xóa khi hết phạm vi gọi `withTempDirectory`.
func withTempDirectory<T>(_ body: (URL) throws -> T) throws -> T {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("noize-core-tests-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    return try body(dir)
}

func makeMix(title: String = "Đêm mưa", layers: Int = 3) -> MixState {
    var mix = MixState()
    mix.title = title
    let ids = ["rain_light", "brown", "thunder_far", "pink"]
    mix.layers = (0..<layers).map { LayerState(soundID: ids[$0 % ids.count], volume: 0.3 + Double($0) * 0.1, pan: Double($0) * 0.2 - 0.2, animate: 0.5) }
    mix.masterVolume = 0.55
    var eq = EQSettings()
    eq.bands = [3, 2, 1, 0, 0, -2, -4, -6, -8, -10]
    eq.lowCutHz = 40
    eq.tilt = -0.3
    mix.eq = eq
    return mix
}

func makeSaved(_ index: Int) -> SavedMix {
    SavedMix(name: "Mix \(index)", symbol: "moon.zzz", colorHex: "#8C9BFF", mix: makeMix(title: "Mix \(index)"),
             createdAt: Date(timeIntervalSince1970: 1_800_000_000 + Double(index)),
             updatedAt: Date(timeIntervalSince1970: 1_800_000_100 + Double(index)), sortIndex: index)
}
