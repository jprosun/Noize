// View chờ do noize-ui-system tạo ở Đợt 1. Từ Đợt 2 file này thuộc agent chủ thư mục: thay toàn bộ nội dung.

import SwiftUI

struct ListenView: View {
    var body: some View {
        ZStack {
            AppBackground().ignoresSafeArea()
            Text("Nghe")
                .noizeFont(.title1)
                .foregroundStyle(NoizeColor.textPrimary)
        }
    }
}

struct ListenView_Previews: PreviewProvider {
    static var previews: some View {
        ListenView().environmentObject(PreviewData.model(.threeLayersSleep))
    }
}
