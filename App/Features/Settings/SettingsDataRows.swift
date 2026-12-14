// Các hàng thao tác của nhóm "Dữ liệu" trong Cài đặt (docs/02 mục 6.8, F18, F16): sao lưu, khôi phục, xóa toàn bộ.
// Mỗi hàng tự giữ trạng thái và hộp thoại của mình để hai lớp xác nhận không giẫm lên nhau.

import SwiftUI
import UniformTypeIdentifiers
import NoizeCore

/// Hàng nút trong Form: biểu tượng + chữ, vùng chạm ≥ 44.
struct SettingsActionRow: View {
    let title: String
    var systemImage: String?
    var color: Color = NoizeColor.textPrimary
    let action: () -> Void

    var body: some View {
        Button {
            NoizeHaptics.tap()
            action()
        } label: {
            HStack(spacing: NoizeSpacing.sm) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 16, weight: .regular))
                        .frame(width: 24)
                }
                Text(title).noizeFont(.body)
                Spacer(minLength: 0)
            }
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, minHeight: NoizeSize.hitTarget, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// "Sao lưu ra file": tạo file rồi mở bảng chia sẻ của hệ thống.
struct SettingsBackupRow: View {
    @EnvironmentObject private var model: AppModel
    @State private var shareItem: SettingsShareItem?

    var body: some View {
        SettingsActionRow(title: "Sao lưu ra file", systemImage: "square.and.arrow.up") {
            do {
                shareItem = SettingsShareItem(url: try model.exportBackup())
            } catch {
                NoizeHaptics.error()
                model.toast = "Không tạo được file sao lưu."
            }
        }
        .sheet(item: $shareItem) { item in
            SettingsActivityView(items: [item.url])
                .presentationDetents([.medium, .large])
        }
    }
}

/// "Khôi phục từ file": chọn JSON, hỏi xác nhận, rồi gọi `importBackup(from:)`.
struct SettingsRestoreRow: View {
    @EnvironmentObject private var model: AppModel
    @State private var showImporter = false
    @State private var pendingURL: URL?
    @State private var showConfirm = false

    var body: some View {
        SettingsActionRow(title: "Khôi phục từ file", systemImage: "square.and.arrow.down") {
            showImporter = true
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url):
                pendingURL = url
                // Chờ bảng chọn file đóng hẳn rồi mới hỏi xác nhận.
                Task {
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    showConfirm = true
                }
            case .failure(let error):
                if (error as? CocoaError)?.code != .userCancelled {
                    NoizeHaptics.error()
                    model.toast = "File sao lưu không đọc được."
                }
            }
        }
        .confirmationDialog("Thay toàn bộ cài đặt và mix đã lưu bằng dữ liệu trong file này? Âm bạn đã nhập vẫn giữ nguyên.",
                            isPresented: $showConfirm, titleVisibility: .visible) {
            Button("Khôi phục", role: .destructive) { restore() }
            Button("Hủy", role: .cancel) { pendingURL = nil }
        }
    }

    private func restore() {
        guard let url = pendingURL else { return }
        pendingURL = nil
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        do {
            try model.importBackup(from: url)
            NoizeHaptics.success()
        } catch {
            NoizeHaptics.error()
            if model.toast == nil { model.toast = "File sao lưu không đọc được." }
        }
    }
}

/// "Xóa toàn bộ dữ liệu": hỏi hai lần (confirm.resetAll1, confirm.resetAll2), xong thì đóng Cài đặt.
struct SettingsResetRow: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var showFirst = false
    @State private var showSecond = false

    var body: some View {
        SettingsActionRow(title: "Xóa toàn bộ dữ liệu", systemImage: "trash", color: NoizeColor.error) {
            showFirst = true
        }
        .confirmationDialog("Xóa toàn bộ dữ liệu của Noize?", isPresented: $showFirst, titleVisibility: .visible) {
            Button("Tiếp tục", role: .destructive) {
                Task {
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    showSecond = true
                }
            }
            Button("Hủy", role: .cancel) {}
        }
        .background {
            Color.clear
                .confirmationDialog("Thao tác này xóa cả mix đã lưu và âm bạn đã nhập, không hoàn tác được.",
                                    isPresented: $showSecond, titleVisibility: .visible) {
                    Button("Xóa hết", role: .destructive) {
                        model.resetAllData()
                        NoizeHaptics.success()
                        dismiss()
                    }
                    Button("Hủy", role: .cancel) {}
                }
        }
    }
}
