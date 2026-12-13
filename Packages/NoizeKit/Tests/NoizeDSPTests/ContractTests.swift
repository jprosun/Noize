// Test hợp đồng của lead. Agent khác không sửa file này.
import Testing
@testable import NoizeDSP

@Suite struct ContractTests {
    /// Mọi engine tạo được qua factory, kể cả với variant rỗng, và render ra số hữu hạn.
    @Test func testFactoryMakesEveryEngineAndRendersFiniteSamples() {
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
            var allFinite = true
            for _ in 0..<8 {
                generator.render(left: left, right: right, frameCount: frames)
                for i in 0..<frames where !(left[i].isFinite && right[i].isFinite) {
                    allFinite = false
                }
            }
            #expect(allFinite, "\(kind) tạo mẫu không hữu hạn")
        }
    }

    /// Fade tổng đi từ 1 về 0, giảm dần, và báo đã về 0.
    @Test func testSharedEngineStateFadesToZero() {
        let state = SharedEngineState(sampleRate: 48_000)
        state.setMasterGain(1)
        state.scheduleFade(from: 1, to: 0, startSample: 0, lengthSamples: 480)
        let start = state.beginBlock(rawSampleTime: 0, frameCount: 512)   // luồng render nạp lịch fade đầu khối
        #expect(abs(start - 0) <= 0.5)
        #expect(abs(state.gain(atSample: 0) - 1) <= 0.01)
        let middle = state.gain(atSample: 240)
        #expect(middle > 0)
        #expect(middle < 1)
        #expect(abs(state.gain(atSample: 480) - 0) <= 0.001)
        #expect(state.consumeReachedZero())
    }
}
