// Chỗ giữ chỗ do lead tạo ở Đợt 0 để app biên dịch được.
// Chủ sở hữu: noize-ui-system — thay toàn bộ bằng RootView thật (5 tab, thanh tab nổi, mini player, toast).
import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 16) {
            Text("Noize")
                .font(.largeTitle.bold())
            Text("\(model.catalog.sounds.count) âm · \(model.scenes.count) bộ âm")
                .foregroundStyle(.secondary)
            Button(model.isPlaying ? "Dừng" : "Phát") { model.togglePlay() }
                .buttonStyle(.borderedProminent)
        }
    }
}
