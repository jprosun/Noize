// GlassCard (docs/02 mục 4.1): nền surface, viền 1 pt, bo `card`. Không tự có tương tác.

import SwiftUI

struct GlassCard<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: () -> Content

    @Environment(\.colorScheme) private var colorScheme

    init(padding: CGFloat = 16, @ViewBuilder content: @escaping () -> Content) {
        self.padding = padding
        self.content = content
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: NoizeRadius.card, style: .continuous)
        content()
            .padding(padding)
            .background(shape.fill(NoizeColor.surface))
            .overlay(shape.strokeBorder(NoizeColor.border, lineWidth: 1))
            .shadow(color: colorScheme == .light ? NoizeColor.cardShadow : .clear, radius: 12, x: 0, y: 4)
            .accessibilityElement(children: .contain)
    }
}

struct GlassCard_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            ForEach([ColorScheme.dark, ColorScheme.light], id: \.self) { scheme in
                GlassCard {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Ngủ sâu").noizeFont(.headline).foregroundStyle(NoizeColor.textPrimary)
                        Text("Nâu + Mưa nhẹ").noizeFont(.body).foregroundStyle(NoizeColor.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(20)
                .background(AppBackground())
                .preferredColorScheme(scheme)
            }
        }
    }
}
