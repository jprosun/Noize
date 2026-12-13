// View chờ do noize-ui-system tạo ở Đợt 1. Từ Đợt 2 file này thuộc agent chủ thư mục: thay toàn bộ nội dung.

import SwiftUI

struct SettingsView: View {
    var body: some View {
        ZStack {
            AppBackground().ignoresSafeArea()
            Text("Cài đặt")
                .noizeFont(.title1)
                .foregroundStyle(NoizeColor.textPrimary)
        }
    }
}

struct SettingsView_Previews: PreviewProvider {
    static var previews: some View {
        SettingsView().environmentObject(PreviewData.model(.threeLayersSleep))
    }
}
