// LayerSheet (docs/02 mục 6.3): bảng chỉnh một lớp. Mở từ khay trộn, tab Nghe (LayerChip), thẻ âm tần số.
// Lớp luôn lấy lại từ `model.mix.layers` theo id mỗi lần vẽ; lớp không còn thì tự đóng.
// Nơi mở sheet chỉ cần `.sheet(...) { LayerSheet(layerID: id) }`: sheet tự đặt nền, detent và nút kéo.

import SwiftUI
import NoizeCore

struct LayerSheet: View {
    let layerID: UUID

    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var hint: SoundHint?
    @State private var throttle = UpdateThrottle()
    /// Giá trị đang kéo của khối "Nhịp lặp" (hiện ngay khi kéo, trước khi model nhận lệnh).
    @State private var rhythmDrag: Double?

    init(layerID: UUID) {
        self.layerID = layerID
    }

    init(layer: LayerState) {
        self.layerID = layer.id
    }

    private var layer: LayerState? { model.mix.layers.first { $0.id == layerID } }

    var body: some View {
        ZStack {
            AppBackground().ignoresSafeArea()
            if let layer {
                content(for: layer)
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onAppear { if layer == nil { dismiss() } }
        .onChange(of: layer == nil) { gone in if gone { dismiss() } }
        .soundHintAlert($hint)
    }

    // MARK: Nội dung

    private func content(for layer: LayerState) -> some View {
        let sound = model.sound(for: layer)
        let look = model.appearance(for: layer)
        let tint = look.color
        return ScrollView {
            VStack(spacing: NoizeSpacing.sm) {
                HStack {
                    Spacer()
                    MixerSheetDoneButton { dismiss() }
                }
                .padding(.top, NoizeSpacing.xs)
                header(layer: layer, sound: sound, look: look)
                volumeCard(layer: layer, sound: sound, tint: tint)
                if let sound, let rhythm = rhythmParam(for: sound) {
                    rhythmCard(layer: layer, sound: sound, key: rhythm.key, spec: rhythm.spec, tint: tint)
                }
                if !(sound?.needsHeadphones ?? false) {
                    panCard(layer: layer, tint: tint)
                }
                cutCard(layer: layer, tint: tint)
                animateCard(layer: layer, tint: tint)
                if let sound, !otherParams(for: sound).isEmpty {
                    parameterCard(layer: layer, sound: sound, tint: tint)
                }
                notes(sound: sound)
                resetButton(sound: sound)
            }
            .padding(.horizontal, NoizeSpacing.screen)
            .padding(.bottom, NoizeSpacing.xl)
        }
    }

    // MARK: Đầu

    private func header(layer: LayerState, sound: SoundDefinition?, look: SoundAppearance) -> some View {
        let name = model.displayName(for: layer)
        return HStack(spacing: 12) {
            ZStack {
                Circle().fill(look.color.opacity(0.16))
                SymbolImage(name: look.symbol, fallback: look.fallbackSymbol)
                    .font(.system(size: 22)).foregroundStyle(look.color)
            }
            .frame(width: 44, height: 44)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).noizeFont(.title2).foregroundStyle(NoizeColor.textPrimary).lineLimit(2)
                Text(subtitle(layer: layer, sound: sound)).noizeFont(.body).foregroundStyle(NoizeColor.textSecondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            MixerRoundButton(symbol: layer.muted ? "speaker.slash.fill" : "speaker.slash",
                             label: layer.muted ? "Bật tiếng" : "Tắt tiếng", isOn: layer.muted) {
                model.updateLayer(id: layerID) { $0.muted.toggle() }
            }
            ConfirmButton(dialogTitle: "Bỏ lớp \(name)?", confirmLabel: "Bỏ lớp") {
                model.removeLayer(id: layerID)
                dismiss()
            } label: {
                MixerRoundIcon(symbol: "trash", tint: NoizeColor.error)
            }
            .accessibilityLabel("Bỏ lớp \(name)")
        }
    }

    private func subtitle(layer: LayerState, sound: SoundDefinition?) -> String {
        if let importedID = layer.importedID {
            let seconds = model.importedSounds.first { $0.id == importedID }?.durationSeconds ?? 0
            let total = Int(seconds.rounded())
            return "Âm của bạn · \(total / 60):" + String(format: "%02d", total % 60)
        }
        guard let sound else { return "" }
        return model.category(for: sound)?.name ?? ""
    }

    // MARK: Các thẻ

    private func volumeCard(layer: LayerState, sound: SoundDefinition?, tint: Color) -> some View {
        let maximum = LayerVolumeLimit.maximum(for: sound)
        return card("Âm lượng", value: NoizeFormat.percent(layer.volume)) {
            NoizeSlider(value: Binding(get: { layer.volume }, set: { model.setLayerVolume(id: layerID, volume: $0) }),
                        range: 0...maximum, step: 0.01,
                        detents: stride(from: 0.1, through: 0.9, by: 0.1).filter { $0 <= maximum },
                        tint: tint, accessibilityLabel: "Âm lượng", valueText: { NoizeFormat.percent($0) })
            if maximum < 1 {
                Text("Âm tần số tối đa \(NoizeFormat.percent(maximum)) để bảo vệ tai.")
                    .noizeFont(.caption).foregroundStyle(NoizeColor.textSecondary)
            }
        }
    }

    private func panCard(layer: LayerState, tint: Color) -> some View {
        card("Trái phải", value: panText(layer.pan)) {
            NoizeSlider(value: Binding(get: { layer.pan }, set: { newValue in
                            let snapped = abs(newValue) < 0.05 ? 0 : newValue
                            guard snapped != layer.pan else { return }
                            model.updateLayer(id: layerID) { $0.pan = snapped }
                        }),
                        range: -1...1, step: 0.01, detents: [0], tint: tint,
                        accessibilityLabel: "Trái phải", valueText: { panText($0) })
            HStack {
                Text("Trái")
                Spacer()
                if layer.pan != 0 {
                    Button("Về giữa") {
                        NoizeHaptics.tap()
                        model.updateLayer(id: layerID) { $0.pan = 0 }
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(NoizeColor.accent)
                }
                Spacer()
                Text("Phải")
            }
            .noizeFont(.caption).foregroundStyle(NoizeColor.textSecondary)
        }
    }

    private func panText(_ pan: Double) -> String {
        if abs(pan) < 0.005 { return "Giữa" }
        return pan < 0 ? "Trái \(NoizeFormat.percent(-pan))" : "Phải \(NoizeFormat.percent(pan))"
    }

    private func cutCard(layer: LayerState, tint: Color) -> some View {
        card("Tông riêng") {
            VStack(alignment: .leading, spacing: 2) {
                valueRow("Cắt trầm", NoizeFormat.lowCut(layer.lowCutHz))
                NoizeSlider(value: Binding(get: { layer.lowCutHz }, set: { setLowCut($0, layer: layer) }),
                            range: 20...2_000, step: 1, scale: .logarithmic, tint: tint, isCompact: true,
                            accessibilityLabel: "Cắt trầm", valueText: { NoizeFormat.lowCut($0) })
            }
            VStack(alignment: .leading, spacing: 2) {
                valueRow("Cắt chói", NoizeFormat.highCut(layer.highCutHz))
                NoizeSlider(value: Binding(get: { layer.highCutHz }, set: { setHighCut($0, layer: layer) }),
                            range: 200...20_000, step: 10, scale: .logarithmic, tint: tint, isCompact: true,
                            accessibilityLabel: "Cắt chói", valueText: { NoizeFormat.highCut($0) })
            }
        }
    }

    private func setLowCut(_ newValue: Double, layer: LayerState) {
        let result = CutFilterRules.settingLow(newValue, high: layer.highCutHz, lowRange: 20...2_000, highRange: 200...20_000)
        guard result.low != layer.lowCutHz || result.high != layer.highCutHz else { return }
        model.updateLayer(id: layerID) { $0.lowCutHz = result.low; $0.highCutHz = result.high }
    }

    private func setHighCut(_ newValue: Double, layer: LayerState) {
        let result = CutFilterRules.settingHigh(newValue, low: layer.lowCutHz, lowRange: 20...2_000, highRange: 200...20_000)
        guard result.low != layer.lowCutHz || result.high != layer.highCutHz else { return }
        model.updateLayer(id: layerID) { $0.lowCutHz = result.low; $0.highCutHz = result.high }
    }

    private func animateCard(layer: LayerState, tint: Color) -> some View {
        card("Độ sống", value: layer.animate <= 0 ? "Tắt" : NoizeFormat.percent(layer.animate)) {
            NoizeSlider(value: Binding(get: { layer.animate }, set: { newValue in
                            model.updateLayer(id: layerID) { $0.animate = newValue }
                        }),
                        range: 0...1, step: 0.01, tint: tint, accessibilityLabel: "Độ sống",
                        valueText: { $0 <= 0 ? "Tắt" : NoizeFormat.percent($0) })
            Text("Âm tự lên xuống nhẹ theo thời gian cho tự nhiên.")
                .noizeFont(.caption).foregroundStyle(NoizeColor.textSecondary)
        }
    }

    private func parameterCard(layer: LayerState, sound: SoundDefinition, tint: Color) -> some View {
        let resolved = model.catalog.resolvedParams(for: sound, overrides: layer.params)
        let specs = otherParams(for: sound)
        return card("Thông số riêng") {
            ForEach(specs, id: \.key) { item in
                let current = resolved[item.key] ?? item.spec.defaultValue
                VStack(alignment: .leading, spacing: 4) {
                    LayerParameterRow(key: item.key, spec: item.spec, value: current, tint: tint,
                                      onChange: { newValue in
                                          throttle.submit { applyParameter(item.key, newValue, old: current, sound: sound, resolved: resolved) }
                                      },
                                      onEditingEnded: { throttle.flush() },
                                      onClamp: { model.toast = $0 })
                    if sound.variant == "binaural", item.key == "carrierHz", current > 1_500 {
                        Text("Binaural nghe rõ nhất khi tần số nền dưới 1.500 Hz.")
                            .noizeFont(.caption).foregroundStyle(NoizeColor.warning)
                    }
                }
            }
        }
    }

    // MARK: Nhịp lặp (chuông, cồng, chuông gió)

    /// Tham số quyết định chuông kêu thưa hay dày: `interval` của engine bell (Chuông xoay, Chuông chùa, Cồng),
    /// `wind` của engine chimes (Chuông gió, Chuông tre). Hiện riêng trong khối "Nhịp lặp" ngay dưới Âm lượng.
    private func rhythmParam(for sound: SoundDefinition) -> (key: String, spec: ParamSpec)? {
        let key: String
        switch sound.engine {
        case "bell": key = "interval"
        case "chimes": key = "wind"
        default: return nil
        }
        return model.catalog.exposedParams(for: sound).first { $0.key == key }
    }

    /// Các tham số còn lại cho khối "Thông số riêng".
    private func otherParams(for sound: SoundDefinition) -> [(key: String, spec: ParamSpec)] {
        let rhythmKey = rhythmParam(for: sound)?.key
        return model.catalog.exposedParams(for: sound).filter { $0.key != rhythmKey }
    }

    @ViewBuilder
    private func rhythmCard(layer: LayerState, sound: SoundDefinition, key: String, spec: ParamSpec, tint: Color) -> some View {
        let resolved = model.catalog.resolvedParams(for: sound, overrides: layer.params)
        let current = rhythmDrag ?? resolved[key] ?? spec.defaultValue
        let submit: (Double) -> Void = { newValue in
            throttle.submit { model.setLayerParameter(id: layerID, key: key, value: newValue) }
        }
        if key == "interval" {
            card("Nhịp lặp", value: Self.perMinuteText(seconds: current)) {
                HzStepper(value: Binding(get: { current }, set: { newValue in
                              submit(newValue)
                              throttle.flush()
                          }),
                          range: spec.min...spec.max,
                          step: spec.step ?? 0.5,
                          onClamp: { model.toast = $0 },
                          unit: "giây",
                          title: "Lặp lại mỗi",
                          spokenUnit: "giây",
                          maxRepeatStep: 5)
                NoizeSlider(value: Binding(get: { current }, set: { newValue in
                                rhythmDrag = newValue
                                submit(newValue)
                            }),
                            range: spec.min...spec.max,
                            step: spec.step,
                            scale: .logarithmic,
                            tint: tint,
                            isCompact: true,
                            onEditingChanged: { editing in
                                if !editing {
                                    rhythmDrag = nil
                                    throttle.flush()
                                }
                            },
                            accessibilityLabel: "Lặp lại mỗi",
                            valueText: { "\(NoizeFormat.hzNumber($0)) giây" })
                Text("Thời gian giữa hai lần gõ, mỗi lần lệch nhẹ cho tự nhiên. Mặc định gõ lại khi tiếng ngân vừa tắt.")
                    .noizeFont(.caption).foregroundStyle(NoizeColor.textSecondary)
            }
        } else {
            card("Nhịp chuông") {
                LayerParameterRow(key: key, spec: spec, value: resolved[key] ?? spec.defaultValue, tint: tint,
                                  onChange: { submit($0) },
                                  onEditingEnded: { throttle.flush() },
                                  onClamp: { model.toast = $0 })
                Text("Gió càng mạnh, chuông kêu càng dày; gió nhẹ thì thỉnh thoảng mới ngân.")
                    .noizeFont(.caption).foregroundStyle(NoizeColor.textSecondary)
            }
        }
    }

    /// "≈ 3,1 lần/phút" (dưới 60 giây) hoặc "≈ 1 lần/1,5 phút".
    static func perMinuteText(seconds: Double) -> String {
        guard seconds > 0 else { return "" }
        if seconds <= 60 {
            return "≈ \(NoizeFormat.hzNumber((600 / seconds).rounded() / 10)) lần/phút"
        }
        return "≈ 1 lần/\(NoizeFormat.hzNumber((seconds / 6).rounded() / 10)) phút"
    }

    /// Ghi một tham số; với engine `tone` giữ nhịp không lớn hơn nửa tần số nền (R-F06 biên) và nhắc khi vượt 8 000 Hz.
    private func applyParameter(_ key: String, _ requested: Double, old: Double, sound: SoundDefinition, resolved: [String: Double]) {
        var value = requested
        if sound.engine == "tone" {
            if key == "beatHz" {
                let limit = (resolved["carrierHz"] ?? 432) / 2
                if value > limit {
                    value = limit
                    model.toast = "Đã đưa về giới hạn cho phép: \(NoizeFormat.hz(limit))"
                }
            } else if key == "carrierHz", let beat = resolved["beatHz"], beat > value / 2, sound.variant != "pure" {
                model.setLayerParameter(id: layerID, key: "beatHz", value: value / 2)
                model.toast = "Đã đưa về giới hạn cho phép: \(NoizeFormat.hz(value / 2))"
            }
        }
        model.setLayerParameter(id: layerID, key: key, value: value)
        if key == "carrierHz", let shown = SoundHintCenter.hint(carrierFrom: old, to: value, model: model) {
            hint = shown
        }
    }

    // MARK: Ghi chú và đặt lại

    @ViewBuilder
    private func notes(sound: SoundDefinition?) -> some View {
        if let sound {
            let text = sound.needsHeadphones ? sound.description + " Cần tai nghe." : sound.description
            Text(text)
                .noizeFont(.caption).foregroundStyle(NoizeColor.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, NoizeSpacing.xxs)
        }
    }

    private func resetButton(sound: SoundDefinition?) -> some View {
        Button {
            NoizeHaptics.tap()
            let volume = sound?.defaultVolume ?? 0.5
            model.updateLayer(id: layerID) { layer in
                layer.volume = volume
                layer.pan = 0
                layer.muted = false
                layer.lowCutHz = 20
                layer.highCutHz = 20_000
                layer.animate = 0
                layer.params = [:]
            }
        } label: {
            Text("Đặt lại lớp này")
                .noizeFont(.bodyStrong).foregroundStyle(NoizeColor.accent)
                .frame(maxWidth: .infinity, minHeight: NoizeSize.hitTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Thành phần nhỏ

    private func card<Content: View>(_ title: String, value: String? = nil, @ViewBuilder content: @escaping () -> Content) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: NoizeSpacing.xs) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).noizeFont(.headline).foregroundStyle(NoizeColor.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    if let value {
                        Text(value).noizeFont(.bodyStrong).monospacedDigit().foregroundStyle(NoizeColor.textSecondary)
                    }
                }
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func valueRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).noizeFont(.bodyStrong).foregroundStyle(NoizeColor.textPrimary)
            Spacer(minLength: 8)
            Text(value).noizeFont(.caption).monospacedDigit().foregroundStyle(NoizeColor.textSecondary)
        }
    }
}

struct LayerSheet_Previews: PreviewProvider {
    private struct Host: View {
        let model: AppModel
        var body: some View {
            if let id = model.mix.layers.first?.id {
                LayerSheet(layerID: id).environmentObject(model)
            }
        }
    }

    static var previews: some View {
        Group {
            Host(model: PreviewData.model(.threeLayersSleep))
            Host(model: PreviewData.model(.threeLayersSleep)).preferredColorScheme(.light)
        }
    }
}
