// SoundTile (docs/02 mục 4.3): ô âm trong lưới 3 cột. Bản thuần (`SoundTile`) nhận giá trị; `ModelSoundTile` nối sẵn AppModel.

import SwiftUI
import NoizeCore

struct SoundTile: View {
    var title: String
    var symbol: String
    var fallbackSymbol: String
    /// `SoundCategory.id` hoặc "imported".
    var categoryID: String
    /// id âm, dùng chọn ô màu của 9 tiếng ồn màu.
    var soundID: String = ""
    var isActive: Bool = false
    /// Âm lượng lớp 0…1 (chỉ hiện khi `isActive`).
    var volume: Double = 0
    var needsHeadphones: Bool = false
    /// Đủ 8 lớp và ô này chưa phát: mờ 0,45.
    var isDimmed: Bool = false
    var onTap: () -> Void
    var onPreview: (() -> Void)?
    var onDetail: (() -> Void)?

    @State private var isPressed = false

    private var color: Color { NoizeColor.category(categoryID) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: NoizeRadius.tile, style: .continuous)
        VStack(spacing: 9) {
            icon
            Text(title)
                .noizeFont(.callout)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .foregroundStyle(isActive ? NoizeColor.textPrimary : NoizeColor.tileText)
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, minHeight: NoizeSize.tileHeight)
        .background(shape.fill(isActive ? color.opacity(0.13) : NoizeColor.surface))
        .overlay(shape.strokeBorder(isActive ? color : NoizeColor.border, lineWidth: isActive ? 1.5 : 1))
        .shadow(color: isActive ? color.opacity(0.5) : .clear, radius: 12)
        .overlay(alignment: .topTrailing) {
            if isActive {
                WaveBars(color: color, count: 3, barWidth: 2.5, maxHeight: 11)
                    .padding(8)
            }
        }
        .overlay(alignment: .topLeading) {
            if needsHeadphones {
                Image(systemName: "headphones")
                    .font(.system(size: 11))
                    .foregroundStyle(NoizeColor.textSecondary)
                    .padding(8)
                    .accessibilityHidden(true)
            }
        }
        .overlay(alignment: .bottom) {
            if isActive {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(NoizeColor.track)
                        Capsule().fill(color).frame(width: proxy.size.width * CGFloat(min(1, max(0, volume))))
                    }
                }
                .frame(height: 3)
                .padding(.horizontal, 16)
                .padding(.bottom, 9)
                .accessibilityHidden(true)
            }
        }
        .opacity(isDimmed && !isActive ? 0.45 : 1)
        .scaleEffect(isPressed ? 0.96 : 1)
        .animation(NoizeMotion.press, value: isPressed)
        .noizeAnimation(NoizeMotion.standard, value: isActive)
        .contentShape(shape)
        .onTapGesture { onTap() }
        .onLongPressGesture(minimumDuration: 0.4, pressing: { isPressed = $0 }, perform: {
            guard onPreview != nil || onDetail != nil else { return }
            NoizeHaptics.press()
            onPreview?()
            onDetail?()
        })
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(isActive ? "Đang phát, âm lượng \(NoizeFormat.percent(volume))" : "Chưa phát")
        .accessibilityHint(isActive ? "Chạm hai lần để bỏ khỏi mix" : "Chạm hai lần để thêm vào mix")
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(named: "Nghe thử") { onPreview?() }
        .accessibilityAction(named: "Chi tiết") { onDetail?() }
    }

    @ViewBuilder private var icon: some View {
        if let swatch = NoizeColor.noiseSwatch(soundID: soundID), categoryID == "noise" {
            Circle()
                .fill(swatch)
                .overlay(Circle().strokeBorder(NoizeColor.swatchBorder, lineWidth: 1))
                .frame(width: NoizeSize.tileIcon, height: NoizeSize.tileIcon)
        } else {
            SymbolImage(name: symbol, fallback: fallbackSymbol)
                .font(.system(size: NoizeSize.tileIcon))
                .foregroundStyle(isActive ? color : NoizeColor.textSecondary)
                .frame(height: NoizeSize.tileIcon)
        }
    }

    /// Ô "+ Nhập âm" (viền nét đứt), dùng ở nhóm "Của bạn".
    static func importButton(isBusy: Bool = false, action: @escaping () -> Void) -> some View {
        ImportTile(isBusy: isBusy, action: action)
    }
}

