// Test hợp đồng của lead. Agent khác không sửa file này.
import XCTest
@testable import NoizeDSP

final class ContractTests: XCTestCase {
    /// Mọi engine tạo được qua factory, kể cả với variant rỗng, và render ra số hữu hạn.
    func testFactoryMakesEveryEngineAndRendersFiniteSamples() {
        let frames = 512
        let left = UnsafeMutablePointer<Float>.allocate(capacity: frames)
        let right = UnsafeMutablePointer<Float>.allocate(capacity: frames)
        defer {
            left.deallocate()
            right.deallocate()
        }
        for kind in EngineKind.allCases {
            let config = GeneratorConfig(sampleRate: 48_000, seed: 42, variant: "", params: [:])
            let generator = GeneratorFactory.make(kind, config: config)
            for _ in 0..<8 {
                generator.render(left: left, right: right, frameCount: frames)
                for i in 0..<frames {
                    XCTAssertTrue(left[i].isFinite && right[i].isFinite, "\(kind) tạo mẫu không hữu hạn")
                }
            }
        }
    }

    /// Fade tổng đi từ 1 về 0, giảm dần, và báo đã về 0.
    func testSharedEngineStateFadesToZero() {
        let state = SharedEngineState(sampleRate: 48_000)
        state.setMasterGain(1)
        state.scheduleFade(from: 1, to: 0, startSample: 0, lengthSamples: 480)
        let start = state.beginBlock(rawSampleTime: 0, frameCount: 512)   // luồng render nạp lịch fade đầu khối
        XCTAssertEqual(start, 0, accuracy: 0.5)
        XCTAssertEqual(state.gain(atSample: 0), 1, accuracy: 0.01)
        let middle = state.gain(atSample: 240)
        XCTAssertGreaterThan(middle, 0)
        XCTAssertLessThan(middle, 1)
        XCTAssertEqual(state.gain(atSample: 480), 0, accuracy: 0.001)
        XCTAssertTrue(state.consumeReachedZero())
    }
}
