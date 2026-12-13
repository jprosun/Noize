// RootView (docs/02 mục 5): AppBackground → TabView 5 tab → MiniPlayerBar + FloatingTabBar (safeAreaInset) → ToastHost,
// cùng lớp phủ Lần đầu mở và Màn hình ngủ.

import SwiftUI
import NoizeCore

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @SceneStorage("ui.tab") private var tabRaw: String = AppTab.listen.rawValue
    @State private var keyboardVisible = false

    private var tab: AppTab { AppTab(rawValue: tabRaw) ?? .listen }
    private var tabSelection: Binding<AppTab> {
        Binding(get: { tab }, set: { tabRaw = $0.rawValue })
    }

    private var showsMiniPlayer: Bool {
        let eligible: Set<AppTab> = [.frequency, .sessions, .saved]
        return eligible.contains(tab) && !model.mix.layers.isEmpty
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
        ZStack {
            AppBackground().ignoresSafeArea()

            TabView(selection: tabSelection) {
                ListenView()
                    .toolbar(.hidden, for: .tabBar)
                    .tabItem { Text(AppTab.listen.title) }
                    .tag(AppTab.listen)
                LibraryView()
                    .toolbar(.hidden, for: .tabBar)
                    .tabItem { Text(AppTab.library.title) }
                    .tag(AppTab.library)
                FrequencyView()
                    .toolbar(.hidden, for: .tabBar)
                    .tabItem { Text(AppTab.frequency.title) }
                    .tag(AppTab.frequency)
                SessionsView()
                    .toolbar(.hidden, for: .tabBar)
                    .tabItem { Text(AppTab.sessions.title) }
                    .tag(AppTab.sessions)
                SavedView()
                    .toolbar(.hidden, for: .tabBar)
                    .tabItem { Text(AppTab.saved.title) }
                    .tag(AppTab.saved)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !keyboardVisible {
                    VStack(spacing: 12) {
                        if showsMiniPlayer {
                            ModelMiniPlayerBar { switchTab(.listen) }
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                        FloatingTabBar(selection: tabSelection)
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
