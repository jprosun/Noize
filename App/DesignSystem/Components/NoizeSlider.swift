// NoizeSlider (docs/02 mục 4.6): thanh trượt tự vẽ, rãnh 6 (5 ở bản nhỏ), núm trắng 18 (16), vùng chạm cao 44.
// Thang log cho mọi thanh Hz: vị trí = log(v/min)/log(max/min). Khoảng phải có min > 0 khi dùng log.
//
// Ví dụ âm lượng tổng: NoizeSlider(value: binding, range: 0...1, step: 0.01, detents: stride(from: 0.1, through: 0.9, by: 0.1).map { $0 },
//             accessibilityLabel: "Âm lượng tổng", valueText: { NoizeFormat.percent($0) })

import SwiftUI

enum NoizeSliderScale {
    case linear
    case logarithmic
}

struct NoizeSlider: View {
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1
    var step: Double?
    var scale: NoizeSliderScale = .linear
    /// Giá trị có rung `select()` khi đi qua.
    var detents: [Double] = []
    /// nil = gradient mặc định #6E7CFF → #A3AEFF.
    var tint: Color?
    var isCompact = false
    var onEditingChanged: (Bool) -> Void = { _ in }
    var accessibilityLabel: String = "Thanh trượt"
    /// Chuỗi giá trị cho VoiceOver; nil = phần trăm theo khoảng.
    var valueText: ((Double) -> String)?

    @State private var isDragging = false
    @State private var lastDetentBucket: Int?

    private var trackHeight: CGFloat { isCompact ? 5 : 6 }
    private var knobSize: CGFloat { isCompact ? 16 : 18 }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let travel = max(1, width - knobSize)
            let fraction = CGFloat(self.fraction(for: value))
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(NoizeColor.track)
                    .frame(height: trackHeight)
                fill
                    .frame(width: knobSize / 2 + travel * fraction, height: trackHeight)
                    .clipShape(Capsule())
                Circle()
                    .fill(Color.white)
                    .frame(width: knobSize, height: knobSize)
                    .shadow(color: Color(hex: "#00000066"), radius: 3, x: 0, y: 2)
                    .offset(x: travel * fraction)
            }
            .frame(width: width, height: proxy.size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if !isDragging {
                            isDragging = true
                            NoizeHaptics.prepare()
                            onEditingChanged(true)
                        }
                        let f = Double(min(1, max(0, (drag.location.x - knobSize / 2) / travel)))
                        update(toFraction: f)
                    }
                    .onEnded { _ in
                        isDragging = false
                        onEditingChanged(false)
                    }
            )
        }
        .frame(height: NoizeSize.hitTarget)
        .accessibilityElement()
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(spokenValue)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: nudge(up: true)
            case .decrement: nudge(up: false)
            @unknown default: break
            }
        }
    }

    @ViewBuilder private var fill: some View {
        if let tint {
            tint
        } else {
            LinearGradient(colors: [Color(hex: "#6E7CFF"), Color(hex: "#A3AEFF")], startPoint: .leading, endPoint: .trailing)
        }
    }

    private var spokenValue: String {
        if let valueText { return valueText(value) }
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return "" }
        return NoizeFormat.percent((value - range.lowerBound) / span)
    }

    // MARK: Ánh xạ giá trị ↔ vị trí

    private func fraction(for v: Double) -> Double {
        let lo = range.lowerBound
        let hi = range.upperBound
        guard hi > lo else { return 0 }
        let clamped = min(hi, max(lo, v))
        switch scale {
        case .linear:
            return (clamped - lo) / (hi - lo)
        case .logarithmic:
            guard lo > 0 else { return (clamped - lo) / (hi - lo) }
            return log(clamped / lo) / log(hi / lo)
        }
    }

    private func value(forFraction f: Double) -> Double {
        let lo = range.lowerBound
        let hi = range.upperBound
        switch scale {
        case .linear:
            return lo + (hi - lo) * f
        case .logarithmic:
            guard lo > 0 else { return lo + (hi - lo) * f }
            return lo * exp(f * log(hi / lo))
        }
    }

    private func snapped(_ v: Double) -> Double {
        var result = v
        if let step, step > 0 {
            result = (v / step).rounded() * step
        }
        return min(range.upperBound, max(range.lowerBound, result))
    }

    private func update(toFraction f: Double) {
        let newValue = snapped(value(forFraction: f))
        guard newValue != value else { return }
        value = newValue
        let bucket = detents.filter { $0 <= newValue }.count
        if let last = lastDetentBucket, last != bucket {
            NoizeHaptics.select()
        }
        lastDetentBucket = bucket
    }

    private func nudge(up: Bool) {
        let newValue: Double
        switch scale {
        case .linear:
            let increment = step ?? (range.upperBound - range.lowerBound) / 20
            newValue = value + (up ? increment : -increment)
        case .logarithmic:
            let ratio = pow(2.0, 1.0 / 6.0)            // một phần sáu quãng tám
            newValue = up ? value * ratio : value / ratio
        }
        value = min(range.upperBound, max(range.lowerBound, newValue))
    }
}

struct NoizeSlider_Previews: PreviewProvider {
    private struct Demo: View {
        @State private var volume = 0.7
        @State private var hz = 432.0
        @State private var small = 0.4
        var body: some View {
            VStack(spacing: 16) {
                NoizeSlider(value: $volume, step: 0.01,
                            detents: [0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9],
                            accessibilityLabel: "Âm lượng tổng", valueText: { NoizeFormat.percent($0) })
                NoizeSlider(value: $hz, range: 20...20_000, step: 1, scale: .logarithmic,
                            accessibilityLabel: "Tần số", valueText: { NoizeFormat.hz($0) })
                NoizeSlider(value: $small, tint: NoizeColor.category("rain"), isCompact: true,
                            accessibilityLabel: "Âm lượng lớp", valueText: { NoizeFormat.percent($0) })
            }
            .padding(20)
            .background(AppBackground())
        }
    }

    static var previews: some View {
        Group {
            Demo().preferredColorScheme(.dark)
            Demo().preferredColorScheme(.light)
        }
    }
}
