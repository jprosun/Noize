// View chờ do noize-ui-system tạo ở Đợt 1. Từ Đợt 2 file này thuộc agent chủ thư mục: thay toàn bộ nội dung.

import SwiftUI

struct FrequencyView: View {
    var body: some View {
        ZStack {
            AppBackground().ignoresSafeArea()
            Text("Tần số")
                .noizeFont(.title1)
                .foregroundStyle(NoizeColor.textPrimary)
        }
    }
}

struct FrequencyView_Previews: PreviewProvider {
    static var previews: some View {
        FrequencyView().environmentObject(PreviewData.model(.threeLayersSleep))
    }
}
