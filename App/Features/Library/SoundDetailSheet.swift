// SoundDetailSheet (docs/02 mục 6.2 bước 7): chi tiết một âm, nghe thử 6 giây, thêm hoặc bỏ khỏi mix.
// Mở khi giữ lâu một ô âm; lúc đó engine đã bắt đầu nghe thử nên sheet mở ra với `startsPreviewing = true`.

import SwiftUI
import NoizeCore

struct SoundDetailSheet: View {
    let sound: SoundDefinition
    var startsPreviewing = false
    var onHint: (SoundHint) -> Void = { _ in }

    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var previewStart: Date?
    @State private var previewToken = 0

    private static let previewSeconds = 6.0

    private var categoryColor: Color { NoizeColor.category(sound.category) }
    private var isActive: Bool { model.isActive(soundID: sound.id) }

    var body: some View {
        ZStack {
            AppBackground().ignoresSafeArea()
            ScrollView {
                VStack(spacing: NoizeSpacing.md) {
                    HStack {
                        Spacer()
                        MixerSheetDoneButton { dismiss() }
                    }
                    .padding(.top, NoizeSpacing.xs)

                    headerBlock

                    Text(sound.description)
                        .noizeFont(.body).foregroundStyle(NoizeColor.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if sound.needsHeadphones {
                        MixerWarningBanner(text: "Cần tai nghe để nghe nhịp binaural.", symbol: "headphones")
                    }

                    previewButton
                    mainButton
                }
                .padding(.horizontal, NoizeSpacing.screen)
                .padding(.bottom, NoizeSpacing.xl)
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onAppear {
            if startsPreviewing { beginPreviewTimer() }
        }
        .onDisappear { model.stopPreview() }
    }

    // MARK: Đầu

    private var headerBlock: some View {
        VStack(spacing: NoizeSpacing.xs) {
            ZStack {
                Circle().fill(categoryColor.opacity(0.16))
                SymbolImage(name: sound.symbol, fallback: sound.fallbackSymbol)
                    .font(.system(size: 30)).foregroundStyle(categoryColor)
            }
            .frame(width: 64, height: 64)
            .accessibilityHidden(true)
            Text(sound.name).noizeFont(.title2).foregroundStyle(NoizeColor.textPrimary)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(model.catalog.category(sound.category)?.name ?? "")
                .noizeFont(.callout).foregroundStyle(categoryColor)
                .padding(.horizontal, 12).frame(height: 28)
                .background(Capsule().fill(categoryColor.opacity(0.14)))
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Nghe thử

    private var previewButton: some View {
        Button {
            NoizeHaptics.tap()
            if previewStart != nil {
                stopPreviewTimer()
                model.stopPreview()
            } else {
                model.preview(soundID: sound.id)
                beginPreviewTimer()
            }
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    if let start = previewStart {
                        TimelineView(.animation(minimumInterval: 1.0 / 15.0)) { context in
                            let progress = min(1, max(0, context.date.timeIntervalSince(start) / Self.previewSeconds))
                            ZStack {
                                Circle().stroke(NoizeColor.ringTrack, lineWidth: 3)
                                Circle().trim(from: 0, to: progress)
                                    .stroke(NoizeColor.playing, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                                    .rotationEffect(.degrees(-90))
                            }
                        }
                        Image(systemName: "stop.fill").font(.system(size: 10)).foregroundStyle(NoizeColor.playing)
                    } else {
                        Image(systemName: "play.fill").font(.system(size: 12)).foregroundStyle(NoizeColor.textPrimary)
                    }
                }
                .frame(width: 26, height: 26)
                Text(previewStart == nil ? "Nghe thử" : "Dừng")
                    .noizeFont(.bodyStrong)
                    .foregroundStyle(previewStart == nil ? NoizeColor.textPrimary : NoizeColor.playing)
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(RoundedRectangle(cornerRadius: NoizeRadius.button, style: .continuous).fill(NoizeColor.surface))
            .overlay(RoundedRectangle(cornerRadius: NoizeRadius.button, style: .continuous)
                .strokeBorder(previewStart == nil ? NoizeColor.border : NoizeColor.playing.opacity(0.6), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(NoizePressStyle())
        .accessibilityLabel(previewStart == nil ? "Nghe thử" : "Dừng nghe thử")
    }

    private func beginPreviewTimer() {
        previewStart = Date()
        previewToken += 1
        let token = previewToken
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(Self.previewSeconds * 1_000_000_000))
            if previewToken == token { previewStart = nil }
        }
    }

    private func stopPreviewTimer() {
        previewToken += 1
        previewStart = nil
    }

    // MARK: Thêm vào mix

    private var mainButton: some View {
        Button {
            let wasActive = isActive
            if !wasActive && !model.canAddLayer { NoizeHaptics.warning() } else { NoizeHaptics.tap() }
            model.toggleLayer(soundID: sound.id)
            if !wasActive, model.isActive(soundID: sound.id),
               let hint = SoundHintCenter.hint(afterAdding: sound, model: model) {
                onHint(hint)
            }
            dismiss()
        } label: {
            Text(isActive ? "Bỏ khỏi mix" : "Thêm vào mix")
                .noizeFont(.bodyStrong).foregroundStyle(NoizeColor.onAccent)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(RoundedRectangle(cornerRadius: NoizeRadius.button, style: .continuous).fill(NoizeColor.accent))
                .opacity(!isActive && !model.canAddLayer ? 0.5 : 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(NoizePressStyle())
    }
}

struct SoundDetailSheet_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            SoundDetailSheet(sound: PreviewData.sound("binaural_alpha") ?? PreviewData.catalog.sounds[0])
                .environmentObject(PreviewData.model(.threeLayersSleep))
            SoundDetailSheet(sound: PreviewData.sound("rain_light") ?? PreviewData.catalog.sounds[0])
                .environmentObject(PreviewData.model(.empty))
                .preferredColorScheme(.light)
        }
    }
}
