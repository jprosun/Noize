// Chủ sở hữu: lead.
import SwiftUI
import NoizeCore

@main
struct NoizeApp: App {
    @StateObject private var model = AppModel.live()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .preferredColorScheme(colorScheme(for: model.settings.theme))
        }
    }

    private func colorScheme(for theme: ThemeChoice) -> ColorScheme? {
        switch theme {
        case .dark: return .dark
        case .light: return .light
        case .system: return nil
        }
    }
}
