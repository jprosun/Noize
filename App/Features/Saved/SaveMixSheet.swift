// Sheet lưu mix mới và đổi tên, biểu tượng, màu của mix đã lưu (docs/02 mục 6.7 điểm 4, docs/01 F08).
// Dùng: `.sheet(item: $mode) { SaveMixSheet(mode: $0) }` với `SaveMixSheet.Mode` là `.new` hoặc `.edit(SavedMix)`.
// Gọi `SaveMixSheet(mode: .new)` từ: nút "Lưu mix" của khay trộn, tab Đã lưu, và "Lưu thành mix mới" ở tab Nghe.

import SwiftUI
import NoizeCore

struct SaveMixSheet: View {
    enum Mode: Identifiable {
        case new
        case edit(SavedMix)

        var id: String {
            switch self {
            case .new: return "new"
            case .edit(let saved): return "edit-\(saved.id.uuidString)"
            }
        }
    }

    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    let mode: Mode
    @State private var name: String
    @State private var symbol: String
    @State private var colorHex: String
    @State private var didLoadDefaults = false

    init(mode: Mode = .new) {
        self.mode = mode
        switch mode {
        case .new:
            _name = State(initialValue: "")
            _symbol = State(initialValue: SavedText.symbols[0])
            _colorHex = State(initialValue: NoizeColor.savedMixPalette[0])
        case .edit(let saved):
            _name = State(initialValue: saved.name)
            _symbol = State(initialValue: saved.symbol)
            _colorHex = State(initialValue: saved.colorHex)
        }
    }

    private var isEditing: Bool {
        if case .edit = mode { return true }
        return false
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var canSave: Bool {
        guard !trimmedName.isEmpty else { return false }
        if isEditing { return true }
        return !model.mix.layers.isEmpty && model.savedMixes.count < SavedText.maxSaved
    }

    private var previewSubtitle: String {
        switch mode {
        case .new: return model.savedSubtitle(for: model.mix)
        case .edit(let saved): return model.savedSubtitle(for: saved.mix)
        }
    }

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 6)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ListenSheetHeader(title: isEditing ? "Đổi tên mix" : "Lưu mix", trailingTitle: "Hủy") { dismiss() }
                .padding(.horizontal, NoizeSpacing.screen)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader("Tên")
                    nameField

                    SectionHeader("Biểu tượng")
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(SavedText.symbols, id: \.self) { item in
                            symbolCell(item)
                        }
                    }

                    SectionHeader("Màu")
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(Array(NoizeColor.savedMixPalette.enumerated()), id: \.offset) { index, hex in
                            colorDot(index: index, hex: hex)
                        }
                    }

                    SectionHeader("Xem trước")
                    SavedMixCard(name: trimmedName.isEmpty ? "Tên mix" : trimmedName,
                                 symbol: symbol, colorHex: colorHex, subtitle: previewSubtitle) { EmptyView() }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Xem trước: \(trimmedName.isEmpty ? "chưa có tên" : trimmedName)")
                }
                .padding(.horizontal, NoizeSpacing.screen)
                .padding(.bottom, NoizeSpacing.md)
            }

            ListenPrimaryButton(title: "Lưu", isEnabled: canSave, action: save)
                .accessibilityIdentifier("save.confirm")
                .padding(.horizontal, NoizeSpacing.screen)
                .padding(.vertical, NoizeSpacing.md)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(AppBackground().ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .onAppear {
            guard !didLoadDefaults else { return }
            didLoadDefaults = true
            if !isEditing { name = String(model.mix.title.prefix(SavedText.maxNameLength)) }
        }
    }

    // MARK: Phần tử

    private var nameField: some View {
        TextField("", text: $name,
                  prompt: Text("Tên mix").foregroundColor(NoizeColor.textTertiary))
            .noizeFont(.body)
            .foregroundStyle(NoizeColor.textPrimary)
            .submitLabel(.done)
            .padding(.horizontal, NoizeSpacing.sm)
            .frame(height: 44)
            .background(RoundedRectangle(cornerRadius: NoizeRadius.field, style: .continuous).fill(NoizeColor.surface))
            .overlay(RoundedRectangle(cornerRadius: NoizeRadius.field, style: .continuous)
                .strokeBorder(NoizeColor.border, lineWidth: 1))
            .onChange(of: name) { newValue in
                if newValue.count > SavedText.maxNameLength { name = String(newValue.prefix(SavedText.maxNameLength)) }
            }
            .accessibilityLabel("Tên mix")
            .accessibilityIdentifier("save.name")
    }

    private func symbolCell(_ item: String) -> some View {
        let selected = item == symbol
        let color = Color(hex: colorHex)
        let shape = RoundedRectangle(cornerRadius: NoizeRadius.field, style: .continuous)
        return Button {
            NoizeHaptics.select()
            symbol = item
        } label: {
            SymbolImage(name: item, fallback: "waveform")
                .font(.system(size: 22))
                .foregroundStyle(selected ? color : NoizeColor.textSecondary)
                .frame(width: 48, height: 48)
                .background(shape.fill(selected ? color.opacity(0.25) : NoizeColor.surface))
                .overlay(shape.strokeBorder(selected ? color : NoizeColor.border, lineWidth: selected ? 2 : 1))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(SavedText.symbolName(item))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private func colorDot(index: Int, hex: String) -> some View {
        let selected = hex.caseInsensitiveCompare(colorHex) == .orderedSame
        return Button {
            NoizeHaptics.select()
            colorHex = hex
        } label: {
            Circle()
                .fill(Color(hex: hex))
                .frame(width: 32, height: 32)
                .overlay {
                    if selected {
                        // Vòng bao ngoài 2 pt: trắng ở giao diện tối, đổi sang `textPrimary` để vẫn thấy ở giao diện sáng.
                        Circle().strokeBorder(NoizeColor.textPrimary, lineWidth: 2).padding(-5)
                    }
                }
                .frame(width: NoizeSize.hitTarget, height: NoizeSize.hitTarget)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Màu \(index + 1) trên \(NoizeColor.savedMixPalette.count)")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    // MARK: Lưu

    private func save() {
        guard canSave else { return }
        switch mode {
        case .new:
            model.saveCurrentMix(name: trimmedName, symbol: symbol, colorHex: colorHex)
        case .edit(let saved):
            model.renameSaved(id: saved.id, name: trimmedName, symbol: symbol, colorHex: colorHex)
        }
        NoizeHaptics.success()
        dismiss()
    }
}

struct SaveMixSheet_Previews: PreviewProvider {
    static var previews: some View {
        let model = PreviewData.model(.savedMixes)
        Group {
            SaveMixSheet(mode: .new).environmentObject(model)
            if let saved = model.savedMixes.first {
                SaveMixSheet(mode: .edit(saved)).environmentObject(model).preferredColorScheme(.light)
            }
        }
    }
}
