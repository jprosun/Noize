// Thẻ một mix đã lưu (docs/02 mục 6.7 điểm 2): cao tối thiểu 68 (dòng phụ tối đa 2 dòng), bo 16, nền surface; ô biểu tượng 44, tên, dòng phụ, phần phải tùy ý.
// Dùng ở danh sách "CỦA BẠN" và ở phần xem trước của SaveMixSheet.

import SwiftUI

struct SavedMixCard<Trailing: View>: View {
    var name: String
    var symbol: String
    var colorHex: String
    var subtitle: String
    var isActive: Bool = false
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        let color = Color(hex: colorHex)
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        HStack(spacing: NoizeSpacing.sm) {
            ZStack {
                RoundedRectangle(cornerRadius: NoizeRadius.field, style: .continuous).fill(color.opacity(0.2))
                SymbolImage(name: symbol, fallback: "waveform")
                    .font(.system(size: 20))
                    .foregroundStyle(color)
            }
            .frame(width: 44, height: 44)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(name).noizeFont(.headline).foregroundStyle(NoizeColor.textPrimary).lineLimit(1)
                Text(subtitle).noizeFont(.caption).foregroundStyle(NoizeColor.textSecondary).lineLimit(2)
            }
            Spacer(minLength: NoizeSpacing.xs)
            trailing()
        }
        .padding(.horizontal, NoizeSpacing.sm)
        .frame(minHeight: 68)
        .background(shape.fill(NoizeColor.surface))
        .overlay(shape.strokeBorder(isActive ? NoizeColor.accent : NoizeColor.border, lineWidth: isActive ? 1.5 : 1))
        .contentShape(shape)
    }
}

struct SavedMixCard_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            SavedMixCard(name: "Ngủ sâu", symbol: "moon.zzz", colorHex: "#8C9BFF",
                         subtitle: "Nâu + Mưa nhẹ · 20 Hz–1,2 kHz") {
                Image(systemName: "play.fill").font(.system(size: 12)).foregroundStyle(NoizeColor.onAccent)
                    .frame(width: 32, height: 32).background(Circle().fill(NoizeColor.accent))
            }
            SavedMixCard(name: "Che ồn quán cà phê", symbol: "cup.and.saucer", colorHex: "#FB923C",
                         subtitle: "Tím + Trắng", isActive: true) { EmptyView() }
        }
        .padding(20)
        .background(AppBackground())
    }
}