private struct ImportTile: View {
    let isBusy: Bool
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: NoizeRadius.tile, style: .continuous)
        Button {
            NoizeHaptics.tap()
            action()
        } label: {
            VStack(spacing: 9) {
                if isBusy {
                    ProgressView().frame(height: NoizeSize.tileIcon)
                } else {
                    Image(systemName: "plus").font(.system(size: NoizeSize.tileIcon)).frame(height: NoizeSize.tileIcon)
                }
                Text(isBusy ? "Đang nhập…" : "Nhập âm").noizeFont(.callout)
            }
            .foregroundStyle(NoizeColor.textSecondary)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: NoizeSize.tileHeight)
            .overlay(shape.strokeBorder(NoizeColor.textSecondary, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
            .contentShape(shape)
        }
        .buttonStyle(NoizePressStyle())
        .disabled(isBusy)
        .accessibilityLabel("Nhập âm")
    }
}

/// SoundTile nối AppModel: trạng thái đang phát, âm lượng, mờ khi đủ 8 lớp; chạm gọi `toggleLayer`.
struct ModelSoundTile: View {
    @EnvironmentObject private var model: AppModel
    let sound: SoundDefinition
    var onDetail: (() -> Void)?

    var body: some View {
        let layer = model.mix.layers.first { $0.soundID == sound.id }
        SoundTile(
            title: sound.name, symbol: sound.symbol, fallbackSymbol: sound.fallbackSymbol,
            categoryID: sound.category, soundID: sound.id,
            isActive: layer != nil, volume: layer?.volume ?? 0,
            needsHeadphones: sound.needsHeadphones,
            isDimmed: !model.canAddLayer,
            onTap: {
                if layer == nil && !model.canAddLayer {
                    NoizeHaptics.warning()
                } else {
                    NoizeHaptics.tap()
                }
                model.toggleLayer(soundID: sound.id)
            },
            onPreview: { model.preview(soundID: sound.id) },
            onDetail: onDetail)
        .accessibilityIdentifier("sound.\(sound.id)")
    }
}

struct SoundTile_Previews: PreviewProvider {
    private struct Grid: View {
        var body: some View {
            let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)
            LazyVGrid(columns: columns, spacing: 10) {
                SoundTile(title: "Nâu", symbol: "waveform", fallbackSymbol: "waveform", categoryID: "noise", soundID: "brown", isActive: true, volume: 0.8, onTap: {})
                SoundTile(title: "Mưa nhẹ", symbol: "cloud.rain", fallbackSymbol: "cloud", categoryID: "rain", isActive: true, volume: 0.4, onTap: {})
                SoundTile(title: "Hồng", symbol: "waveform", fallbackSymbol: "waveform", categoryID: "noise", soundID: "pink", onTap: {})
                SoundTile(title: "Alpha binaural", symbol: "waveform.path.ecg", fallbackSymbol: "waveform", categoryID: "frequency", needsHeadphones: true, isDimmed: true, onTap: {})
                SoundTile(title: "Côn trùng đêm", symbol: "moon.stars", fallbackSymbol: "moon", categoryID: "nature", onTap: {})
                SoundTile.importButton {}
            }
            .padding(20)
            .background(AppBackground())
        }
    }

    static var previews: some View {
        Group {
            Grid().preferredColorScheme(.dark)
            Grid().preferredColorScheme(.light)
        }
    }
}
