// NoizeSegmentedControl (docs/02 mục 4.8): cao 40, phần chọn trượt bằng matchedGeometryEffect.

import SwiftUI

struct NoizeSegmentedControl<Item: Hashable>: View {
    let items: [Item]
    @Binding var selection: Item
    let title: (Item) -> String

    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.self) { item in
                let selected = item == selection
                Button {
                    guard item != selection else { return }
                    NoizeHaptics.select()
                    withAnimation(NoizeMotion.standard) { selection = item }
                } label: {
                    Text(title(item))
                        .noizeFont(.callout)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(selected ? NoizeColor.textPrimary : NoizeColor.textSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(NoizeColor.accent.opacity(0.22))
                                    .matchedGeometryEffect(id: "segment", in: namespace)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(3)
        .frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(NoizeColor.controlFill))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(NoizeColor.border, lineWidth: 1))
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

struct NoizeSegmentedControl_Previews: PreviewProvider {
    private struct Demo: View {
        @State private var selection = "Nâng cao"
        var body: some View {
            NoizeSegmentedControl(items: ["Đơn giản", "Nâng cao"], selection: $selection) { $0 }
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
