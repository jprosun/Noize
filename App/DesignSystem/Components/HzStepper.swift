// HzStepper (docs/02 mục 4.15): số Hz lớn + hai nút − và +, giữ để lặp tăng tốc, chạm số để nhập.
// Đơn vị đổi được (`unit`, `title`, `spokenUnit`): khối "Nhịp lặp" của chuông dùng nó với đơn vị giây.

import SwiftUI

struct HzStepper: View {
    @Binding var value: Double
    var range: ClosedRange<Double> = 20...20_000
    /// 0,1 cho tham số có `step` 0,1 (chỉ áp dụng khi giá trị dưới 100); mặc định 1.
    var fineStep: Double = 1
    /// Bước cố định cho nút −/+ (vd. 5, 10 với `pitchHz`). Có giá trị thì thay `fineStep`; giữ nút lặp ×10 sau 1 giây, ×100 sau 2,5 giây.
    var step: Double?
    /// Gọi khi giá trị nhập bị kẹp; nơi dùng đặt `model.toast` bằng chuỗi này.
    var onClamp: ((String) -> Void)?
    /// Đơn vị hiện cạnh số, tên đọc cho VoiceOver và tiêu đề hộp nhập (mặc định là tần số Hz).
    var unit: String = "Hz"
    var title: String = "Tần số"
    var spokenUnit: String = "héc"
    /// Bước lớn nhất khi giữ nút (nil = ×10 sau 1 giây, ×100 sau 2,5 giây như cũ).
    var maxRepeatStep: Double?

    @State private var isEditing = false
    @State private var text = ""
    @State private var repeatTask: Task<Void, Never>?

    var body: some View {
        HStack(spacing: NoizeSpacing.sm) {
            Button {
                text = NoizeFormat.hzNumber(value)
                isEditing = true
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(NoizeFormat.hzNumber(value))
                        .noizeFont(.hz)
                        .foregroundStyle(NoizeColor.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(unit)
                        .noizeFont(.bodyStrong)
                        .foregroundStyle(NoizeColor.textSecondary)
                }
                .frame(minHeight: NoizeSize.hitTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Spacer(minLength: 0)
            stepButton("−", direction: -1)
            stepButton("+", direction: 1)
        }
        .alert("Nhập \(title.lowercased())", isPresented: $isEditing) {
            TextField(unit, text: $text).keyboardType(.decimalPad)
            Button("Xong") { commit() }
            Button("Hủy", role: .cancel) {}
        }
        .accessibilityElement()
        .accessibilityLabel(title)
        .accessibilityValue("\(NoizeFormat.hzNumber(value)) \(spokenUnit)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: apply(step: tapStep, direction: 1)
            case .decrement: apply(step: tapStep, direction: -1)
            @unknown default: break
            }
        }
    }

    private var tapStep: Double {
        if let step, step > 0 { return step }
        return (fineStep < 1 && value < 100) ? fineStep : 1
    }

    private func apply(step: Double, direction: Double) {
        let next = (value + step * direction)
        let rounded = (next * 10).rounded() / 10
        let clamped = min(range.upperBound, max(range.lowerBound, rounded))
        guard clamped != value else { return }
        value = clamped
        NoizeHaptics.select()
    }

    private func commit() {
        let normalized = text.replacingOccurrences(of: ",", with: ".")
        guard let parsed = Double(normalized.trimmingCharacters(in: .whitespaces)) else { return }
        let clamped = min(range.upperBound, max(range.lowerBound, parsed))
        value = (clamped * 10).rounded() / 10
        if clamped != parsed {
            onClamp?("Đã chỉnh về khoảng \(NoizeFormat.integerGrouped(range.lowerBound))–\(NoizeFormat.integerGrouped(range.upperBound)) \(unit)")
        }
    }

    private func beginRepeat(direction: Double) {
        apply(step: tapStep, direction: direction)
        repeatTask?.cancel()
        repeatTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)
            let start = Date()
            while !Task.isCancelled {
                let elapsed = Date().timeIntervalSince(start)
                var repeatStep = tapStep
                if step != nil {
                    // Bước tùy chỉnh: nhân theo thời gian giữ.
                    repeatStep *= elapsed >= 2.5 ? 100 : (elapsed >= 1.0 ? 10 : 1)
                } else {
                    if elapsed >= 2.5 { repeatStep = 100 } else if elapsed >= 1.0 { repeatStep = 10 }
                    if value < 100 { repeatStep = min(repeatStep, 10) }
                }
                if let maxRepeatStep { repeatStep = min(repeatStep, maxRepeatStep) }
                apply(step: repeatStep, direction: direction)
                try? await Task.sleep(nanoseconds: 80_000_000)
            }
        }
    }

    private func endRepeat() {
        repeatTask?.cancel()
        repeatTask = nil
    }

    private func stepButton(_ symbol: String, direction: Double) -> some View {
        StepCircle(symbol: symbol, onBegin: { beginRepeat(direction: direction) }, onEnd: { endRepeat() })
    }
}

private struct StepCircle: View {
    let symbol: String
    let onBegin: () -> Void
    let onEnd: () -> Void
    @State private var pressed = false

    var body: some View {
        Text(symbol)
            .font(.system(size: 22, weight: .regular))
            .foregroundStyle(NoizeColor.textPrimary)
            .frame(width: NoizeSize.hitTarget, height: NoizeSize.hitTarget)
            .background(Circle().fill(NoizeColor.surface))
            .overlay(Circle().strokeBorder(NoizeColor.border, lineWidth: 1))
            .scaleEffect(pressed ? 0.94 : 1)
            .animation(NoizeMotion.press, value: pressed)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if !pressed {
                            pressed = true
                            onBegin()
                        }
                    }
                    .onEnded { _ in
                        pressed = false
                        onEnd()
                    }
            )
            .accessibilityHidden(true)
    }
}

struct HzStepper_Previews: PreviewProvider {
    private struct Demo: View {
        @State private var hz = 432.0
        @State private var fine = 136.1
        @State private var pitch = 4500.0
        var body: some View {
            VStack(spacing: 20) {
                HzStepper(value: $hz)
                HzStepper(value: $fine, range: 20...2000, fineStep: 0.1)
                HzStepper(value: $pitch, range: 2000...8000, step: 10)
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
