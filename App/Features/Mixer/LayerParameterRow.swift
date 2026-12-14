// Một hàng "Thông số riêng" của bảng chỉnh lớp (docs/02 mục 6.3, mục 6): nhãn, giá trị, điều khiển theo đơn vị.
// - Đơn vị "Hz" và khoảng rộng hơn 100: HzStepper + NoizeSlider thang log.
// - Còn lại: NoizeSlider tuyến tính theo min, max, step.

import SwiftUI
import NoizeCore

struct LayerParameterRow: View {
    let key: String
    let spec: ParamSpec
    let value: Double
    let tint: Color
    /// Gọi liên tục khi kéo; nơi gọi giới hạn 30 lần mỗi giây.
    var onChange: (Double) -> Void
    /// Thả tay: nơi gọi chạy nốt lệnh đang chờ.
    var onEditingEnded: () -> Void = {}
    var onClamp: ((String) -> Void)?

    @State private var dragValue: Double?

    private var label: String { spec.label ?? key }
    private var unit: String { spec.unit ?? "" }
    private var current: Double { dragValue ?? value }
    private var usesStepper: Bool { unit == "Hz" && spec.max - spec.min > 100 }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(label).noizeFont(.bodyStrong).foregroundStyle(NoizeColor.textPrimary)
                Spacer(minLength: 8)
                if !usesStepper {
                    Text(Self.valueText(current, spec: spec))
                        .noizeFont(.caption).monospacedDigit()
                        .foregroundStyle(NoizeColor.textSecondary)
                }
            }
            if usesStepper {
                HzStepper(value: Binding(get: { current }, set: { onChange($0) }),
                          range: spec.min...spec.max,
                          fineStep: (spec.step ?? 1) < 1 ? (spec.step ?? 1) : 1,
                          step: (spec.step ?? 0) >= 1 ? spec.step : nil,
                          onClamp: onClamp)
            }
            NoizeSlider(value: Binding(get: { current }, set: { newValue in
                            dragValue = newValue
                            onChange(newValue)
                        }),
                        range: spec.min...spec.max,
                        step: spec.step,
                        scale: usesStepper ? .logarithmic : .linear,
                        tint: tint,
                        isCompact: true,
                        onEditingChanged: { editing in
                            if !editing {
                                dragValue = nil
                                onEditingEnded()
                            }
                        },
                        accessibilityLabel: label,
                        valueText: { Self.valueText($0, spec: spec) })
        }
        .accessibilityElement(children: .contain)
    }

    /// Chuỗi giá trị theo 02 mục 6.3: đơn vị rỗng hiện phần trăm của khoảng, có đơn vị thì số kèm đơn vị.
    static func valueText(_ v: Double, spec: ParamSpec) -> String {
        let unit = spec.unit ?? ""
        if unit.isEmpty {
            let span = spec.max - spec.min
            return NoizeFormat.percent(span > 0 ? (v - spec.min) / span : 0)
        }
        if unit == "Hz" { return NoizeFormat.hz(v) }
        return "\(NoizeFormat.hzNumber(v)) \(unit)"
    }
}
