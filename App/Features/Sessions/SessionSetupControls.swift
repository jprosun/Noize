// Các điều khiển dùng chung trong sheet thiết lập phiên: hàng chip tự xuống dòng, thẻ nhóm, hàng Stepper, công tắc, Picker.

import SwiftUI

/// Xếp các chip nối tiếp, hết dòng thì xuống dòng (Layout có từ iOS 16).
struct SessionChipFlowLayout: Layout {
    var spacing: CGFloat = NoizeSpacing.gutter

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                x = 0
                y += rowHeight
                rowHeight = 0
            }
            x += size.width + spacing
            usedWidth = max(usedWidth, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        // Trả về đúng bề rộng được đề nghị để lúc xếp chỗ (`bounds`) ngắt dòng giống hệt lúc đo.
        return CGSize(width: proposal.width ?? usedWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// Hàng chip chọn một, tự xuống dòng.
struct SessionChipFlow<Item: Hashable>: View {
    let items: [Item]
    @Binding var selection: Item
    let title: (Item) -> String

    var body: some View {
        SessionChipFlowLayout {
            ForEach(items, id: \.self) { item in
                FilterChip(title: title(item), isSelected: item == selection) {
                    selection = item
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Nhóm điều khiển trong GlassCard, có nhãn mục phía trên và chú thích phía dưới.
struct SessionSetupSection<Content: View>: View {
    var title: String?
    var footer: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                SectionHeader(title)
            } else {
                Spacer().frame(height: NoizeSpacing.md)
            }
            GlassCard(padding: 14) {
                VStack(alignment: .leading, spacing: NoizeSpacing.sm) {
                    content()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let footer {
                Text(footer)
                    .noizeFont(.caption)
                    .foregroundStyle(NoizeColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, NoizeSpacing.xs)
                    .padding(.horizontal, NoizeSpacing.xxs)
            }
        }
    }
}

/// Vạch ngăn mảnh giữa các hàng trong thẻ.
struct SessionSetupDivider: View {
    var body: some View {
        Rectangle().fill(NoizeColor.border).frame(height: 1)
    }
}

/// Hàng "nhãn · giá trị · − +" bằng Stepper hệ thống.
struct SessionStepperRow<Value: Strideable>: View {
    let title: String
    let valueText: String
    @Binding var value: Value
    let range: ClosedRange<Value>
    let step: Value.Stride

    var body: some View {
        Stepper(value: $value, in: range, step: step) {
            HStack(spacing: NoizeSpacing.xs) {
                Text(title)
                    .noizeFont(.body)
                    .foregroundStyle(NoizeColor.textPrimary)
                Spacer(minLength: NoizeSpacing.xs)
                Text(valueText)
                    .noizeFont(.bodyStrong)
                    .monospacedDigit()
                    .foregroundStyle(NoizeColor.textPrimary)
            }
        }
        .frame(minHeight: NoizeSize.hitTarget)
        .onChange(of: value) { _ in NoizeHaptics.select() }
        .accessibilityValue(valueText)
    }
}

/// Hàng công tắc, có thể kèm dòng mô tả.
struct SessionToggleRow: View {
    let title: String
    var detail: String?
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).noizeFont(.body).foregroundStyle(NoizeColor.textPrimary)
                if let detail {
                    Text(detail).noizeFont(.caption).foregroundStyle(NoizeColor.textSecondary)
                }
            }
        }
        .tint(NoizeColor.accent)
        .frame(minHeight: NoizeSize.hitTarget)
        .onChange(of: isOn) { _ in NoizeHaptics.select() }
    }
}

/// Hàng nhãn bên trái, Picker kiểu menu bên phải.
struct SessionMenuPickerRow<Value: Hashable, Options: View>: View {
    let title: String
    @Binding var selection: Value
    @ViewBuilder var options: () -> Options

    var body: some View {
        HStack(spacing: NoizeSpacing.xs) {
            Text(title).noizeFont(.body).foregroundStyle(NoizeColor.textPrimary)
            Spacer(minLength: NoizeSpacing.xs)
            Picker(title, selection: $selection) { options() }
                .pickerStyle(.menu)
                .labelsHidden()
                .tint(NoizeColor.accent)
        }
        .frame(minHeight: NoizeSize.hitTarget)
        .onChange(of: selection) { _ in NoizeHaptics.select() }
    }
}

struct SessionSetupControls_Previews: PreviewProvider {
    private struct Demo: View {
        @State private var chip = 45
        @State private var focus = 25
        @State private var on = true
        @State private var pick = 1
        var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    SessionSetupSection(title: "Thời lượng", footer: "Chú thích dưới nhóm.") {
                        SessionChipFlow(items: [15, 30, 45, 60, 90, 120, 480, 0], selection: $chip) {
                            $0 == 0 ? "Tùy chỉnh" : "\($0)"
                        }
                        SessionSetupDivider()
                        SessionStepperRow(title: "Tập trung", valueText: "\(focus) phút", value: $focus, range: 10...90, step: 5)
                        SessionToggleRow(title: "Tự chuyển pha", isOn: $on)
                        SessionMenuPickerRow(title: "Chuông", selection: $pick) {
                            Text("Chuông gió").tag(1)
                            Text("Cồng").tag(2)
                        }
                    }
                }
                .padding(20)
            }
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
