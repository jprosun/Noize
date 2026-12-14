// Bước 1 của Lần đầu mở: chọn một hoặc nhiều mục đích (docs/02 mục 6.9). Thứ tự chạm là thứ tự ưu tiên.

import SwiftUI
import NoizeCore

struct OnboardingPurposeStep: View {
    @Binding var purposes: [Purpose]

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NoizeSpacing.xs) {
                Text("Bạn dùng Noize để làm gì?")
                    .noizeFont(.title1)
                    .foregroundStyle(NoizeColor.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text("Chọn một hoặc nhiều mục. Đổi lại được trong Cài đặt.")
                    .noizeFont(.body)
                    .foregroundStyle(NoizeColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(Purpose.allCases, id: \.self) { purpose in
                        cell(purpose)
                    }
                }
                .padding(.top, NoizeSpacing.md)
            }
            .padding(.horizontal, NoizeSpacing.screen)
            .padding(.top, NoizeSpacing.sm)
            .padding(.bottom, NoizeSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func cell(_ purpose: Purpose) -> some View {
        let order = purposes.firstIndex(of: purpose)
        let isSelected = order != nil
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return Button {
            NoizeHaptics.tap()
            if let index = purposes.firstIndex(of: purpose) {
                purposes.remove(at: index)
            } else {
                purposes.append(purpose)
            }
        } label: {
            HStack(spacing: NoizeSpacing.xs) {
                SymbolImage(name: PurposeInfoLocal.symbol(purpose), fallback: PurposeInfoLocal.fallbackSymbol(purpose))
                    .font(.system(size: 22))
                    .foregroundStyle(isSelected ? NoizeColor.accent : NoizeColor.textSecondary)
                    .frame(width: 28)
                Text(PurposeInfoLocal.displayName(purpose))
                    .noizeFont(.callout)
                    .foregroundStyle(NoizeColor.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if let order {
                    Text("\(order + 1)")
                        .noizeFont(.caption)
                        .monospacedDigit()
                        .foregroundStyle(NoizeColor.onAccent)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(NoizeColor.accent))
                }
            }
            .padding(.horizontal, NoizeSpacing.sm)
            .padding(.vertical, NoizeSpacing.xs)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(shape.fill(isSelected ? NoizeColor.accent.opacity(0.16) : NoizeColor.surface))
            .overlay(shape.strokeBorder(isSelected ? NoizeColor.accent : NoizeColor.border,
                                        lineWidth: isSelected ? 1.5 : 1))
            .contentShape(shape)
        }
        .buttonStyle(NoizePressStyle())
        .noizeAnimation(NoizeMotion.standard, value: isSelected)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(PurposeInfoLocal.displayName(purpose))
        .accessibilityValue(order.map { "Đã chọn, thứ \($0 + 1)" } ?? "Chưa chọn")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

struct OnboardingPurposeStep_Previews: PreviewProvider {
    private struct Demo: View {
        @State private var purposes: [Purpose] = [.meditate, .sleep]
        var body: some View {
            OnboardingPurposeStep(purposes: $purposes).background(AppBackground())
        }
    }

    static var previews: some View {
        Group {
            Demo()
            Demo().preferredColorScheme(.light)
        }
    }
}
