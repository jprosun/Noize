// Tab Tần số (docs/02 mục 6.4): chế độ Đơn giản / Nâng cao cho EQ cả mix, mẫu EQ, và các âm tần số
// (đơn tần, binaural, isochronic, Solfeggio) là lớp của mix. Chỉ đọc và gọi AppModel.

import SwiftUI
import NoizeCore

private enum FrequencyMode: String, CaseIterable, Hashable {
    case simple, advanced

    var title: String { self == .simple ? "Đơn giản" : "Nâng cao" }
}

private enum EQPresetItem: Hashable {
    case custom
    case preset(EQPreset)

    var title: String {
        switch self {
        case .custom: return "Tùy chỉnh"
        case .preset(let preset): return preset.name
        }
    }
}

private struct FrequencySheetTarget: Identifiable {
    let id: UUID
}

struct FrequencyView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("ui.frequencyMode") private var modeRaw = FrequencyMode.simple.rawValue

    @State private var selectedBand: Int?
    @State private var isVisible = false
    @State private var hint: SoundHint?
    @State private var layerTarget: FrequencySheetTarget?
    @State private var metrics = ContainerMetrics()

    private var mode: FrequencyMode { FrequencyMode(rawValue: modeRaw) ?? .simple }
    private var modeBinding: Binding<FrequencyMode> {
        Binding(get: { mode }, set: { modeRaw = $0.rawValue })
    }
    private var eq: EQSettings { model.mix.eq }

    private var bottomClearance: CGFloat {
        TabBarClearance.scrollPadding(extra: model.mix.layers.isEmpty ? 0 : TabBarClearance.miniPlayer,
                                      safeAreaBottom: metrics.safeBottom)
    }

    var body: some View {
        ZStack {
            AppBackground().ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    NoizeSegmentedControl(items: FrequencyMode.allCases, selection: modeBinding) { $0.title }
                        .padding(.top, 14)
                    Group {
                        if mode == .simple { simpleCard } else { advancedSection }
                    }
                    .padding(.top, NoizeSpacing.sm)
                    presetRow
                    toneSection
                }
                .padding(.horizontal, NoizeSpacing.screen)
                .padding(.top, NoizeSpacing.sm)
                .padding(.bottom, bottomClearance)
            }
        }
        .trackContainerMetrics($metrics)
        .onAppear {
            isVisible = true
            updateSpectrum()
        }
        .onDisappear {
            isVisible = false
            updateSpectrum()
        }
        .onChange(of: scenePhase) { _ in updateSpectrum() }
        .onChange(of: modeRaw) { _ in updateSpectrum() }
        .sheet(item: $layerTarget) { target in
            LayerSheet(layerID: target.id)
        }
        .background(Color.clear.soundHintAlert($hint))
    }

    /// Phổ chỉ chạy khi tab đang hiện, app ở trước, và chế độ Nâng cao (nơi vẽ phổ).
    private func updateSpectrum() {
        model.setSpectrumVisible(isVisible && scenePhase == .active && mode == .advanced)
    }

    private func applyEdit(_ edit: EQEdit) {
        model.updateEQ { $0 = $0.applying(edit) }
    }

    // MARK: Đầu trang

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Áp lên cả mix · \(model.mix.title)")
                    .noizeFont(.eyebrow).foregroundStyle(NoizeColor.textSecondary).lineLimit(1)
                Text("Tần số").noizeFont(.title1).foregroundStyle(NoizeColor.textPrimary)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 8)
            ConfirmButton(dialogTitle: "Đặt lại tần số về phẳng?", confirmLabel: "Đặt lại") {
                selectedBand = nil
                model.resetEQ()
            } label: {
                MixerRoundIcon(symbol: "arrow.counterclockwise")
            }
            .accessibilityLabel("Đặt lại tần số")
        }
    }

    // MARK: Chế độ Đơn giản

    private var simpleCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: NoizeSpacing.sm) {
                EQGraph(eq: eq, isMini: true, selectedBand: .constant(nil))
                    .accessibilityHidden(true)
                tiltControl
                highCutControl
                if eq.bands.contains(where: { $0 != 0 }) {
                    HStack(spacing: 6) {
                        Image(systemName: "info.circle").font(.system(size: 13))
                        Text("Đang có chỉnh 10 dải ở chế độ Nâng cao.").noizeFont(.caption)
                    }
                    .foregroundStyle(NoizeColor.textSecondary)
                }
            }
        }
    }

    private var tiltControl: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text("Màu âm").noizeFont(.bodyStrong).foregroundStyle(NoizeColor.textPrimary)
                Spacer(minLength: 8)
                Text(Self.tiltText(eq.tilt)).noizeFont(.caption).monospacedDigit().foregroundStyle(NoizeColor.textSecondary)
            }
            NoizeSlider(value: Binding(get: { eq.tilt }, set: { newValue in
                            let snapped = abs(newValue) <= 0.05 ? 0 : newValue
                            guard snapped != eq.tilt else { return }
                            model.updateEQ { $0.tilt = snapped }
                        }),
                        range: -1...1, step: 0.05, detents: [0], isCompact: true,
                        accessibilityLabel: "Màu âm", valueText: { Self.tiltText($0) })
            HStack {
                Text("Trầm ấm")
                Spacer()
                Text("Cân bằng")
                Spacer()
                Text("Sáng rõ")
            }
            .noizeFont(.caption).foregroundStyle(NoizeColor.textSecondary)
        }
    }

    /// "Cân bằng", "Trầm 30%", "Sáng 30%" (R-F05-2).
    private static func tiltText(_ tilt: Double) -> String {
        if abs(tilt) < 0.005 { return "Cân bằng" }
        return tilt < 0 ? "Trầm \(NoizeFormat.percent(-tilt))" : "Sáng \(NoizeFormat.percent(tilt))"
    }

    private var highCutControl: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text("Cắt chói").noizeFont(.bodyStrong).foregroundStyle(NoizeColor.textPrimary)
                Spacer(minLength: 8)
                Text(NoizeFormat.highCut(eq.highCutHz)).noizeFont(.caption).monospacedDigit().foregroundStyle(NoizeColor.textSecondary)
            }
            NoizeSlider(value: Binding(get: { eq.highCutHz }, set: { newValue in
                            let next = eq.applying(.highCut((newValue / 10).rounded() * 10))
                            guard next.highCutHz != eq.highCutHz || next.lowCutHz != eq.lowCutHz else { return }
                            applyEdit(.highCut((newValue / 10).rounded() * 10))
                        }),
                        range: 1_000...20_000, step: 10, scale: .logarithmic, isCompact: true,
                        accessibilityLabel: "Cắt chói", valueText: { NoizeFormat.highCut($0) })
        }
    }

    // MARK: Chế độ Nâng cao

    private var advancedSection: some View {
        VStack(alignment: .leading, spacing: NoizeSpacing.sm) {
            EQGraph(eq: eq, spectrum: model.spectrum, selectedBand: $selectedBand, onEdit: applyEdit)
            if model.mix.layers.isEmpty {
                Text("Thêm âm để thấy phổ đang phát.")
                    .noizeFont(.caption).foregroundStyle(NoizeColor.textSecondary)
            }
            EQBandEditor(eq: eq, selectedBand: selectedBand, onEdit: applyEdit)
        }
    }

    // MARK: Mẫu EQ

    private var presetRow: some View {
        let matching = EQPresets.matching(eq)
        let items: [EQPresetItem] = (matching == nil ? [.custom] : []) + EQPresets.all.map { .preset($0) }
        let selection = Binding<EQPresetItem>(
            get: { matching.map { .preset($0) } ?? .custom },
            set: { item in
                guard case .preset(let preset) = item else { return }
                applyPreset(preset)
            })
        return FilterChipRow(items: items, selection: selection) { $0.title }
            .padding(.top, NoizeSpacing.sm)
    }

    private func applyPreset(_ preset: EQPreset) {
        model.updateEQ { current in
            let notch = current.notch
            current = preset.settings
            current.notch = notch
        }
    }

    // MARK: Âm tần số

    private var toneSection: some View {
        VStack(alignment: .leading, spacing: NoizeSpacing.sm) {
            SectionHeader("Âm tần số")
                .padding(.bottom, -NoizeSpacing.xs)
            Text("Các âm này là lớp trong mix, tính vào giới hạn 8 lớp.")
                .noizeFont(.caption).foregroundStyle(NoizeColor.textSecondary)
            PureToneCard(onHint: { hint = $0 }, onOpenLayer: { layerTarget = FrequencySheetTarget(id: $0) })
            BinauralCard(onHint: { hint = $0 })
            IsochronicCard(onHint: { hint = $0 })
            SolfeggioCard(onHint: { hint = $0 })
            Text("Nghiên cứu về tác dụng của nhịp binaural và tần số Solfeggio chưa thống nhất. Hãy dùng như âm nền thư giãn.")
                .noizeFont(.caption).foregroundStyle(NoizeColor.textSecondary)
                .padding(.top, NoizeSpacing.xxs)
        }
    }
}

struct FrequencyView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            FrequencyView().environmentObject(PreviewData.model(.threeLayersSleep))
            FrequencyView().environmentObject(PreviewData.model(.empty)).preferredColorScheme(.light)
        }
    }
}
