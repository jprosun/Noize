// Bảng chia sẻ hệ thống (UIActivityViewController) bọc cho SwiftUI: lưu file sao lưu vào Tệp hoặc gửi đi (docs/02 mục 6.8, F18).

import SwiftUI
import UIKit

struct SettingsShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct SettingsActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
