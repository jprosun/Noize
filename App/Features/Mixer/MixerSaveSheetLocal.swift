// Bản tạm của SaveMixSheet (thuộc noize-ui-listen, thư mục Saved/) để khay trộn lưu được mix ngay trong worktree này.
// TODO(merge): lead thay `MixerSaveSheetLocal` bằng `SaveMixSheet` của noize-ui-listen rồi xóa file này.

import SwiftUI
import NoizeCore

struct MixerSaveSheetLocal: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var symbol = "moon.zzz"
    @State private var colorHex = NoizeColor.savedMixPalette[0]

    private static let symbols = ["moon.zzz", "brain", "leaf", "cloud.rain", "flame", "wind", "drop", "sparkles",
                                  "heart", "book", "music.note", "target", "cup.and.saucer", "bed.double"]

    private var trimmedName: String { String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40)) }

    var body: some View {
        ZStack {
            AppBackground().ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: NoizeSpacing.md) {
                    HStack {
                        Text("Lưu mix").noizeFont(.title2).foregroundStyle(NoizeColor.textPrimary)
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        MixerSheetDoneButton { dismiss() }
                    }
                    .padding(.top, NoizeSpacing.lg)

                    TextField("Tên mix", text: $name)
                        .noizeFont(.body)
                        .padding(.horizontal, 14)
                        .frame(height: 46)
                        .background(RoundedRectangle(cornerRadius: NoizeRadius.field, style: .continuous).fill(NoizeColor.surface))
                        .overlay(RoundedRectangle(cornerRadius: NoizeRadius.field, style: .continuous).strokeBorder(NoizeColor.border, lineWidth: 1))

                    SectionHeader("Biểu tượng")
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 7), spacing: 10) {
                        ForEach(Self.symbols, id: \.self) { candidate in
                            Button {
                                NoizeHaptics.tap()
                                symbol = candidate
                            } label: {
                                SymbolImage(name: candidate, fallback: "waveform")
                                    .font(.system(size: 20))
                                    .foregroundStyle(symbol == candidate ? NoizeColor.onAccent : NoizeColor.textSecondary)
                                    .frame(width: 42, height: 42)
                                    .background(Circle().fill(symbol == candidate ? NoizeColor.accent : NoizeColor.surface))
                                    .frame(minHeight: NoizeSize.hitTarget)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(symbol == candidate ? [.isButton, .isSelected] : .isButton)
                        }
                    }

                    SectionHeader("Màu")
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 6), spacing: 10) {
                        ForEach(NoizeColor.savedMixPalette, id: \.self) { hex in
                            Button {
                                NoizeHaptics.tap()
                                colorHex = hex
                            } label: {
                                Circle().fill(Color(hex: hex))
                                    .frame(width: 34, height: 34)
                                    .overlay(Circle().strokeBorder(Color.white, lineWidth: colorHex == hex ? 2.5 : 0))
                                    .frame(minHeight: NoizeSize.hitTarget)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Màu \(hex)")
                            .accessibilityAddTraits(colorHex == hex ? [.isButton, .isSelected] : .isButton)
                        }
                    }

                    Button {
                        guard !trimmedName.isEmpty else { return }
                        NoizeHaptics.success()
                        model.saveCurrentMix(name: trimmedName, symbol: symbol, colorHex: colorHex)
                        dismiss()
                    } label: {
                        Text("Lưu")
                            .noizeFont(.bodyStrong).foregroundStyle(NoizeColor.onAccent)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(RoundedRectangle(cornerRadius: NoizeRadius.button, style: .continuous).fill(NoizeColor.accent))
                            .opacity(trimmedName.isEmpty ? 0.45 : 1)
                    }
                    .buttonStyle(NoizePressStyle())
                    .disabled(trimmedName.isEmpty)
                    .padding(.top, NoizeSpacing.sm)
                }
                .padding(.horizontal, NoizeSpacing.screen)
                .padding(.bottom, NoizeSpacing.xl)
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .onAppear { name = model.mix.title.replacingOccurrences(of: " (đã chỉnh)", with: "") }
    }
}
