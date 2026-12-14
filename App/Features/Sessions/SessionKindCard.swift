// Thẻ loại phiên ở tab Phiên (docs/02 mục 6.5): cao 150, bo `card`, nền gradient chéo, chữ trắng.

import SwiftUI
import NoizeCore

struct SessionKindCard: View {
    let kind: SessionKind
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: NoizeRadius.card, style: .continuous)
        Button {
            NoizeHaptics.tap()
            action()
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Image(systemName: SessionDisplay.symbol(kind))
                    .font(.system(size: 28, weight: .regular))
                    .foregroundStyle(Color.white)
                Spacer(minLength: NoizeSpacing.xs)
                Text(SessionDisplay.title(kind))
                    .noizeFont(.title2)
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                Text(SessionDisplay.subtitle(kind))
                    .noizeFont(.caption)
                    .foregroundStyle(Color.white.opacity(0.85))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
            }
            .padding(NoizeSpacing.md)
            .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
            .background(
                shape.fill(LinearGradient(colors: SessionDisplay.gradient(kind),
                                          startPoint: UnitPoint(x: 0.1, y: 0), endPoint: UnitPoint(x: 0.9, y: 1))))
            .overlay(shape.strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(NoizePressStyle())
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(SessionDisplay.title(kind)). \(SessionDisplay.subtitle(kind))")
        .accessibilityHint("Mở bảng thiết lập")
        .accessibilityAddTraits(.isButton)
    }
}

struct SessionKindCard_Previews: PreviewProvider {
    static var previews: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
            ForEach(SessionKind.allCases, id: \.self) { kind in
                SessionKindCard(kind: kind) {}
            }
        }
        .padding(20)
        .background(AppBackground())
    }
}
