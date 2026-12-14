// Quy tắc cắt trầm / cắt chói dùng chung cho lớp (F04, R-F04-4) và EQ tổng (F05, R-F05-4):
// luôn giữ cắt chói ≥ 2 × cắt trầm. Kéo cái này thì đẩy cái kia đi theo, đến khi chạm biên.

import Foundation

enum CutFilterRules {
    static let minimumRatio = 2.0
    /// Dưới mốc này coi như "Tắt" (20 Hz).
    static let lowCutOffThreshold = 21.0
    /// Trên mốc này coi như "Tắt" (20 000 Hz).
    static let highCutOffThreshold = 19_500.0

    static func snapLow(_ hz: Double) -> Double { hz < lowCutOffThreshold ? 20 : hz }
    static func snapHigh(_ hz: Double) -> Double { hz > highCutOffThreshold ? 20_000 : hz }

    /// Đổi cắt trầm; nếu cắt chói thấp hơn 2 × cắt trầm thì đẩy cắt chói lên.
    static func settingLow(_ newLow: Double, high: Double,
                           lowRange: ClosedRange<Double>, highRange: ClosedRange<Double>) -> (low: Double, high: Double) {
        var low = snapLow(clamp(newLow, lowRange))
        var newHigh = high
        if newHigh < low * minimumRatio {
            newHigh = min(highRange.upperBound, low * minimumRatio)
            if newHigh < low * minimumRatio {
                low = (newHigh / minimumRatio).rounded(.down)
            }
        }
        return (low, newHigh)
    }

    /// Đổi cắt chói; nếu cắt trầm cao hơn một nửa cắt chói thì kéo cắt trầm xuống.
    static func settingHigh(_ newHigh: Double, low: Double,
                            lowRange: ClosedRange<Double>, highRange: ClosedRange<Double>) -> (low: Double, high: Double) {
        let high = snapHigh(clamp(newHigh, highRange))
        var newLow = low
        if high < newLow * minimumRatio {
            newLow = max(lowRange.lowerBound, (high / minimumRatio).rounded(.down))
        }
        return (newLow, high)
    }

    private static func clamp(_ value: Double, _ range: ClosedRange<Double>) -> Double {
        min(range.upperBound, max(range.lowerBound, value))
    }
}
