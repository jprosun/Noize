import Foundation

/// Engine "birds". Chủ sở hữu: noize-sound-life.
/// Biến thể: morning, forest, owl.
/// Stub do lead tạo ở Đợt 0: phát im lặng. Agent chủ thay toàn bộ ruột file theo docs/04b-AM-SINH-VAT-VA-MAY.md,
/// giữ nguyên tên lớp và chữ ký `init(config:)`.
public final class BirdsEngine: SoundGenerator {
    private let config: GeneratorConfig

    public init(config: GeneratorConfig) {
        self.config = config
    }

    public func setParameter(_ key: String, value: Float) {}

    public func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        left.update(repeating: 0, count: frameCount)
        right.update(repeating: 0, count: frameCount)
    }

    public func reset() {}
}
