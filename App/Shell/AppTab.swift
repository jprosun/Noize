// Năm tab của app (docs/02 mục 5).

enum AppTab: String, CaseIterable, Identifiable {
    case listen, library, frequency, sessions, saved

    var id: String { rawValue }

    var title: String {
        switch self {
        case .listen: return "Nghe"
        case .library: return "Âm thanh"
        case .frequency: return "Tần số"
        case .sessions: return "Phiên"
        case .saved: return "Đã lưu"
        }
    }

    var symbol: String {
        switch self {
        case .listen: return "headphones"
        case .library: return "square.grid.2x2"
        case .frequency: return "slider.vertical.3"
        case .sessions: return "timer"
        case .saved: return "bookmark"
        }
    }

    var index: Int { AppTab.allCases.firstIndex(of: self) ?? 0 }
}
