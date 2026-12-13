// FilterChip (docs/02 mục 4.7) và FilterChipRow (hàng chip cuộn ngang, chạy ra sát mép phải).

import SwiftUI

struct FilterChip: View {
    let title: String
    var isSelected: Bool
    var action: () -> Void

    var body: some View {
        Button {
            NoizeHaptics.tap()
            action()
        } label: {
            Text(title)
                .noizeFont(.callout)
                .lineLimit(1)
                .foregroundStyle(isSelected ? NoizeColor.chipSelectedText : NoizeColor.textSecondary)
                .padding(.horizontal, 14)
                .frame(height: NoizeSize.chipHeight)
                .background(Capsule().fill(isSelected ? NoizeColor.chipSelectedBg : NoizeColor.surface))
                .overlay(Capsule().strokeBorder(NoizeColor.border, lineWidth: isSelected ? 0 : 1))
                .frame(minHeight: NoizeSize.hitTarget)
                .contentShape(Capsule())
        }
        .buttonStyle(NoizePressStyle())
        .noizeAnimation(NoizeMotion.standard, value: isSelected)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// Hàng chip cuộn ngang. Đặt trong cột có lề `NoizeSpacing.screen`: hàng tự kéo ra sát hai mép màn hình.
struct FilterChipRow<Item: Hashable>: View {
    let items: [Item]
    @Binding var selection: Item
    let title: (Item) -> String

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: NoizeSpacing.gutter) {
                ForEach(items, id: \.self) { item in
                    FilterChip(title: title(item), isSelected: item == selection) {
                        selection = item
                    }
                }
            }
            .padding(.horizontal, NoizeSpacing.screen)
        }
        .padding(.horizontal, -NoizeSpacing.screen)
    }
}

struct FilterChip_Previews: PreviewProvider {
    private struct Demo: View {
        @State private var selection = "Tất cả"
        var body: some View {
            FilterChipRow(items: ["Tất cả", "Tiếng ồn màu", "Mưa", "Nước", "Gió và lửa", "Thiên nhiên"],
                          selection: $selection) { $0 }
                .padding(.horizontal, NoizeSpacing.screen)
                .padding(.vertical, 20)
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
