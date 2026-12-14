// RootView (docs/02 mục 5): AppBackground → TabView 5 tab → MiniPlayerBar + FloatingTabBar (overlay) → ToastHost,
// cùng lớp phủ Lần đầu mở và Màn hình ngủ.

import SwiftUI
import NoizeCore

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @SceneStorage("ui.tab") private var tabRaw: String = AppTab.listen.rawValue
    @State private var keyboardVisible = false

    private var tab: AppTab { AppTab(rawValue: tabRaw) ?? .listen }
    /// Dựng từ `$tabRaw` (không bắt `self`): nếu bắt bản sao cũ của RootView thì thanh tab đọc giá trị cũ và không đổi mục đang chọn.
    private var tabSelection: Binding<AppTab> {
        Binding(get: { tab }, set: { tabRaw = $0.rawValue })
    }

    /// Mini player chỉ hiện ở tab Tần số, Phiên, Đã lưu và khi mix có lớp (docs/02 mục 4.10).
    private func showsMiniPlayer(on tab: AppTab) -> Bool {
        let eligible: Set<AppTab> = [.frequency, .sessions, .saved]
        return eligible.contains(tab) && !model.mix.layers.isEmpty
    }

    private var showsMiniPlayer: Bool { showsMiniPlayer(on: tab) }

    /// Đệm dưới của nội dung một tab (0 khi bàn phím mở và thanh tab ẩn).
    private func contentInset(for tab: AppTab, homeInset: CGFloat) -> CGFloat {
        keyboardVisible ? 0 : TabBarMetrics.contentInset(homeInset: homeInset, showsMiniPlayer: showsMiniPlayer(on: tab))
    }

    var body: some View {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-noizeGallery") {
            DesignSystemGallery()
        } else {
            content
        }
        #else
        content
        #endif
    }

    private var content: some View {
        // `homeInset` (thanh vuốt home) đo bằng GeometryReader chứ không đọc UIApplication trong `body`:
        // đọc cửa sổ trong `body` của RootView làm RootView ngừng cập nhật khi model đổi.
        GeometryReader { proxy in
            screen(homeInset: proxy.safeAreaInsets.bottom)
        }
    }

    private func screen(homeInset: CGFloat) -> some View {
        ZStack {
            AppBackground().ignoresSafeArea()

            TabView(selection: tabSelection) {
                ListenView()
                    .environment(\.tabContentInset, contentInset(for: .listen, homeInset: homeInset))
                    .toolbar(.hidden, for: .tabBar)
                    .tabItem { Text(AppTab.listen.title) }
                    .tag(AppTab.listen)
                LibraryView()
                    .environment(\.tabContentInset, contentInset(for: .library, homeInset: homeInset))
                    .toolbar(.hidden, for: .tabBar)
                    .tabItem { Text(AppTab.library.title) }
                    .tag(AppTab.library)
                FrequencyView()
                    .environment(\.tabContentInset, contentInset(for: .frequency, homeInset: homeInset))
                    .toolbar(.hidden, for: .tabBar)
                    .tabItem { Text(AppTab.frequency.title) }
                    .tag(AppTab.frequency)
                SessionsView()
                    .environment(\.tabContentInset, contentInset(for: .sessions, homeInset: homeInset))
                    .toolbar(.hidden, for: .tabBar)
                    .tabItem { Text(AppTab.sessions.title) }
                    .tag(AppTab.sessions)
                SavedView()
                    .environment(\.tabContentInset, contentInset(for: .saved, homeInset: homeInset))
                    .toolbar(.hidden, for: .tabBar)
                    .tabItem { Text(AppTab.saved.title) }
                    .tag(AppTab.saved)
            }
            // Thanh tab và mini player nổi lên trên nội dung (overlay); chỗ chừa cho nội dung do `\.tabContentInset` (TabBarMetrics) lo.
            .overlay(alignment: .bottom) {
                if !keyboardVisible {
                    VStack(spacing: TabBarMetrics.breathing) {
                        if showsMiniPlayer {
                            ModelMiniPlayerBar { switchTab(.listen) }
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                        FloatingTabBar(selection: tabSelection, bottomGap: TabBarMetrics.barBottomGap(homeInset: homeInset))
                    }
                    .noizeAnimation(NoizeMotion.panel, value: showsMiniPlayer)
                }
            }

            if !model.settings.onboardingDone {
                OnboardingView()
                    .transition(.opacity)
                    .zIndex(1)
            }
            if model.isSleepScreenPresented {
                SleepScreenView()
                    .transition(.opacity)
                    .zIndex(2)
            }
            ToastHost()
                .zIndex(3)
        }
        .noizeAnimation(NoizeMotion.screen, value: model.isSleepScreenPresented)
        .noizeAnimation(NoizeMotion.screen, value: model.settings.onboardingDone)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .onAppear { NoizeHaptics.isEnabled = model.settings.haptics }
        .onChange(of: model.settings.haptics) { NoizeHaptics.isEnabled = $0 }
        .onChange(of: scenePhase) { model.handleScenePhase($0) }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardVisible = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardVisible = false
        }
    }

    private func switchTab(_ new: AppTab) {
        withAnimation(NoizeMotion.standard) { tabRaw = new.rawValue }
    }
}

struct RootView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            RootView().environmentObject(PreviewData.model(.threeLayersSleep))
            RootView().environmentObject(PreviewData.model(.empty)).preferredColorScheme(.light)
        }
    }
}
