// Gallery hiện mọi component và trạng thái. Chỉ có ở bản Debug.
// Mở bằng tham số chạy `-noizeGallery` (RootView hiện gallery thay app).

#if DEBUG
import SwiftUI
import NoizeCore

struct DesignSystemGallery: View {
    @StateObject private var model = PreviewData.model(.threeLayersSleep)
    @State private var dark = true
    @State private var volume = 0.7
    @State private var hz = 432.0
    @State private var chip = "Tất cả"
    @State private var segment = "Nâng cao"
    @State private var tab = AppTab.listen

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Design System").noizeFont(.title1).foregroundStyle(NoizeColor.textPrimary)
                    Spacer()
                    Toggle("Tối", isOn: $dark).labelsHidden()
                }
                .padding(.top, 12)

                SectionHeader("Màu nhóm")
                HStack(spacing: 6) {
                    ForEach(model.catalog.categories) { category in
                        Circle().fill(NoizeColor.category(category.id)).frame(width: 22, height: 22)
                    }
                }

                SectionHeader("PlayButton")
                HStack {
                    PlayButton(isPlaying: false, progress: nil, mixTitle: "Ngủ sâu") {}
                    PlayButton(isPlaying: true, progress: 0.4, mixTitle: "Ngủ sâu") {}
                }
                .scaleEffect(0.7).frame(height: 190)

                SectionHeader("TimerRing")
                HStack {
                    TimerRing(progress: 0.4, style: .focus, timeText: "18:20", phaseLabel: "Tập trung",
                              subtitle: "Chu kỳ 2/4", accessibilitySummary: "Tập trung, còn 18 phút 20 giây", diameter: 160)
                    TimerRing(progress: 0.7, style: .sleep, timeText: "42:18", phaseLabel: "Còn lại",
                              subtitle: nil, accessibilitySummary: "Còn 42 phút", diameter: 160)
                }

                SectionHeader("SoundTile")
                let columns = Array(repeating: GridItem(.flexible(), spacing: NoizeSpacing.gutter), count: 3)
                LazyVGrid(columns: columns, spacing: NoizeSpacing.gutter) {
                    ForEach(Array(model.catalog.sounds.prefix(5))) { sound in
                        ModelSoundTile(sound: sound)
                    }
                    SoundTile.importButton {}
                }

                SectionHeader("LayerChip")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: NoizeSpacing.gutter) {
                        ForEach(model.mix.layers) { layer in ModelLayerChip(layer: layer) {} }
                    }
                }

                SectionHeader("LayerRow")
                ForEach(model.mix.layers) { layer in ModelLayerRow(layer: layer) {} }

                SectionHeader("SceneCard")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(model.scenes.prefix(4)) { scene in ModelSceneCard(scene: scene) }
                    }
                }
                if let scene = model.scenes.first {
                    SceneCard(scene: scene, size: .regular, summary: "Nâu + Mưa nhẹ") {}
                }

                SectionHeader("NoizeSlider")
                NoizeSlider(value: $volume, step: 0.01, accessibilityLabel: "Âm lượng", valueText: { NoizeFormat.percent($0) })

                SectionHeader("HzStepper")
                HzStepper(value: $hz)
                NoizeSlider(value: $hz, range: 20...20_000, scale: .logarithmic,
                            accessibilityLabel: "Tần số", valueText: { NoizeFormat.hz($0) })

                SectionHeader("FilterChip")
                FilterChipRow(items: ["Tất cả", "Tiếng ồn màu", "Mưa", "Nước", "Của bạn"], selection: $chip) { $0 }

                SectionHeader("NoizeSegmentedControl")
                NoizeSegmentedControl(items: ["Đơn giản", "Nâng cao"], selection: $segment) { $0 }

                SectionHeader("GlassCard + ConfirmButton")
                GlassCard {
                    HStack {
                        Text("Mix hiện tại").noizeFont(.headline).foregroundStyle(NoizeColor.textPrimary)
                        Spacer()
                        ConfirmButton(dialogTitle: "Bỏ hết các lớp?", confirmLabel: "Bỏ hết") {
                            model.clearMix()
                        } label: {
                            Text("Xóa hết").noizeFont(.bodyStrong).foregroundStyle(NoizeColor.error)
                                .frame(minHeight: NoizeSize.hitTarget)
                        }
                    }
                }

                SectionHeader("MiniPlayerBar")
                MiniPlayerBar(title: "Ngủ sâu", subtitle: "Còn lại · còn 42:18", isPlaying: true, onToggle: {}, onOpen: {})
                    .padding(.horizontal, -14)

                SectionHeader("FloatingTabBar")
                FloatingTabBar(selection: $tab).padding(.horizontal, -18).padding(.bottom, -12)

                SectionHeader("Toast")
                Button { model.toast = "Đã lưu “Ngủ sâu”" } label: {
                    Text("Hiện toast").noizeFont(.bodyStrong).foregroundStyle(NoizeColor.accent)
                        .frame(minHeight: NoizeSize.hitTarget)
                }

                SectionHeader("Chữ")
                VStack(alignment: .leading, spacing: 6) {
                    Text("432 Hz").noizeFont(.hz)
                    Text("Tiêu đề 1").noizeFont(.title1)
                    Text("Tiêu đề 2").noizeFont(.title2)
                    Text("Headline").noizeFont(.headline)
                    Text("Nội dung body").noizeFont(.body)
                    Text("Callout").noizeFont(.callout)
                    Text("Caption").noizeFont(.caption)
                }
                .foregroundStyle(NoizeColor.textPrimary)

                Spacer(minLength: 120)
            }
            .padding(.horizontal, NoizeSpacing.screen)
        }
        .background(AppBackground().ignoresSafeArea())
        .overlay(ToastHost())
        .environmentObject(model)
        .preferredColorScheme(dark ? .dark : .light)
    }
}

struct DesignSystemGallery_Previews: PreviewProvider {
    static var previews: some View {
        DesignSystemGallery()
    }
}
#endif
