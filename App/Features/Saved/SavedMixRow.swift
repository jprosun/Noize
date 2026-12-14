// Một hàng mix đã lưu trong danh sách (docs/02 mục 6.7 điểm 2). Chạm cả hàng hoặc nút tròn: `model.applySaved(saved)`.
// Vuốt trái "Xóa", vuốt phải "Sửa" do SavedView gắn.

import SwiftUI
import NoizeCore

struct SavedMixRow: View {
    @EnvironmentObject private var model: AppModel
    let saved: SavedMix
    var isEditing: Bool = false

    /// Mix đang dùng bắt nguồn từ mix đã lưu này và chưa bị chỉnh.
    private var isActive: Bool {
        model.mix.sourceID == "saved:\(saved.id.uuidString)" && model.mix.isEdited != true
    }

    private var subtitle: String { model.savedSubtitle(for: saved.mix) }

    var body: some View {
        Button {
            guard !isEditing else { return }
            NoizeHaptics.tap()
            model.applySaved(saved)
        } label: {
            SavedMixCard(name: saved.name, symbol: saved.symbol, colorHex: saved.colorHex,
                         subtitle: subtitle, isActive: isActive) {
                if !isEditing {
                    if isActive && model.isPlaying {
                        WaveBars(color: NoizeColor.playing, count: 3, barWidth: 3, maxHeight: 16, spacing: 3)
                            .frame(width: 32, height: 32)
                    } else {
                        Image(systemName: "play.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(NoizeColor.onAccent)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(NoizeColor.accent))
                    }
                }
            }
        }
        .buttonStyle(NoizePressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(saved.name). \(subtitle)")
        .accessibilityHint(isEditing ? "" : "Chạm hai lần để phát mix này")
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
    }
}

struct SavedMixRow_Previews: PreviewProvider {
    static var previews: some View {
        let model = PreviewData.model(.savedMixes)
        VStack(spacing: 8) {
            ForEach(model.savedMixes) { saved in
                SavedMixRow(saved: saved)
            }
        }
        .environmentObject(model)
        .padding(20)
        .background(AppBackground())
    }
}
