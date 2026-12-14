// Tên mix và dòng phụ dưới nút Phát (docs/02 mục 6.1 điểm 3).

import SwiftUI

struct ListenMixInfoView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: NoizeSpacing.xxs) {
            Text(model.listenDisplayTitle)
                .noizeFont(.title2)
                .foregroundStyle(NoizeColor.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(model.listenSubtitle)
                .noizeFont(.body)
                .foregroundStyle(NoizeColor.textSecondary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

struct ListenMixInfoView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            ListenMixInfoView().environmentObject(PreviewData.model(.threeLayersSleep))
            ListenMixInfoView().environmentObject(PreviewData.model(.empty))
        }
        .padding(20)
        .background(AppBackground())
    }
}
