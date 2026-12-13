// View chờ do noize-ui-system tạo ở Đợt 1. Từ Đợt 2 file này thuộc noize-ui-listen: thay toàn bộ nội dung.

import SwiftUI

struct SleepScreenView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            Button {
                model.isSleepScreenPresented = false
            } label: {
                Text("Thoát")
                    .noizeFont(.headline)
                    .foregroundStyle(NoizeColor.sleepRed)
                    .frame(minWidth: NoizeSize.hitTarget, minHeight: NoizeSize.hitTarget)
            }
        }
    }
}

struct SleepScreenView_Previews: PreviewProvider {
    static var previews: some View {
        SleepScreenView().environmentObject(PreviewData.model(.threeLayersSleep))
    }
}
