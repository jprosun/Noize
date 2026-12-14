// Hàng chỉnh dưới đồ thị EQ (docs/02 mục 6.4 bước 4).
// Có điểm đang chọn: "125 Hz", nút −/+ (±0,5 dB), giá trị "+4,0 dB", nút "Về 0".
// Không chọn: hai ô "Cắt trầm: 40 Hz" và "Cắt chói: 10 kHz"; chạm mở hộp nhập số.

import SwiftUI
import NoizeCore

struct EQBandEditor: View {
    @EnvironmentObject private var model: AppModel
    let eq: EQSettings
    let selectedBand: Int?
    var onEdit: (EQEdit) -> Void

    private enum CutKind: Identifiable {
        case low, high
        var id: Int { self == .low ? 0 : 1 }
    }

    @State private var editingCut: CutKind?
    @State private var cutText = ""

    var body: some View {
        Group {
            if let band = selectedBand, eq.bands.indices.contains(band) {
                bandRow(band)
            } else {
                cutRow
            }
        }
        .alert("Nhập tần số", isPresented: Binding(get: { editingCut != nil }, set: { if !$0 { editingCut = nil } }),
               presenting: editingCut) { kind in
            TextField("Hz", text: $cutText).keyboardType(.decimalPad)
            Button("Xong") { commitCut(kind) }
            Button("Hủy", role: .cancel) {}
        } message: { kind in
            Text(kind == .low ? "Cắt trầm: 20–1.000 Hz (20 là tắt)" : "Cắt chói: 1.000–20.000 Hz (20.000 là tắt)")
        }
    }

    // MARK: Dải đang chọn

    private func bandRow(_ band: Int) -> some View {
        let frequency = EQSettings.bandFrequencies[band]
        let gain = eq.bands[band]
        return HStack(spacing: 8) {
            Text(NoizeFormat.hz(frequency))
                .noizeFont(.headline).monospacedDigit().foregroundStyle(NoizeColor.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 4)
            stepButton("−", label: "Giảm 0,5 dB") { onEdit(.band(index: band, db: gain - 0.5)) }
            Text(Self.gainText(gain))
                .noizeFont(.bodyStrong).monospacedDigit().foregroundStyle(NoizeColor.textPrimary)
                .frame(minWidth: 74)
                .accessibilityLabel("Dải \(NoizeFormat.hz(frequency))")
                .accessibilityValue(NoizeFormat.db(gain))
            stepButton("+", label: "Tăng 0,5 dB") { onEdit(.band(index: band, db: gain + 0.5)) }
            Button {
                NoizeHaptics.tap()
                onEdit(.band(index: band, db: 0))
            } label: {
                Text("Về 0")
                    .noizeFont(.callout).foregroundStyle(NoizeColor.accent)
                    .padding(.horizontal, 8)
                    .frame(minHeight: NoizeSize.hitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(gain == 0)
            .opacity(gain == 0 ? 0.45 : 1)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    /// "+4,0 dB", "−2,5 dB", "0,0 dB" (luôn một chữ số thập phân).
    static func gainText(_ db: Double) -> String {
        let rounded = (db * 10).rounded() / 10
        let magnitude = String(format: "%.1f", abs(rounded)).replacingOccurrences(of: ".", with: ",")
        if rounded > 0 { return "+\(magnitude) dB" }
        if rounded < 0 { return "\u{2212}\(magnitude) dB" }
        return "\(magnitude) dB"
    }

    private func stepButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button {
            NoizeHaptics.select()
            action()
        } label: {
            Text(symbol)
                .font(.system(size: 22))
                .foregroundStyle(NoizeColor.textPrimary)
                .frame(width: NoizeSize.hitTarget, height: NoizeSize.hitTarget)
                .background(Circle().fill(NoizeColor.surface))
                .overlay(Circle().strokeBorder(NoizeColor.border, lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(NoizePressStyle())
        .accessibilityLabel(label)
    }

    // MARK: Cắt trầm, cắt chói

    private var cutRow: some View {
        HStack(spacing: NoizeSpacing.gutter) {
            cutCell(title: "Cắt trầm", value: NoizeFormat.lowCut(eq.lowCutHz), kind: .low)
            cutCell(title: "Cắt chói", value: NoizeFormat.highCut(eq.highCutHz), kind: .high)
        }
    }

    private func cutCell(title: String, value: String, kind: CutKind) -> some View {
        Button {
            NoizeHaptics.tap()
            cutText = NoizeFormat.hzNumber(kind == .low ? eq.lowCutHz : eq.highCutHz)
            editingCut = kind
        } label: {
            HStack(spacing: 4) {
                Text("\(title):").noizeFont(.callout).foregroundStyle(NoizeColor.textSecondary)
                Text(value).noizeFont(.bodyStrong).monospacedDigit().foregroundStyle(NoizeColor.textPrimary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, minHeight: NoizeSize.hitTarget)
            .background(RoundedRectangle(cornerRadius: NoizeRadius.field, style: .continuous).fill(NoizeColor.surface))
            .overlay(RoundedRectangle(cornerRadius: NoizeRadius.field, style: .continuous).strokeBorder(NoizeColor.border, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(NoizePressStyle())
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .accessibilityHint("Chạm hai lần để nhập số Hz")
    }

    private func commitCut(_ kind: CutKind) {
        let normalized = cutText.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        guard let parsed = Double(normalized) else { return }   // chữ hoặc để trống: giữ giá trị cũ
        let range = kind == .low ? EQSettings.lowCutRange : EQSettings.highCutRange
        let clamped = min(range.upperBound, max(range.lowerBound, parsed))
        if clamped != parsed {
            model.toast = "Đã đưa về giới hạn cho phép: \(NoizeFormat.hz(clamped))"
        }
        onEdit(kind == .low ? .lowCut(clamped) : .highCut(clamped))
    }
}
