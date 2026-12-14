// Tab Nghe (docs/02 mục 6.1): lời chào, nút Phát, tên mix, lớp đang phát, bộ nhanh, hàng điều khiển.
// Không cuộn khi đủ chỗ; máy thấp thì tự chuyển sang ScrollView (ViewThatFits theo chiều dọc: cỡ thường → cỡ gọn → cuộn).

import SwiftUI
import NoizeCore

struct ListenView: View {
    @EnvironmentObject private var model: AppModel
    /// Cùng khóa với RootView để chuyển tab từ trong màn này.
    @SceneStorage("ui.tab") private var tabRaw: String = AppTab.listen.rawValue
    @State private var activeSheet: ListenSheet?

    private enum ListenSheet: Identifiable {
        case settings
        case timer
        case layer(UUID)
        case saveNew

        var id: String {
            switch self {
            case .settings: return "settings"
            case .timer: return "timer"
            case .saveNew: return "save-new"
            case .layer(let id): return "layer-\(id.uuidString)"
            }
        }
    }

    var body: some View {
        ZStack {
            AppBackground().ignoresSafeArea()
            // Cỡ thường → cỡ gọn → cuộn; mỗi bậc đều chừa chỗ cho thanh tab nổi (`\.tabContentInset` do RootView đặt).
            ViewThatFits(in: .vertical) {
                content(compact: false).noizeTabBottomInset()
                content(compact: true).noizeTabBottomInset()
                ScrollView(showsIndicators: false) { content(compact: true).noizeTabBottomInset() }
            }
        }
        #if DEBUG
        .task { ListenDebugHooks.runOnce(on: model) }   // không đổi model ngay trong lúc dựng view, kẻo giao diện không cập nhật
        #endif
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .settings:
                SettingsView()
            case .timer:
                QuickSleepTimerSheet(initialMinutes: model.settings.lastSleepMinutes ?? 45,
                                     initialFadeSeconds: model.sessionSpec?.fadeOutSeconds
                                        ?? model.settings.lastSleepFadeSeconds
                                        ?? Int(model.settings.defaultFadeOutSeconds))
            case .layer(let id):
                LayerSheet(layerID: id)
            case .saveNew:
                SaveMixSheet(mode: .new)
            }
        }
    }

    private func content(compact: Bool) -> some View {
        VStack(spacing: 0) {
            ListenHeaderView { activeSheet = .settings }
                .padding(.top, NoizeSpacing.sm)

            ModelPlayButton(isCompact: compact)
                .overlay { emptyMixTapCatcher }
                .frame(maxWidth: .infinity)
                .padding(.top, 14)

            ListenMixInfoView()
                .padding(.top, NoizeSpacing.sm)

            if model.isEditingSavedMix {
                ListenSaveChangesRow { activeSheet = .saveNew }
                    .padding(.top, NoizeSpacing.xxs)
            }

            if !model.mix.layers.isEmpty {
                SectionHeader("Đang phát")
                ListenLayerRow(onOpenLayer: { activeSheet = .layer($0) }, onAdd: { goToTab(.library) })
            }

            SectionHeader("Bộ nhanh", actionTitle: "Xem tất cả") { goToTab(.saved) }
            ListenSceneRow()

            ListenControlRow { activeSheet = .timer }
                .padding(.top, NoizeSpacing.lg)
        }
        .padding(.horizontal, NoizeSpacing.screen)
    }

    /// Mix trống: nút Phát tự không làm gì, nên bắt cú chạm để hiện thông báo `toast.emptyMix` (docs/01 R-F01-3).
    @ViewBuilder private var emptyMixTapCatcher: some View {
        if model.mix.layers.isEmpty {
            Color.clear
                .contentShape(Circle())
                .onTapGesture {
                    // TODO(contract): AppModel.play() nên tự đặt toast khi mix trống; xem docs/CONTRACT-CHANGES.md.
                    model.toast = "Chưa có âm nào. Chọn một âm trong tab Âm thanh hoặc một bộ âm."
                }
                .accessibilityHidden(true)
        }
    }

    private func goToTab(_ tab: AppTab) {
        withAnimation(NoizeMotion.standard) { tabRaw = tab.rawValue }
    }
}

struct ListenView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            ListenView().environmentObject(PreviewData.model(.threeLayersSleep))
            ListenView().environmentObject(PreviewData.model(.empty)).preferredColorScheme(.light)
            ListenView().environmentObject(PreviewData.model(.eightLayers))
        }
    }
}
